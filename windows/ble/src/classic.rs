//! First-generation Nintendo controllers use Classic Bluetooth. Discovery and
//! Windows pairing run off the UI thread. Only SDL confirms usable input.
use super::Apartment;
use std::{
    sync::{
        atomic::{AtomicBool, AtomicU32, Ordering::*},
        mpsc, Arc, Mutex,
    },
    thread,
    time::{Duration, Instant},
};
use windows::{
    core::{Result, GUID},
    Devices::{
        Bluetooth::BluetoothDevice,
        Enumeration::{
            DeviceInformation, DeviceInformationKind, DeviceInformationUpdate,
            DevicePairingResultStatus as PairStatus, DeviceWatcher,
        },
    },
    Foundation::TypedEventHandler,
    Win32::{
        Devices::Bluetooth::*,
        Foundation::{HANDLE, HWND},
        Networking::WinSock::*,
    },
};

const NAMES: [&str; 3] = ["Joy-Con (L)", "Joy-Con (R)", "Pro Controller"];
const HID: GUID = GUID::from_u128(0x00001124_0000_1000_8000_00805f9b34fb);
const UNPAIRED: u32 = 1;
const INCOMPLETE: u32 = 2;
const ASLEEP: u32 = 3;
const OPENING: u32 = 4;

const SEARCH: u32 = 1;
const PAIRING: u32 = 2;
const TIMEOUT: u32 = 3;
const FAILED: u32 = 4;
const AUTH: u32 = 5;
const MULTIPLE: u32 = 6;
const WAIT_HID: u32 = 7;
const UNAVAILABLE: u32 = 8;

// One nibble per controller, L / R / Pro, with independent progress.
fn pack(v: [u32; 3]) -> u32 {
    v[0] | v[1] << 4 | v[2] << 8
}
static STATUS: AtomicU32 = AtomicU32::new(0);
static CHECKING: AtomicBool = AtomicBool::new(false);
static JOB: Mutex<(u32, [u32; 3])> = Mutex::new((0, [0; 3]));
static RADIO: Mutex<()> = Mutex::new(());

fn device_info(addr: u64) -> BLUETOOTH_DEVICE_INFO {
    let mut d = BLUETOOTH_DEVICE_INFO {
        dwSize: size_of::<BLUETOOTH_DEVICE_INFO>() as u32,
        ..Default::default()
    };
    d.Address.Anonymous.ullLong = addr;
    d
}
fn slot(d: &BLUETOOTH_DEVICE_INFO) -> Option<usize> {
    let n = d
        .szName
        .iter()
        .position(|x| *x == 0)
        .unwrap_or(d.szName.len());
    NAMES
        .iter()
        .position(|name| name.encode_utf16().eq(d.szName[..n].iter().copied()))
}
fn classify(connected: bool, services: Option<&[GUID]>) -> u32 {
    match services {
        Some(list) if !list.contains(&HID) => INCOMPLETE,
        _ if connected => OPENING,
        _ => ASLEEP,
    }
}
fn state(d: &BLUETOOTH_DEVICE_INFO) -> u32 {
    if !d.fAuthenticated.as_bool() && !d.fConnected.as_bool() {
        return UNPAIRED;
    }
    let mut services = [GUID::zeroed(); 16];
    let mut count = services.len() as u32;
    let ok = unsafe {
        BluetoothEnumerateInstalledServices(None, d, &mut count, Some(services.as_mut_ptr()))
    } == 0;
    classify(
        d.fConnected.as_bool(),
        if ok {
            services.get(..count as usize)
        } else {
            None
        },
    )
}
fn records() -> Vec<BLUETOOTH_DEVICE_INFO> {
    let query = BLUETOOTH_DEVICE_SEARCH_PARAMS {
        dwSize: size_of::<BLUETOOTH_DEVICE_SEARCH_PARAMS>() as u32,
        fReturnAuthenticated: true.into(),
        fReturnRemembered: true.into(),
        fReturnConnected: true.into(),
        ..Default::default()
    };
    let mut d = device_info(0);
    let mut devices = Vec::new();
    unsafe {
        if let Ok(h) = BluetoothFindFirstDevice(&query, &mut d) {
            loop {
                if slot(&d).is_some() {
                    devices.push(d);
                }
                if BluetoothFindNextDevice(h, &mut d).is_err() {
                    break;
                }
            }
            let _ = BluetoothFindDeviceClose(h);
        }
    }
    devices
}

