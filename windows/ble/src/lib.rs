// WinRT owns the GATT connection. The UI thread only exchanges bounded reports
// and the latest motor frame. No pairing, device IDs on disk or flash writes.
mod classic;
use std::{
    collections::VecDeque,
    sync::{
        atomic::{AtomicBool, AtomicI32, AtomicU32, Ordering::*},
        Arc, Condvar, Mutex,
    },
    thread,
    time::{Duration, Instant},
};
use windows::{
    core::{Error, Result, GUID},
    Devices::Bluetooth::{Advertisement::*, GenericAttributeProfile::*, *},
    Foundation::TypedEventHandler,
    Storage::Streams::*,
    Win32::System::WinRT::{RoInitialize, RoUninitialize, RO_INIT_MULTITHREADED},
};
const SERVICE: GUID = GUID::from_u128(0xab7de9be_89fe_49ad_828f_118f09df7fd0);
const INPUT: GUID = GUID::from_u128(0xab7de9be_89fe_49ad_828f_118f09df7fd2);
const CTRL: GUID = GUID::from_u128(0x649d4ac9_8eb7_4e6c_af44_1ea54fe5f005);
const REPLY: GUID = GUID::from_u128(0xc765a961_d9d8_4d36_a20a_5315b111836a);
const MOTOR: [GUID; 3] = [
    GUID::from_u128(0x289326cb_a471_485d_a8f4_240c14f18241),
    GUID::from_u128(0xfa19b0fb_cd1f_46a7_84a1_bbb09e00c149),
    GUID::from_u128(0xcc483f51_9258_427d_a939_630c31f72b05),
];
const ACK: [GUID; 3] = [
    GUID::from_u128(0x63a3810f_aec7_474b_9010_3d52403cb996),
    GUID::from_u128(0x640ca58e_0e88_410c_a7f3_426faf2b690b),
    GUID::from_u128(0x506d9f7d_4278_4e95_a549_326ba77657e0),
];
// Keep at most one attack per write interval. Never queue a backlog of beats,
// and let an explicit stop through regardless of the pending amplitude.
#[derive(Default)]
struct Motor(Option<(Instant, [u8; 42])>);
impl Motor {
    fn push(&mut self, now: Instant, frame: [u8; 42], joy: bool) {
        fn power(f: &[u8; 42]) -> u16 {
            if f[1] & 64 == 0 {
                return 0;
            }
            // Slot starts at 1; the 32-bit word starts at 2, low is bits 10..19.
            let low = (u16::from_le_bytes([f[3], f[4]]) >> 2) & 1023;
            1 + low + 4 * f[6] as u16
        }
        if joy && power(&frame) > 0 {
            if let Some((at, prior)) = self.0 {
                if now.saturating_duration_since(at) < Duration::from_millis(24)
                    && power(&prior) > power(&frame)
                {
                    return;
                }
            }
        }
        self.0 = Some((now, frame));
    }
    fn take(&mut self, now: Instant) -> Option<[u8; 42]> {
        let (at, frame) = self.0.take()?;
        Some(
            if now.saturating_duration_since(at) > Duration::from_millis(90) {
                [0; 42]
            } else {
                frame
            },
        )
    }
}

