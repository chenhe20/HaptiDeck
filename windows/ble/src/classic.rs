//! First-generation Joy-Cons use Windows Classic Bluetooth pairing and SDL.
//! Only SDL can mark a side ready. A Bluetooth record alone is not a gamepad.
use super::Apartment;
use std::{
    sync::{
        atomic::{AtomicBool, AtomicU32, Ordering::*},
        mpsc,
    },
    thread,
    time::{Duration, Instant},
};
use windows::{
    core::{Result, GUID},
    Devices::{Bluetooth::BluetoothDevice, Enumeration::*},
    Foundation::TypedEventHandler,
    Win32::Devices::Bluetooth::*,
};

const NAMES: [&str; 2] = ["Joy-Con (L)", "Joy-Con (R)"];
const HID: GUID = GUID::from_u128(0x00001124_0000_1000_8000_00805f9b34fb);
const UNPAIRED: u32 = 1;
const INCOMPLETE: u32 = 2;
const ASLEEP: u32 = 3;
const OPENING: u32 = 4;
static STATUS: AtomicU32 = AtomicU32::new(0);
static CHECKING: AtomicBool = AtomicBool::new(false);
static OP: AtomicU32 = AtomicU32::new(0);
static GENERATION: AtomicU32 = AtomicU32::new(0);

fn classify(connected: bool, services: Option<&[GUID]>) -> u32 {
    match services {
        Some(list) if !list.contains(&HID) => INCOMPLETE,
        _ if connected => OPENING,
        _ => ASLEEP,
    }
}

// Cached records only. Never remove a pairing or force-enable a missing
// service: Windows can remove the pairing if the first HID open fails.
fn cached() -> u32 {
    let query = BLUETOOTH_DEVICE_SEARCH_PARAMS {
        dwSize: size_of::<BLUETOOTH_DEVICE_SEARCH_PARAMS>() as u32,
        fReturnAuthenticated: true.into(),
        fReturnRemembered: true.into(),
        fReturnConnected: true.into(),
        ..Default::default()
    };
    let mut d = BLUETOOTH_DEVICE_INFO {
        dwSize: size_of::<BLUETOOTH_DEVICE_INFO>() as u32,
        ..Default::default()
    };
    let mut sides = [UNPAIRED; 2];
    unsafe {
        if let Ok(h) = BluetoothFindFirstDevice(&query, &mut d) {
            loop {
                let n = d
                    .szName
                    .iter()
                    .position(|x| *x == 0)
                    .unwrap_or(d.szName.len());
                if let Some(i) = NAMES
                    .iter()
                    .position(|name| name.encode_utf16().eq(d.szName[..n].iter().copied()))
                {
                    let mut services = [GUID::zeroed(); 16];
                    let mut count = services.len() as u32;
                    let ok = BluetoothEnumerateInstalledServices(
                        None,
                        &d,
                        &mut count,
                        Some(services.as_mut_ptr()),
                    ) == 0;
                    let list = if ok {
                        services.get(..count as usize)
                    } else {
                        None
                    };
                    sides[i] = sides[i].max(classify(d.fConnected.as_bool(), list));
                }
                if BluetoothFindNextDevice(h, &mut d).is_err() {
                    break;
                }
            }
            let _ = BluetoothFindDeviceClose(h);
        }
    }
    sides[0] | (sides[1] << 4)
}

const SEARCH: u32 = 1;
const PAIRING: u32 = 2;
const TIMEOUT: u32 = 3;
const FAILED: u32 = 4;
const AUTH: u32 = 5;
const MULTIPLE: u32 = 6;
const WAIT_HID: u32 = 7;