fn cached() -> [u32; 3] {
    let mut states = [UNPAIRED; 3];
    for d in records() {
        if let Some(i) = slot(&d) {
            states[i] = states[i].max(state(&d));
        }
    }
    states
}

struct Sockets;
impl Drop for Sockets {
    fn drop(&mut self) {
        unsafe {
            let _ = WSACleanup();
        }
    }
}
struct Lookup(HANDLE);
impl Drop for Lookup {
    fn drop(&mut self) {
        unsafe {
            WSALookupServiceEnd(self.0);
        }
    }
}

// A fresh BR/EDR inquiry also sees controllers absent from the unpaired
// DeviceWatcher. Resolve the radio address in Windows rather than trusting
// a display name or an old cached "connected" flag.
fn inquiry() -> Option<Vec<BLUETOOTH_DEVICE_INFO>> {
    let q = WSAQUERYSETW {
        dwSize: size_of::<WSAQUERYSETW>() as u32,
        dwNameSpace: NS_BTH,
        ..Default::default()
    };
    let flags = LUP_CONTAINERS | LUP_FLUSHCACHE | LUP_RETURN_ADDR | LUP_RETURN_NAME;
    let mut handle = HANDLE::default();
    let mut results = Vec::new();
    unsafe {
        if WSALookupServiceBeginW(&q, flags, &mut handle) != 0 {
            return None;
        }
        let _lookup = Lookup(handle);
        loop {
            // The provider stores the query and its referenced data in this buffer.
            let mut buf = [0u64; 2048];
            let mut len = size_of_val(&buf) as u32;
            let out = buf.as_mut_ptr().cast::<WSAQUERYSETW>();
            if WSALookupServiceNextW(handle, flags, &mut len, Some(out)) != 0 {
                return match WSAGetLastError() {
                    WSA_E_NO_MORE | WSAENOMORE => Some(results),
                    _ => None,
                };
            }
            let out = &*out;
            if out.dwNumberOfCsAddrs == 0 || out.lpcsaBuffer.is_null() {
                continue;
            }
            let remote = (*out.lpcsaBuffer).RemoteAddr;
            if remote.lpSockaddr.is_null()
                || remote.iSockaddrLength < size_of::<SOCKADDR_BTH>() as i32
            {
                continue;
            }
            let b = remote.lpSockaddr.cast::<SOCKADDR_BTH>().read_unaligned();
            if b.addressFamily != AF_BTH || b.btAddr == 0 {
                continue;
            }
            let mut d = device_info(b.btAddr);
            if BluetoothGetDeviceInfo(None, &mut d) == 0 && slot(&d).is_some() {
                results.push(d);
            }
        }
    }
}
fn address(d: &BLUETOOTH_DEVICE_INFO) -> u64 {
    unsafe { d.Address.Anonymous.ullLong }
}
fn current(tag: u32) -> bool {
    JOB.lock().unwrap().0 == tag
}
fn publish(tag: u32, phases: [u32; 3]) -> bool {
    let mut job = JOB.lock().unwrap();
    if job.0 != tag {
        return false;
    }
    job.1 = phases;
    true
}
// Return None only when WinRT cannot expose a pairable endpoint. Never
// re-prompt after Windows has already handled a pairing request.
fn winrt_pair(addr: u64, side: usize, tag: u32) -> Result<Option<u32>> {
    let dev = BluetoothDevice::FromBluetoothAddressAsync(addr)?.join()?;
    let info = dev.DeviceInformation()?;
    let name = info.Name()?.to_string();
    if dev.BluetoothAddress()? != addr || (!name.is_empty() && name != NAMES[side]) {
        return Ok(Some(FAILED));
    }
    pair_endpoint(&info, tag)
}
fn pair_endpoint(info: &DeviceInformation, tag: u32) -> Result<Option<u32>> {
    let pair = info.Pairing()?;
    if pair.IsPaired()? {
        return Ok(Some(WAIT_HID));
    }
    if !pair.CanPair()? {
        return Ok(None);
    }
    if !current(tag) {
        return Ok(Some(FAILED));
    }
    let attempt = pair.PairAsync()?;
    Ok(Some(
        attempt
            .join()
            .and_then(|r| r.Status())
            .map(pair_result)
            .unwrap_or(FAILED),
    ))
}
// Windows can publish a disappearing endpoint just after UnpairAsync.
// Only transient discovery failures are eligible for a limited retry.
fn pair_result(status: PairStatus) -> u32 {
    match status {
        PairStatus::Paired | PairStatus::AlreadyPaired => WAIT_HID,
        PairStatus::AuthenticationFailure
        | PairStatus::AuthenticationTimeout
        | PairStatus::AuthenticationNotAllowed => AUTH,
        PairStatus::NotReadyToPair
        | PairStatus::OperationAlreadyInProgress
        | PairStatus::NotPaired
        | PairStatus::Failed => SEARCH,
        _ => FAILED,
    }
}
fn connect(mut d: BLUETOOTH_DEVICE_INFO, side: usize, tag: u32, owner: usize) -> u32 {
    if !current(tag) {
        return FAILED;
    }
    let addr = address(&d);
    let was_paired = d.fAuthenticated.as_bool();
    if !was_paired {
        match winrt_pair(addr, side, tag).ok().flatten() {
            Some(WAIT_HID) => {}
            Some(error) => return error,
            None => {
                if !current(tag) || owner == 0 {
                    return FAILED;
                }
                // Use the normal Windows wizard, with no PIN or consent override.
                let parent = HWND(owner as *mut _);
                let code = unsafe {
                    BluetoothAuthenticateDeviceEx(
                        Some(parent),
                        None,
                        &mut d,
                        None,
                        MITMProtectionNotDefined,
                    )
                };
                if code != 0 && code != windows::Win32::Foundation::ERROR_ALREADY_INITIALIZED.0 {
                    return AUTH;
                }
            }
        }
    }
    // Pairing can complete before Plug and Play installs the input service.
    // Only enable HID for this exact authenticated controller, never unpair.
    for round in 0..9 {
        if !current(tag) {
            return FAILED;
        }
        if unsafe { BluetoothGetDeviceInfo(None, &mut d) } == 0
            && slot(&d) == Some(side)
            && d.fAuthenticated.as_bool()
        {
            let s = state(&d);
            if s == OPENING {
                return WAIT_HID;
            }
            if round == 8 && s == INCOMPLETE && (!was_paired || d.fConnected.as_bool()) {
                if !current(tag) {
                    return FAILED;
                }
                if unsafe { BluetoothSetServiceState(None, &d, &HID, BLUETOOTH_SERVICE_ENABLE) }
                    != 0
                {
                    return FAILED;
                }
            }
        }
        thread::sleep(Duration::from_millis(250));
    }
    WAIT_HID
}
fn candidates(devices: &[BLUETOOTH_DEVICE_INFO], side: usize) -> Vec<BLUETOOTH_DEVICE_INFO> {
    let mut found = Vec::new();
    for d in devices {
        if slot(d) != Some(side) || d.ulClassofDevice & 0x1f00 != 0x0500 {
            continue;
        }
        if !found.iter().any(|other| address(other) == address(d)) {
            found.push(*d);
        }
    }
    found
}
// Only an explicit repair command can reach this path, never normal search.
// A connected device or an ambiguous pair of identical controllers is ineligible.
fn repair(side: usize, owner: usize, tag: u32, english: bool) -> u32 {
    use windows::{
        core::{w, HSTRING},
        Win32::UI::WindowsAndMessaging::*,
    };
    let list = candidates(&records(), side);
    let [mut d] = list.as_slice() else {
        return if list.is_empty() { SEARCH } else { MULTIPLE };
    };
    if d.fConnected.as_bool() {
        return WAIT_HID;
    }
    if owner == 0 || !d.fAuthenticated.as_bool() || !current(tag) {
        return FAILED;
    }
    let name = NAMES[side];
    let msg = if english {
        format!("Remove the saved pairing for {name} and search again?\n\nHold SYNC on this controller until the lights cycle, then choose Yes.")
    } else {
        format!("移除 {name} 的旧配对并重新搜索？\n\n请先长按这只手柄的 SYNC 键，等指示灯来回闪烁后再点「是」。")
    };
    let answer = unsafe {
        MessageBoxW(
            Some(HWND(owner as *mut _)),
            &HSTRING::from(msg),
            w!("HaptiDeck"),
            MB_YESNO | MB_DEFBUTTON2 | MB_ICONQUESTION,
        )
    };
    if answer != IDYES || !current(tag) {
        return 0;
    }
    if unsafe { BluetoothGetDeviceInfo(None, &mut d) } != 0 || slot(&d) != Some(side) {
        return FAILED;
    }
    if d.fConnected.as_bool() {
        return WAIT_HID;
    }
    if !d.fAuthenticated.as_bool() || !current(tag) {
        return FAILED;
    }
    if unsafe { BluetoothRemoveDevice(&d.Address) } != 0 {
        return FAILED;
    }
    thread::sleep(Duration::from_millis(500));
    SEARCH
}