// Output congestion must not interrupt incoming notifications. Pace only
// this motor and let the pending slot coalesce frames during the cooldown.
#[derive(Default)]
struct Pace {
    failures: u32,
    quiet_until: Option<Instant>,
    recovery: u8,
}
impl Pace {
    fn failed(&mut self, now: Instant) {
        let ms = 30u64 << self.failures.min(4);
        self.failures = self.failures.saturating_add(1);
        self.quiet_until = Some(now + Duration::from_millis(ms));
        self.recovery = 12;
    }
    fn sent(&mut self, now: Instant) {
        self.failures = 0;
        self.recovery = self.recovery.saturating_sub(1);
        self.quiet_until = if self.recovery > 0 {
            Some(now + Duration::from_millis(24))
        } else {
            None
        };
    }
    fn wait(&self, now: Instant) -> Duration {
        self.quiet_until
            .map(|at| at.saturating_duration_since(now))
            .unwrap_or_default()
    }
}
struct LinkSession(GattSession);
impl Drop for LinkSession {
    fn drop(&mut self) {
        let _ = self.0.SetMaintainConnection(false);
        let _ = self.0.Close();
    }
}
fn maintain(dev: &BluetoothLEDevice) -> Result<LinkSession> {
    let session = GattSession::FromDeviceIdAsync(&dev.BluetoothDeviceId()?)?.join()?;
    if session.CanMaintainConnection()? {
        session.SetMaintainConnection(true)?;
    }
    Ok(LinkSession(session))
}
struct Lane {
    busy: AtomicBool,
    live: AtomicBool,
    reports: AtomicU32,
    faults: AtomicU32,
    generation: AtomicU32,
    congested: AtomicBool,
    updated: Mutex<Option<Instant>>,
    reconnects: AtomicU32,
    writes: AtomicU32,
    input: Mutex<VecDeque<(Instant, [u8; 62])>>,
    output: Mutex<Motor>,
    ready: Condvar,
}
impl Default for Lane {
    fn default() -> Self {
        Self {
            busy: AtomicBool::new(false),
            live: AtomicBool::new(false),
            reports: AtomicU32::new(0),
            faults: AtomicU32::new(0),
            generation: AtomicU32::new(0),
            congested: AtomicBool::new(false),
            updated: Mutex::new(None),
            reconnects: AtomicU32::new(0),
            writes: AtomicU32::new(0),
            input: Mutex::new(VecDeque::with_capacity(48)),
            output: Mutex::default(),
            ready: Condvar::new(),
        }
    }
}
struct Radio {
    stop: AtomicBool,
    error: AtomicI32,
    lanes: [Lane; 3],
    boot: [[u8; 28]; 5],
}
struct Apartment;
impl Apartment {
    fn enter() -> Result<Self> {
        unsafe {
            RoInitialize(RO_INIT_MULTITHREADED)?;
        }
        Ok(Self)
    }
}
impl Drop for Apartment {
    fn drop(&mut self) {
        unsafe { RoUninitialize() }
    }
}
fn check(s: GattCommunicationStatus) -> Result<()> {
    if s != GattCommunicationStatus::Success {
        return Err(Error::from_hresult(windows::core::HRESULT(
            0x80004005u32 as i32,
        )));
    }
    Ok(())
}
fn write(ch: &GattCharacteristic, data: &[u8]) -> Result<()> {
    let writer = DataWriter::new()?;
    writer.WriteBytes(data)?;
    let opt = if ch
        .CharacteristicProperties()?
        .contains(GattCharacteristicProperties::WriteWithoutResponse)
    {
        GattWriteOption::WriteWithoutResponse
    } else {
        GattWriteOption::WriteWithResponse
    };
    check(
        ch.WriteValueWithOptionAsync(&writer.DetachBuffer()?, opt)?
            .join()?,
    )
}
fn subscribe(ch: &GattCharacteristic) -> Result<()> {
    let mode = if ch
        .CharacteristicProperties()?
        .contains(GattCharacteristicProperties::Notify)
    {
        GattClientCharacteristicConfigurationDescriptorValue::Notify
    } else {
        GattClientCharacteristicConfigurationDescriptorValue::Indicate
    };
    check(
        ch.WriteClientCharacteristicConfigurationDescriptorAsync(mode)?
            .join()?,
    )
}
fn connect(r: &Arc<Radio>, index: usize, addr: u64, kind: BluetoothAddressType) -> Result<()> {
    let _apt = Apartment::enter()?;
    let dev =
        BluetoothLEDevice::FromBluetoothAddressWithBluetoothAddressTypeAsync(addr, kind)?.join()?;
    // Keep the link alive only while this session is selected. Unsupported
    // adapters continue with their normal WinRT connection policy.
    let _session = maintain(&dev).ok();
    let services = dev
        .GetGattServicesForUuidWithCacheModeAsync(SERVICE, BluetoothCacheMode::Uncached)?
        .join()?;
    check(services.Status()?)?;
    let service = services.Services()?.GetAt(0)?;
    let result = service.GetCharacteristicsAsync()?.join()?;
    check(result.Status()?)?;
    let chars = result.Characteristics()?;
    let get = |id: GUID| -> Result<GattCharacteristic> {
        for i in 0..chars.Size()? {
            let ch = chars.GetAt(i)?;
            if ch.Uuid()? == id {
                return Ok(ch);
            }
        }
        Err(Error::from_hresult(windows::core::HRESULT(
            0x80004005u32 as i32,
        )))
    };
    let (motor, ctrl, input) = (get(MOTOR[index])?, get(CTRL)?, get(INPUT)?);
    // Apply the same per-link throughput hint to both Switch 2 models.
    // Unsupported adapters continue with Windows' default parameters.
    let _preferred = BluetoothLEPreferredConnectionParameters::ThroughputOptimized()
        .and_then(|mode| dev.RequestPreferredConnectionParameters(&mode))
        .ok();
    // A write completion is not a controller acknowledgement. Match
    // both the command and subcommand. Some firmware omits a reply, so
    // retain the same bounded fallback as the Swift implementation.
    let (sender, acks) = std::sync::mpsc::sync_channel::<[u8; 2]>(16);
    let mut callbacks = Vec::new();
    for id in [REPLY, ACK[index]] {
        if let Ok(ch) = get(id) {
            let tx = sender.clone();
            let token = ch.ValueChanged(&TypedEventHandler::<
                GattCharacteristic,
                GattValueChangedEventArgs,
            >::new(move |_, e| {
                let buf = e.ok()?.CharacteristicValue()?;
                if buf.Length()? >= 4 {
                    let mut bytes = [0u8; 4];
                    DataReader::FromBuffer(&buf)?.ReadBytes(&mut bytes)?;
                    let _ = tx.try_send([bytes[0], bytes[3]]);
                }
                Ok(())
            }))?;
            subscribe(&ch)?;
            callbacks.push((ch, token));
        }
    }
    for cmd in r.boot {
        if r.stop.load(Acquire) {
            return Ok(());
        }
        while acks.try_recv().is_ok() {}
        let bytes = &cmd[..8 + cmd[5] as usize];
        if let Err(err) = write(&ctrl, bytes) {
            r.lanes[index].faults.fetch_add(1, Relaxed);
            if r.stop.load(Acquire) {
                return Err(err);
            }
            thread::sleep(Duration::from_millis(20));
            write(&ctrl, bytes)?;
        }
        let deadline = Instant::now() + Duration::from_millis(320);
        while !r.stop.load(Acquire) && Instant::now() < deadline {
            if let Ok(ack) = acks.recv_timeout(Duration::from_millis(16)) {
                if ack == [cmd[0], cmd[3]] {
                    break;
                }
            }
        }
    }
    for (ch, token) in callbacks {
        let _ = ch.RemoveValueChanged(token);
    }
    if r.stop.load(Acquire) {
        return Ok(());
    }
    let generation = r.lanes[index]
        .generation
        .fetch_add(1, AcqRel)
        .wrapping_add(1);
    let q = Arc::downgrade(r);
    let received = Arc::new(Mutex::new(Instant::now()));
    let tick = received.clone();
    let token = input.ValueChanged(&TypedEventHandler::<
        GattCharacteristic,
        GattValueChangedEventArgs,
    >::new(move |_, e| {
        let Some(q) = q.upgrade() else { return Ok(()) };
        if q.stop.load(Acquire) {
            return Ok(());
        }
        let buf = e.ok()?.CharacteristicValue()?;
        if buf.Length()? < 62 {
            return Ok(());
        }
        let mut bytes = [0u8; 62];
        DataReader::FromBuffer(&buf)?.ReadBytes(&mut bytes)?;
        let mut queue = q.lanes[index].input.lock().unwrap();
        if q.lanes[index].generation.load(Acquire) != generation {
            return Ok(());
        }
        if queue.len() >= 48 {
            queue.pop_front();
        }
        let now = Instant::now();
        queue.push_back((now, bytes));
        *tick.lock().unwrap() = now;
        *q.lanes[index].updated.lock().unwrap() = Some(now);
        q.lanes[index].reports.fetch_add(1, Relaxed);
        q.lanes[index].live.store(true, Release);
        Ok(())
    }))?;
    let lane = &r.lanes[index];
    let mut seq = 0u8;
    let outcome = (|| {
        subscribe(&input)?;
        let mut last = Instant::now();
        let mut active = false;
        let mut pace = Pace::default();
        while !r.stop.load(Acquire) {
            let gap = received.lock().unwrap().elapsed();
            if gap > Duration::from_secs(3) {
                return Err(Error::from_hresult(windows::core::HRESULT(
                    0x80004005u32 as i32,
                )));
            }
            let cooldown = pace.wait(Instant::now());
            if !cooldown.is_zero() {
                thread::sleep(cooldown.min(Duration::from_millis(20)));
                continue;
            }
            let mut frame = {
                let guard = lane.output.lock().unwrap();
                let (mut queue, _) = lane
                    .ready
                    .wait_timeout_while(guard, Duration::from_millis(12), |m| {
                        m.0.is_none() && !r.stop.load(Acquire)
                    })
                    .unwrap();
                queue.take(Instant::now())
            };
            if r.stop.load(Acquire) {
                break;
            }
            // Release a motor after a notification stall or a failed write.
            // Never replay a stale attack on a recovered link.
            if gap > Duration::from_millis(280) || pace.failures > 0 {
                frame = Some([0; 42]);
            }
            if active && frame.is_none() && last.elapsed() > Duration::from_millis(120) {
                frame = Some([0; 42]);
            }
            if let Some(mut data) = frame {
                let on = data[1] & 64 != 0 || data[17] & 64 != 0;
                if active || on || pace.failures > 0 {
                    for j in [1, 17] {
                        if j == 1 || index == 2 {
                            data[j] = (data[j] & 64) | 16 | seq;
                        }
                    }
                    if write(&motor, &data).is_err() {
                        lane.faults.fetch_add(1, Relaxed);
                        lane.congested.store(true, Release);
                        pace.failed(Instant::now());
                        // A failed output write says nothing about the input
                        // stream. Only the independent report watchdog can
                        // require a reconnect after initialization.
                        continue;
                    }
                    pace.sent(Instant::now());
                    lane.congested.store(false, Release);
                    if on {
                        lane.writes.fetch_add(1, Relaxed);
                    }
                    seq = (seq + 1) & 15;
                    active = on;
                    last = Instant::now();
                }
            }
        }
        Ok(())
    })();
    let _ = input.RemoveValueChanged(token);
    let mut silence = [0u8; 42];
    silence[1] = 16 | seq;
    if index == 2 {
        silence[17] = 16 | seq;
    }
    let _ = write(&motor, &silence);
    let _ = service.Close();
    let _ = dev.Close();
    outcome
}
fn open_lane(q: &Arc<Radio>, slot: usize, addr: u64, kind: BluetoothAddressType) {
    if q.stop.load(Acquire) {
        return;
    }
    if q.lanes[slot].busy.swap(true, AcqRel) {
        return;
    }
    let link = q.clone();
    thread::spawn(move || {
        let side = &link.lanes[slot];
        let mut attempt: usize = 0;
        loop {
            if link.stop.load(Acquire) {
                break;
            }
            let before = side.reports.load(Acquire);
            let failed = connect(&link, slot, addr, kind).is_err();
            side.generation.fetch_add(1, AcqRel);
            side.input.lock().unwrap().clear();
            *side.updated.lock().unwrap() = None;
            side.congested.store(false, Release);
            side.live.store(false, Release);
            *side.output.lock().unwrap() = Motor::default();
            if !failed || link.stop.load(Acquire) {
                break;
            }
            link.error.store(-2, Release);
            if side.reports.load(Acquire).wrapping_sub(before) > 45 {
                attempt = 0;
            }
            if attempt >= 3 {
                break;
            }
            side.reconnects.fetch_add(1, Relaxed);
            for _ in 0..[6, 16, 32][attempt] {
                if link.stop.load(Acquire) {
                    break;
                }
                thread::sleep(Duration::from_millis(50));
            }
            attempt += 1;
        }
        side.busy.store(false, Release);
    });
}