fn pair(side: usize, generation: u32) -> Result<u32> {
    let _apt = Apartment::enter()?;
    let selector = BluetoothDevice::GetDeviceSelectorFromPairingState(false)?;
    let watcher = DeviceInformation::CreateWatcherWithKindAqsFilterAndAdditionalProperties(
        &selector,
        None,
        DeviceInformationKind::AssociationEndpoint,
    )?;
    let (tx, rx) = mpsc::channel();
    let token = watcher.Added(&TypedEventHandler::<DeviceWatcher, DeviceInformation>::new(
        move |_, info| {
            let d = info.ok()?;
            if d.Name()?.to_string() == NAMES[side] && !d.Pairing()?.IsPaired()? {
                let _ = tx.send(d.clone());
            }
            Ok(())
        },
    ))?;
    watcher.Start()?;
    let deadline = Instant::now() + Duration::from_secs(22);
    let mut found: Option<DeviceInformation> = None;
    let mut multiple = false;
    let mut until = deadline;
    while Instant::now() < until && GENERATION.load(Acquire) == generation {
        if let Ok(next) = rx.recv_timeout(Duration::from_millis(100)) {
            if let Some(first) = &found {
                if first.Id()? != next.Id()? {
                    multiple = true;
                    break;
                }
            } else {
                found = Some(next);
                until = Instant::now() + Duration::from_millis(850);
            }
        }
    }
    let _ = watcher.Stop();
    let _ = watcher.RemoveAdded(token);
    if multiple {
        return Ok(MULTIPLE);
    }
    let Some(d) = found else { return Ok(TIMEOUT) };
    let pairing = d.Pairing()?;
    if pairing.IsPaired()? {
        return Ok(WAIT_HID);
    }
    if !pairing.CanPair()? || GENERATION.load(Acquire) != generation {
        return Ok(FAILED);
    }
    OP.store(((side as u32 + 1) << 4) | PAIRING, Release);
    // Standard Windows pairing. No custom consent handler or PIN override.
    let status = pairing.PairAsync()?.join()?.Status()?;
    use DevicePairingResultStatus as S;
    Ok(match status {
        S::Paired | S::AlreadyPaired => WAIT_HID,
        S::AuthenticationFailure | S::AuthenticationTimeout | S::AuthenticationNotAllowed => AUTH,
        _ => FAILED,
    })
}

// UI submits a side (1/2) explicitly. Zero cancels discovery, never unpairs.
#[no_mangle]
pub extern "C" fn hd_classic_pair(side: u32) {
    if side == 0 {
        GENERATION.fetch_add(1, AcqRel);
        // Discovery is cancellable. A submitted system pairing belongs to Windows.
        let _ = OP.fetch_update(AcqRel, Acquire, |op| ((op & 15) != PAIRING).then_some(0));
        return;
    }
    if side > 2
        || OP
            .fetch_update(AcqRel, Acquire, |op| {
                (!matches!(op & 15, SEARCH | PAIRING)).then_some(side << 4 | SEARCH)
            })
            .is_err()
    {
        return;
    }
    let tag = GENERATION.fetch_add(1, AcqRel).wrapping_add(1);
    thread::spawn(move || {
        let result = pair((side - 1) as usize, tag).unwrap_or(FAILED);
        if GENERATION.load(Acquire) != tag {
            let _ = OP.compare_exchange(side << 4 | PAIRING, 0, AcqRel, Acquire);
            return;
        }
        let finished = side << 4 | result;
        OP.store(finished, Release);
        for _ in 0..45 {
            thread::sleep(Duration::from_millis(100));
            if GENERATION.load(Acquire) != tag {
                return;
            }
        }
        let _ = OP.compare_exchange(finished, 0, AcqRel, Acquire);
    });
}

#[no_mangle]
pub extern "C" fn hd_classic_state(refresh: bool) -> u32 {
    if refresh && !CHECKING.swap(true, AcqRel) {
        thread::spawn(|| {
            STATUS.store(cached(), Release);
            CHECKING.store(false, Release);
        });
    }
    STATUS.load(Acquire) | (OP.load(Acquire) << 8)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn distinguish_incomplete_pairing_from_sleep() {
        assert_eq!(classify(false, Some(&[])), INCOMPLETE);
        assert_eq!(classify(true, Some(&[GUID::zeroed()])), INCOMPLETE);
        assert_eq!(classify(false, Some(&[HID])), ASLEEP);
        assert_eq!(classify(true, Some(&[HID])), OPENING);
        assert_eq!(classify(false, None), ASLEEP);
    }
}