// Windows can expose an unpaired controller to the association endpoint
// watcher before it appears in the classic device cache. Keep the actual
// pairing object, including devices whose name arrives in a later update.
struct Watch {
    watcher: DeviceWatcher,
    added: i64,
    updated: i64,
    removed: i64,
    devices: Arc<Mutex<Vec<DeviceInformation>>>,
}
impl Drop for Watch {
    fn drop(&mut self) {
        let _ = self.watcher.Stop();
        let _ = self.watcher.RemoveAdded(self.added);
        let _ = self.watcher.RemoveUpdated(self.updated);
        let _ = self.watcher.RemoveRemoved(self.removed);
    }
}
impl Watch {
    fn start() -> Result<Self> {
        let selector = BluetoothDevice::GetDeviceSelectorFromPairingState(false)?;
        let watcher = DeviceInformation::CreateWatcherWithKindAqsFilterAndAdditionalProperties(
            &selector,
            None,
            DeviceInformationKind::AssociationEndpoint,
        )?;
        let devices = Arc::new(Mutex::new(Vec::<DeviceInformation>::new()));
        let pending = devices.clone();
        let added = watcher.Added(&TypedEventHandler::<DeviceWatcher, DeviceInformation>::new(
            move |_, item| {
                let d = item.ok()?;
                let id = d.Id()?;
                let mut v = pending.lock().unwrap();
                v.retain(|old| old.Id().ok().as_ref() != Some(&id));
                v.push(d.clone());
                Ok(())
            },
        ))?;
        let pending = devices.clone();
        let updated = watcher.Updated(&TypedEventHandler::<
            DeviceWatcher,
            DeviceInformationUpdate,
        >::new(move |_, item| {
            let update = item.ok()?;
            let id = update.Id()?;
            let old = pending
                .lock()
                .unwrap()
                .iter()
                .find(|d| d.Id().ok().as_ref() == Some(&id))
                .cloned();
            if let Some(d) = old {
                let _ = d.Update(update);
            }
            Ok(())
        }))?;
        let pending = devices.clone();
        let removed = watcher.Removed(&TypedEventHandler::<
            DeviceWatcher,
            DeviceInformationUpdate,
        >::new(move |_, item| {
            let id = item.ok()?.Id()?;
            pending
                .lock()
                .unwrap()
                .retain(|d| d.Id().ok().as_ref() != Some(&id));
            Ok(())
        }))?;
        let w = Self {
            watcher,
            added,
            updated,
            removed,
            devices,
        };
        w.watcher.Start()?;
        Ok(w)
    }
    fn found(&self, i: usize) -> Vec<DeviceInformation> {
        let devices = self.devices.lock().unwrap().clone();
        devices
            .into_iter()
            .filter(|d| {
                d.Name().is_ok_and(|n| n.to_string() == NAMES[i])
                    && d.Pairing()
                        .is_ok_and(|p| p.IsPaired() == Ok(false) && p.CanPair() == Ok(true))
            })
            .collect()
    }
}