// Already connected Switch 2 controllers may no longer advertise. Query only active
// links, then require the side-specific motor and input characteristics
// in connect() before sending any initialization command.
fn resume_connected(r: &Arc<Radio>, pro: bool) -> Result<()> {
    use windows::Devices::Enumeration::DeviceInformation;
    let selector = BluetoothLEDevice::GetDeviceSelectorFromConnectionStatus(
        BluetoothConnectionStatus::Connected,
    )?;
    let devices = DeviceInformation::FindAllAsyncAqsFilter(&selector)?.join()?;
    for i in 0..devices.Size()? {
        let info = devices.GetAt(i)?;
        let slot = match info.Name()?.to_string().as_str() {
            "Joy-Con 2 (L)" if !pro => 0,
            "Joy-Con 2 (R)" if !pro => 1,
            "Nintendo Switch 2 Pro Controller" if pro => 2,
            _ => continue,
        };
        if r.stop.load(Acquire) {
            break;
        }
        let dev = BluetoothLEDevice::FromIdAsync(&info.Id()?)?.join()?;
        open_lane(
            r,
            slot,
            dev.BluetoothAddress()?,
            dev.BluetoothAddressType()?,
        );
    }
    Ok(())
}

fn scan(r: Arc<Radio>, pro: bool) -> Result<()> {
    let _apt = Apartment::enter()?;
    let watcher = BluetoothLEAdvertisementWatcher::new()?;
    watcher.SetScanningMode(BluetoothLEScanningMode::Active)?;
    let q = r.clone();
    let token = watcher.Received(&TypedEventHandler::<
        BluetoothLEAdvertisementWatcher,
        BluetoothLEAdvertisementReceivedEventArgs,
    >::new(move |_, event| {
        if q.stop.load(Acquire) {
            return Ok(());
        }
        let e = event.ok()?;
        let data = e.Advertisement()?.ManufacturerData()?;
        for i in 0..data.Size()? {
            let bytes = data.GetAt(i)?.Data()?;
            if bytes.Length()? < 7 {
                continue;
            }
            // WinRT strips the two-byte company ID.
            let mut b = [0u8; 7];
            DataReader::FromBuffer(&bytes)?.ReadBytes(&mut b)?;
            if b[3..5] != [0x7e, 5] || b[6] != 0x20 {
                continue;
            }
            let slot = match b[5] {
                0x67 => 0,
                0x66 => 1,
                0x69 => 2,
                _ => continue,
            };
            if (slot == 2) != pro {
                continue;
            }
            let addr = e.BluetoothAddress()?;
            let kind = e
                .BluetoothAddressType()
                .unwrap_or(BluetoothAddressType::Unspecified);
            open_lane(&q, slot, addr, kind);
        }
        Ok(())
    }))?;
    watcher.Start()?;
    r.error.store(0, Release);
    let _ = resume_connected(&r, pro);
    while !r.stop.load(Acquire) {
        thread::sleep(Duration::from_millis(200));
        if watcher.Status()? == BluetoothLEAdvertisementWatcherStatus::Aborted {
            r.error.store(-1, Release);
            break;
        }
    }
    let _ = watcher.Stop();
    let _ = watcher.RemoveReceived(token);
    Ok(())
}
// Single owner on the Win32 message thread. Never wait for GATT on this thread.
#[no_mangle]
unsafe extern "C" fn hd_start(pro: i32, boot: *const [[u8; 28]; 5]) -> *const Radio {
    let r = Arc::new(Radio {
        lanes: Default::default(),
        error: AtomicI32::new(0),
        stop: AtomicBool::new(false),
        boot: *boot,
    });
    let q = r.clone();
    thread::spawn(move || {
        while !q.stop.load(Acquire) {
            if scan(q.clone(), pro != 0).is_err() {
                q.error.store(-1, Release);
            }
            if q.stop.load(Acquire) {
                break;
            }
            for _ in 0..20 {
                if q.stop.load(Acquire) {
                    break;
                }
                thread::sleep(Duration::from_millis(100));
            }
        }
    });
    Arc::into_raw(r)
}
#[no_mangle]
unsafe extern "C" fn hd_stop(ptr: *const Radio) {
    let r = Arc::from_raw(ptr);
    r.stop.store(true, Release);
    for lane in &r.lanes {
        lane.ready.notify_one();
    }
}
#[no_mangle]
unsafe extern "C" fn hd_mask(ptr: *const Radio) -> i32 {
    let r = &*ptr;
    let mut mask = 0;
    for (i, l) in r.lanes.iter().enumerate() {
        if l.live.load(Acquire)
            && l.updated
                .lock()
                .unwrap()
                .is_some_and(|t| t.elapsed() < Duration::from_millis(900))
        {
            mask |= 1 << i
        }
    }
    if mask == 0 {
        r.error.load(Acquire)
    } else {
        mask
    }
}
#[no_mangle]
unsafe extern "C" fn hd_count(ptr: *const Radio, i: usize, motor: i32) -> u32 {
    let lane = &(&*ptr).lanes[i];
    match motor {
        0 => lane.reports.load(Relaxed),
        1 => lane.writes.load(Relaxed),
        2 => lane.faults.load(Relaxed),
        3 => lane.reconnects.load(Relaxed),
        4 => lane.busy.load(Acquire) as u32,
        5 => lane.congested.load(Acquire) as u32,
        _ => 0,
    }
}
#[no_mangle]
unsafe extern "C" fn hd_read(ptr: *const Radio, i: usize, out: *mut [u8; 62]) -> i32 {
    let mut queue = (&*ptr).lanes[i].input.lock().unwrap();
    while let Some((at, report)) = queue.pop_front() {
        let ms = at.elapsed().as_millis();
        if ms < 280 {
            *out = report;
            return 1 + ms as i32;
        }
    }
    0
}
#[no_mangle]
unsafe extern "C" fn hd_write(ptr: *const Radio, i: usize, data: *const [u8; 42]) {
    let l = &(&*ptr).lanes[i];
    if l.live.load(Acquire) {
        l.output.lock().unwrap().push(Instant::now(), *data, i < 2);
        l.ready.notify_one();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn output_stalls_do_not_drop_live_input() {
        let mut left = Pace::default();
        let right = Pace::default();
        let mut now = Instant::now();
        for ms in [30, 60, 120, 240, 480, 480] {
            left.failed(now);
            assert_eq!(left.wait(now), Duration::from_millis(ms));
            assert!(right.wait(now).is_zero());
            now += Duration::from_millis(ms);
        }
        for _ in 0..12 {
            left.sent(now);
            now += left.wait(now);
        }
        assert_eq!(left.failures, 0);
        assert!(left.wait(now).is_zero());
    }

    #[test]
    fn packed_low_band_is_monotonic() {
        let t = Instant::now();
        let frame = |low: u32| {
            let mut f = [0; 42];
            f[1] = 0x50;
            f[2..6].copy_from_slice(
                &(0x80000000u32 | 274 | (low << 10) | (0x187 << 20)).to_le_bytes(),
            );
            f[6] = 52;
            f
        };
        for (a, b) in (0..420).map(|i| (i, i + 1)).chain([(195, 420)]) {
            for (x, y) in [(a, b), (b, a)] {
                let mut m = Motor::default();
                m.push(t, frame(x), true);
                m.push(t + Duration::from_millis(15), frame(y), true);
                assert_eq!(m.take(t + Duration::from_millis(16)), Some(frame(b)));
            }
        }
    }

    #[test]
    fn motor_peak_release_and_timeout() {
        let t = Instant::now();
        let mut out = Motor::default();
        let mut soft = [0; 42];
        soft[1] = 0x50;
        soft[6] = 12;
        let mut hard = soft;
        hard[6] = 96;
        out.push(t, hard, true);
        out.push(t, soft, true);
        assert_eq!(out.take(t), Some(hard));
        assert_eq!(out.take(t), None);
        out.push(t, hard, true);
        out.push(t, [0; 42], true);
        assert_eq!(out.take(t), Some([0; 42]));
        out.push(t, hard, true);
        assert_eq!(out.take(t + Duration::from_millis(100)), Some([0; 42]));
        out.push(t, hard, false);
        out.push(t, soft, false);
        assert_eq!(out.take(t), Some(soft));
    }

    #[test]
    fn input_survives_output_fault_and_other_side_stays_live() {
        let r = Radio {
            stop: AtomicBool::new(false),
            error: AtomicI32::new(0),
            lanes: Default::default(),
            boot: [[0; 28]; 5],
        };
        let t = Instant::now();
        for lane in &r.lanes[..2] {
            lane.live.store(true, Release);
            *lane.updated.lock().unwrap() = Some(t);
        }
        let left = &r.lanes[0];
        left.congested.store(true, Release);
        left.faults.store(5, Relaxed);
        left.input.lock().unwrap().push_back((t, [42; 62]));
        let mut buf = [0; 62];
        unsafe {
            assert_eq!(hd_mask(&r), 3);
            assert_eq!(hd_count(&r, 0, 5), 1);
            assert!(hd_read(&r, 0, &mut buf) > 0);
            assert_eq!(buf[0], 42);
            *left.updated.lock().unwrap() = Some(t - Duration::from_secs(1));
            assert_eq!(hd_mask(&r), 2);
        }
    }

    #[test]
    fn rapid_edges_and_stale_reports() {
        let r = Radio {
            stop: AtomicBool::new(false),
            error: AtomicI32::new(0),
            lanes: Default::default(),
            boot: [[0; 28]; 5],
        };
        let t = Instant::now();
        let mut q = r.lanes[0].input.lock().unwrap();
        q.push_back((t - Duration::from_millis(350), [99; 62]));
        for i in 0..32 {
            q.push_back((t, [i; 62]));
        }
        drop(q);
        let mut buf = [0; 62];
        unsafe {
            for i in 0..32 {
                assert!(hd_read(&r, 0, &mut buf) > 0);
                assert_eq!(buf[0], i);
            }
            assert_eq!(hd_read(&r, 0, &mut buf), 0);
        }
    }
}
