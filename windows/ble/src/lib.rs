// WinRT owns the GATT connection. The UI thread only exchanges bounded reports
// and the latest motor frame. No pairing, device IDs on disk or flash writes.
use std::{
    collections::VecDeque,
    sync::{
        atomic::{AtomicBool, AtomicI32, Ordering::*},
        Arc, Mutex,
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
struct Lane {
    busy: AtomicBool,
    live: AtomicBool,
    input: Mutex<VecDeque<[u8; 62]>>,
    output: Mutex<Option<[u8; 42]>>,
}
impl Default for Lane {
    fn default() -> Self {
        Self {
            busy: AtomicBool::new(false),
            live: AtomicBool::new(false),
            input: Mutex::new(VecDeque::with_capacity(8)),
            output: Mutex::new(None),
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
    for id in [REPLY, ACK[index]] {
        if let Ok(ch) = get(id) {
            subscribe(&ch)?
        }
    }
    for cmd in r.boot {
        if r.stop.load(Acquire) {
            return Ok(());
        }
        write(&ctrl, &cmd[..8 + cmd[5] as usize])?;
        thread::sleep(Duration::from_millis(100));
    }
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
        if queue.len() >= 8 {
            queue.pop_front();
        }
        queue.push_back(bytes);
        *tick.lock().unwrap() = Instant::now();
        q.lanes[index].live.store(true, Release);
        Ok(())
    }))?;
    let lane = &r.lanes[index];
    let outcome = (|| {
        subscribe(&input)?;
        let mut seq = 0u8;
        let mut last = Instant::now();
        let mut active = false;
        while !r.stop.load(Acquire) {
            if received.lock().unwrap().elapsed() > Duration::from_secs(3) {
                return Err(Error::from_hresult(windows::core::HRESULT(
                    0x80004005u32 as i32,
                )));
            }
            let mut frame = lane.output.lock().unwrap().take();
            if active && frame.is_none() && last.elapsed() > Duration::from_millis(120) {
                frame = Some([0; 42]);
            }
            if let Some(mut data) = frame {
                let on = data[1] & 64 != 0 || data[17] & 64 != 0;
                if active || on {
                    for j in [1, 17] {
                        if j == 1 || index == 2 {
                            data[j] = (data[j] & 64) | 16 | seq;
                        }
                    }
                    write(&motor, &data)?;
                    seq = (seq + 1) & 15;
                    active = on;
                    last = Instant::now();
                }
            }
            thread::sleep(Duration::from_millis(4));
        }
        Ok(())
    })();
    let _ = input.RemoveValueChanged(token);
    let mut silence = [0u8; 42];
    silence[1] = 16;
    if index == 2 {
        silence[17] = 16;
    }
    let _ = write(&motor, &silence);
    let _ = service.Close();
    let _ = dev.Close();
    outcome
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
            if q.lanes[slot].busy.swap(true, AcqRel) {
                continue;
            }
            let link = q.clone();
            thread::spawn(move || {
                let failed = connect(&link, slot, addr, kind).is_err();
                let side = &link.lanes[slot];
                side.live.store(false, Release);
                side.input.lock().unwrap().clear();
                *side.output.lock().unwrap() = None;
                if failed {
                    link.error.store(-2, Release);
                    thread::sleep(Duration::from_millis(800));
                }
                side.busy.store(false, Release);
            });
        }
        Ok(())
    }))?;
    watcher.Start()?;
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
        if scan(q.clone(), pro != 0).is_err() {
            q.error.store(-1, Release)
        }
    });
    Arc::into_raw(r)
}
#[no_mangle]
unsafe extern "C" fn hd_stop(ptr: *const Radio) {
    let r = Arc::from_raw(ptr);
    r.stop.store(true, Release);
}
#[no_mangle]
unsafe extern "C" fn hd_mask(ptr: *const Radio) -> i32 {
    let r = &*ptr;
    let mut mask = 0;
    for (i, l) in r.lanes.iter().enumerate() {
        if l.live.load(Acquire) {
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
unsafe extern "C" fn hd_read(ptr: *const Radio, i: usize, out: *mut [u8; 62]) -> i32 {
    if let Some(report) = (&*ptr).lanes[i].input.lock().unwrap().pop_front() {
        *out = report;
        1
    } else {
        0
    }
}
#[no_mangle]
unsafe extern "C" fn hd_write(ptr: *const Radio, i: usize, data: *const [u8; 42]) {
    let l = &(&*ptr).lanes[i];
    if l.live.load(Acquire) {
        *l.output.lock().unwrap() = Some(*data)
    }
}