// Service discovery briefly opens an ACL even if there is no gamepad.
// Check actual input separately and never count this as a connected pad.
fn query_hid(addr: u64) -> bool {
    use windows::core::PWSTR;
    let remote = SOCKADDR_BTH {
        addressFamily: AF_BTH,
        btAddr: addr,
        ..Default::default()
    };
    let mut context = [0u16; 128];
    let mut length = context.len() as u32;
    let mut service = HID;
    unsafe {
        if WSAAddressToStringW(
            std::ptr::addr_of!(remote).cast(),
            size_of::<SOCKADDR_BTH>() as u32,
            None,
            PWSTR(context.as_mut_ptr()),
            &mut length,
        ) != 0
        {
            return false;
        }
        let req = WSAQUERYSETW {
            dwSize: size_of::<WSAQUERYSETW>() as u32,
            dwNameSpace: NS_BTH,
            lpServiceClassId: &mut service,
            lpszContext: PWSTR(context.as_mut_ptr()),
            ..Default::default()
        };
        let mut h = HANDLE::default();
        let flags = LUP_FLUSHCACHE | LUP_RETURN_BLOB;
        if WSALookupServiceBeginW(&req, flags, &mut h) != 0 {
            return false;
        }
        let _lookup = Lookup(h);
        let mut buf = [0u64; 2048];
        let mut size = size_of_val(&buf) as u32;
        WSALookupServiceNextW(h, flags, &mut size, Some(buf.as_mut_ptr().cast())) == 0
    }
}

static OPEN_INPUT: AtomicU32 = AtomicU32::new(0);
const REPAIR_NEEDED: u32 = 9;
static INQUIRY_LOCK: Mutex<()> = Mutex::new(());
enum Report {
    Found(Vec<BLUETOOTH_DEVICE_INFO>),
    Contact(usize),
}
fn native_scan(tag: u32, until: Instant, tx: mpsc::Sender<Report>) {
    // Never let the Windows provider's multi-second radio calls hold up
    // matching, cancellation or pairing the other Joy-Con.
    let _gate = INQUIRY_LOCK.lock().unwrap();
    if !current(tag) || unsafe { WSAStartup(0x0202, &mut WSADATA::default()) } != 0 {
        return;
    }
    let _sockets = Sockets;
    let mut tried = [false; 3];
    while current(tag) && Instant::now() < until && JOB.lock().unwrap().1.contains(&SEARCH) {
        if let Some(devices) = inquiry() {
            if !current(tag) || tx.send(Report::Found(devices.clone())).is_err() {
                return;
            }
            for (i, hit) in tried.iter_mut().enumerate() {
                if *hit || !current(tag) || JOB.lock().unwrap().1[i] != SEARCH {
                    continue;
                }
                let choices = candidates(&devices, i);
                if let [d] = choices.as_slice() {
                    if d.fAuthenticated.as_bool() && !d.fConnected.as_bool() {
                        *hit = true;
                        if query_hid(address(d)) && tx.send(Report::Contact(i)).is_err() {
                            return;
                        }
                    }
                }
            }
        }
        thread::sleep(Duration::from_millis(450));
    }
}

fn scan(tag: u32, mut phases: [u32; 3], owner: usize, repair_side: Option<(usize, bool)>) {
    // A cancelled OS inquiry may still be completing. Never overlap two
    // requests, and do not let an old worker overwrite a newer session.
    let _radio = RADIO.lock().unwrap();
    if !current(tag) {
        return;
    }
    let apt = Apartment::enter();
    if apt.is_err() || unsafe { WSAStartup(0x0202, &mut WSADATA::default()) } != 0 {
        publish(
            tag,
            phases.map(|p| if p == SEARCH { UNAVAILABLE } else { p }),
        );
        return;
    }
    let _sockets = Sockets;
    if let Some((i, english)) = repair_side {
        phases[i] = repair(i, owner, tag, english);
        if !publish(tag, phases) {
            return;
        }
    }
    let until = Instant::now() + Duration::from_secs(45);
    let (tx, rx) = mpsc::channel();
    let watch = Watch::start().ok();
    thread::spawn(move || native_scan(tag, until, tx));
    let mut scanned = false;
    let mut holding = [None; 3];
    let mut waiting = [None; 3];
    let mut reachable = [false; 3];
    let mut retries = [0u8; 3];
    let mut retry_at = [Instant::now(); 3];
    let mut latest = Vec::new();
    while current(tag) {
        let now = Instant::now();
        for report in rx.try_iter() {
            match report {
                Report::Found(devices) => {
                    latest = devices;
                    scanned = true;
                }
                Report::Contact(i) => {
                    reachable[i] = true;
                }
            }
        }
        let opened = OPEN_INPUT.load(Acquire);
        for i in 0..3 {
            let phase = phases[i];
            if phase != SEARCH && phase != WAIT_HID {
                continue;
            }
            if opened & (1 << i) != 0 {
                phases[i] = 0;
                continue;
            }
            let status = (STATUS.load(Acquire) >> (i * 4)) & 15;
            if phase == WAIT_HID || reachable[i] || status == OPENING {
                let since = waiting[i].get_or_insert(now);
                if now.duration_since(*since) >= Duration::from_secs(6) {
                    phases[i] = if status == ASLEEP || status == INCOMPLETE {
                        REPAIR_NEEDED
                    } else {
                        FAILED
                    };
                } else {
                    phases[i] = WAIT_HID;
                }
                continue;
            }
            if now >= until {
                phases[i] = if scanned || watch.is_some() {
                    TIMEOUT
                } else {
                    UNAVAILABLE
                };
                continue;
            }
            if now < retry_at[i] {
                continue;
            }
            let endpoints = watch.as_ref().map(|w| w.found(i)).unwrap_or_default();
            let mut native = candidates(&latest, i);
            native.retain(|d| {
                !d.fAuthenticated.as_bool() || (d.fConnected.as_bool() && state(d) == INCOMPLETE)
            });
            if native.len() > 1 || endpoints.len() > 1 {
                phases[i] = MULTIPLE;
                continue;
            }
            if native.is_empty() && endpoints.is_empty() {
                holding[i] = None;
                continue;
            }
            // Give Windows time to report another controller of the same kind.
            if now.duration_since(*holding[i].get_or_insert(now)) < Duration::from_millis(650) {
                continue;
            }
            phases[i] = PAIRING;
            if !publish(tag, phases) {
                return;
            }
            let result = if let Some(info) = endpoints.first() {
                pair_endpoint(info, tag).ok().flatten()
            } else {
                None
            };
            phases[i] = match (result, native.first()) {
                (Some(outcome), _) => outcome,
                (None, Some(d)) => connect(*d, i, tag, owner),
                _ => SEARCH,
            };
            if phases[i] == SEARCH {
                retries[i] += 1;
                if retries[i] >= 4 {
                    phases[i] = FAILED;
                } else {
                    retry_at[i] = Instant::now() + Duration::from_secs(2u64.pow(retries[i] as u32));
                    holding[i] = None;
                    latest.retain(|d| slot(d) != Some(i));
                }
            }
            if !publish(tag, phases) {
                return;
            }
        }
        if !publish(tag, phases) || !phases.iter().any(|&p| p == SEARCH || p == WAIT_HID) {
            break;
        }
        thread::sleep(Duration::from_millis(110));
    }
}

fn requested(mask: u32) -> [u32; 3] {
    std::array::from_fn(|i| if mask & (1 << i) != 0 { SEARCH } else { 0 })
}
#[no_mangle]
pub extern "C" fn hd_classic_pair(mask: u32, owner: usize) {
    if mask > 4 {
        return;
    }
    begin(mask, owner, None);
}
#[no_mangle]
pub extern "C" fn hd_classic_repair(side: u32, owner: usize, english: bool) {
    if side < 3 {
        let other = if side < 2 && JOB.lock().unwrap().1[1 - side as usize] == SEARCH {
            1 << (1 - side)
        } else {
            0
        };
        begin((1 << side) | other, owner, Some((side as usize, english)));
    }
}
fn begin(mask: u32, owner: usize, repair_side: Option<(usize, bool)>) {
    let mut phases = requested(mask);
    if let Some((i, _)) = repair_side {
        phases[i] = PAIRING;
    }
    let tag = {
        let mut job = JOB.lock().unwrap();
        job.0 = job.0.wrapping_add(1);
        job.1 = phases;
        job.0
    };
    if mask != 0 {
        thread::spawn(move || scan(tag, phases, owner, repair_side));
    }
}

#[no_mangle]
pub extern "C" fn hd_classic_state(refresh: bool, opened: u32) -> u32 {
    OPEN_INPUT.store(opened, Release);
    if refresh && !CHECKING.swap(true, AcqRel) {
        thread::spawn(|| {
            STATUS.store(pack(cached()), Release);
            CHECKING.store(false, Release);
        });
    }
    STATUS.load(Acquire) | (pack(JOB.lock().unwrap().1) << 12)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn pad(side: usize, addr: u64) -> BLUETOOTH_DEVICE_INFO {
        let mut d = device_info(addr);
        d.ulClassofDevice = 0x2508;
        for (x, v) in d.szName.iter_mut().zip(NAMES[side].encode_utf16()) {
            *x = v;
        }
        d
    }
    #[test]
    fn distinguish_incomplete_pairing_from_sleep() {
        assert_eq!(classify(false, Some(&[])), INCOMPLETE);
        assert_eq!(classify(true, Some(&[GUID::zeroed()])), INCOMPLETE);
        assert_eq!(classify(false, Some(&[HID])), ASLEEP);
        assert_eq!(classify(true, Some(&[HID])), OPENING);
        assert_eq!(classify(false, None), ASLEEP);
    }
    #[test]
    fn independent_lanes_and_duplicate_filter() {
        assert_eq!(requested(3), [SEARCH, SEARCH, 0]);
        assert_eq!(requested(2), [0, SEARCH, 0]);
        assert_eq!(requested(4), [0, 0, SEARCH]);
        assert_eq!(pack([WAIT_HID, SEARCH, 0]), 0x17);
        let mut fake = pad(2, 11);
        fake.ulClassofDevice = 0x0404;
        let list = [pad(1, 5), pad(0, 6), pad(1, 5), pad(2, 7), pad(0, 9), fake];
        assert_eq!(candidates(&list, 0).len(), 2);
        assert_eq!(candidates(&list, 1).len(), 1);
        assert_eq!(address(&candidates(&list, 2)[0]), 7);
    }
    #[test]
    fn retry_stale_records_but_respect_user_and_authentication() {
        assert_eq!(pair_result(PairStatus::NotReadyToPair), SEARCH);
        assert_eq!(pair_result(PairStatus::OperationAlreadyInProgress), SEARCH);
        assert_eq!(pair_result(PairStatus::PairingCanceled), FAILED);
        assert_eq!(pair_result(PairStatus::AccessDenied), FAILED);
        assert_eq!(pair_result(PairStatus::AuthenticationFailure), AUTH);
        assert_eq!(pair_result(PairStatus::Paired), WAIT_HID);
    }
    #[test]
    fn cancellation_invalidates_older_scan() {
        hd_classic_pair(0, 0);
        let tag = JOB.lock().unwrap().0;
        hd_classic_pair(0, 0);
        assert!(!publish(tag, [PAIRING, 0, 0]));
        assert_eq!(hd_classic_state(false, 0) >> 12, 0);
    }
    #[test]
    #[ignore = "requires a Windows Bluetooth radio"]
    fn real_inquiry() {
        assert_eq!(unsafe { WSAStartup(0x0202, &mut WSADATA::default()) }, 0);
        let _sockets = Sockets;
        let devices = inquiry().expect("Classic Bluetooth scan");
        for d in devices {
            println!(
                "{} class={:x} state={}",
                NAMES[slot(&d).unwrap()],
                d.ulClassofDevice,
                state(&d)
            );
        }
    }
}
