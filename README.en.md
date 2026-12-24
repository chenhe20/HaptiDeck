# HaptiDeck

[简体中文](README.md) · English　|　[Downloads](https://github.com/chenhe20/HaptiDeck/releases) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY.md)

**Feel music through your controller and play along.** Kicks give a short pulse. A bass slide shifts weight between the grips. Turn on DJ to sweep a filter with the sticks, slice a loop with the shoulder buttons or scratch with the touchpad.

## Downloads and first run

| Platform | Download | First run |
| --- | --- | --- |
| Windows 10 / 11 x64 | [v0.13.0 offline installer · Build 48](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-0.13.0.48-Windows-x64-Setup.exe) | Connect your usual headphones or speakers first. System mix is preselected on supported default outputs. Read the safety note below before installing |
| macOS 14.4+ · Apple Silicon | [Mac packages in Releases](https://github.com/chenhe20/HaptiDeck/releases) · [Build from source](#building-and-testing) | Move HaptiDeck.app to Applications, open it and click the double waveform in the menu bar |
| Android 10+ · arm64 / x86_64 | [v0.12.0 preview APK](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.12.0) | Enable system audio in Settings and grant access, or try the built-in beat. The Android section describes additional features in the source build |

> [!WARNING]
> **The Windows installer is unsigned.** The optional PRI System Rack 1.0.1 and its audio processing object (APO) are also unsigned. Enabling System mix requires administrator approval, backs up and replaces the selected device’s effects and briefly interrupts audio. PRI sets `DisableProtectedAudioDG` to `1` system-wide. This reduces Windows audio protection and may affect protected playback. **The setting persists after uninstall.** To keep existing protection, uncheck System mix during setup. Local mixing and system audio haptics remain available. [Setup, uninstall and recovery](windows/pri/README.md)

1. Choose your controller model, click Connect and follow the pairing illustration. Open the gear at the bottom right and check the master switch.
2. Play music and look for a moving waveform. Press a shoulder button and check the input history. On Windows you can start with Jam or open an MP3, FLAC or PCM WAV file (up to 96 MB for WAV).
3. To change sound from an external player, select system audio and enable DJ. On Windows, also check that System mix is active on your current output. A moving waveform alone confirms audio analysis.

[![HaptiDeck music haptics demo](docs/motion.jpg)](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K.mp4)

[Silent demo](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K-Silent.mp4) · [Nintendo guide](docs/nintendo.md) · [Blender models and references](film/show/README.md)

## How desktop audio works

### macOS

A [Core Audio process tap](Sources/Capture.swift) captures system audio. Bass energy, transients and the stereo balance drive the controller. In haptics-only mode, normal playback continues. With DJ active on a compatible stereo output, HaptiDeck excludes its own playback from the tap and uses `mutedWhenTapped` to silence the captured original while processing it. A private aggregate device sends the processed stereo stream back to the current output. You hear one copy of the music. The player timeline and default output stay unchanged. If mixing fails, the app restores normal playback and retries.

Allow system audio recording when prompted. Direct Bluetooth connections also require Bluetooth access. Local builds use an ad hoc signature and have no Apple notarization. If access fails, check System Settings → Privacy & Security → Screen & System Audio Recording, then reopen the app. [Mac guide](RUN.md)

### Windows

| Mode | Audio path | What you hear |
| --- | --- | --- |
| System haptics | WASAPI process loopback excludes HaptiDeck where supported, with default endpoint loopback as a fallback | Original playback. Analysis drives the waveform, motors and lights without replaying the captured sound |
| System mix | Shared-mode Windows output → PRI APO → [HaptiDeck VST3](windows/vst3/README.md) → current device | The plug-in processes the original samples in the audio callback. Player volume, default device and app routing stay unchanged. After about 160 ms without control data the plug-in passes audio through |
| Jam or local music | In-app decoder → [mix engine](Sources/Engine.cpp) → default output | Processed sound without PRI. Return to system audio to finish |

The offline installer includes the WebView2 runtime installer, PRI and the plug-in. With System mix selected, confirm the output and approve elevation. Setup configures the rack, loads the plug-in and checks audio callbacks with silence. No manual plug-in selection or virtual sound card is required. Setup stops automatic configuration if it finds a conflicting PRI rack. Silent installation and extraction alone leave PRI disabled.

HaptiDeck follows the default playback device among outputs you have enabled. When switching to new headphones or speakers for the first time, enable mixing in the panel and confirm the device. Closing the window leaves tray controls available. The uninstaller offers to restore effects on devices configured by this package. Remove PRI separately if needed. The [experimental native APO](windows/apo/README.md) is a separate project. This installer uses PRI.

## Controller compatibility

| Controller | Connection and controls | Known limits |
| --- | --- | --- |
| DualSense | With the pad off, hold Create + PS until the light flashes quickly and pair in system Bluetooth settings. USB is also available on Windows. Touchpad, light bar, triggers and tilt controls | Bluetooth waveform haptics and controller audio on Windows are experimental. Speaker output needs an original pad and writable HID access. Latency and rapid input behavior vary |
| Original Switch Pro | On Windows select the model under Connect, hold the top SYNC button and start pairing in the app. Mac uses Bluetooth HID | Windows vibration depends on the driver and output channel. Some connections may provide input alone |
| Original Joy-Con L / R | On Windows hold both inner SYNC buttons until the lights chase, then start pairing once. If one is already active, only the missing side is searched. Mac supports one or both | Windows testing encountered missed discovery and brief connections followed by drops. Stable dual pairing remains unconfirmed |
| Joy-Con 2 L / R | Select the model and hold each inner SYNC button. Direct Bluetooth LE supports one or both halves, motion drums and stereo gestures | Dual input and strikes were tested on Mac. Windows tracks each side separately. Quality depends on the adapter |
| Switch 2 Pro | Select the model and hold the top SYNC button for direct Bluetooth LE | Physical testing on Mac is pending. Low battery can leave input working without vibration on Windows |

Bluetooth DualSense buttons and touchpad input have been observed on the Windows test PC. Automated checks cover five controller profiles, simulated input and audio processing. A full clean install on a second Windows machine and matched cross-platform latency measurements are still pending. [Nintendo pairing and controls](docs/nintendo.md)

## Mac menu bar

Click the icon to open the panel. Right-click or Control-click to toggle haptics, connect, open settings, change language or quit. Reopen HaptiDeck.app if the menu bar icon is hidden. The gear opens Settings, with the master switch at the top. Parameters remain editable while paused. Choose Simplified Chinese, English or the system language.

The panel shows the last six actions above the waveform and highlights the latest one. Lower meters show grip strength or filter range. The short bar on the right shows stereo phase. Joy-Con and Joy-Con 2 support separate drum sounds for each hand, accented double hits and alternating strikes.

<img src="docs/key-icons.png" width="292" alt="DualSense, Switch Pro and Joy-Con input history and mix feedback">

<p><img src="docs/sequence.png" width="300" alt="Six recent actions and R1 loop">　<img src="docs/waiting.png" width="300" alt="Waiting for a controller"></p>

## Playing

| Control | Typical DJ action |
| --- | --- |
| Left stick, vertical / horizontal | Bend pitch, reverse or speed up |
| Right stick, vertical / horizontal | Cut lows or highs, short or long echo |
| Face buttons, left / bottom / right / top | Scratch, drop, echo, triplet slice |
| L1 / R1 and L2 / R2 | Half-beat or quarter-beat loops and continuous pitch shifts |
| D-pad ↑ → ↓ ← | +12, +7, −12, −5 semitones |

Mappings vary by controller and audio mode. See the [Mac guide](RUN.md) for tilt, motion instruments, speaker output and detailed mappings.

## Android

The v0.12.0 APK supports basic playback capture. The current source build prefers music sessions exposed by players. Android labels RECORD_AUDIO as microphone access. HaptiDeck uses it for [Visualizer](https://developer.android.com/reference/android/media/audiofx/Visualizer) waveforms and spectrum data without opening the microphone. Nearby devices permission is needed for direct Nintendo Bluetooth LE.

Select apps under Settings → Audio scope. Selecting apps disables global spectrum fallback. Pause and resume playback to let compatible players announce their sessions again.

| Available signal | Behavior |
| --- | --- |
| Music session and available equalizer | Stick sweeps, high-pass and low-pass filtering, trigger emphasis and rhythmic gates. An active third-party equalizer keeps control |
| Spectrum | Loudness and bass drive the waveform and haptics. Calls restrict analysis to individual player sessions |
| No player effects session | Optional playback capture asks for screen-sharing permission. Eligible media can drive haptics and added effects while the player keeps its original sound |
| No audio signal | Controller input and built-in beat remain available |

In player mode, D-pad ↓ → ↑ ← plays a kick, snare, closed hi-hat and rimshot. Hold the hi-hat to repeat. R3, Create and Options trigger a bell, rewind and riser. In a music session, use the sticks for filters, the touchpad to scratch and the shoulder buttons for rhythmic gates. Rotate both Joy-Con outwards to cut bass and widen compatible outputs. Bring them back slowly for echo or quickly for a downbeat. Sample-level reversal, pitch shifting and looping require local playback or exclusive mixing.

Playback capture filters by Android UID, so apps sharing a UID count as one source. Players can block capture. The optional [LiveMix development helper](android/route/README.md) is limited to testing with all apps selected. Local playback supports stereo PCM16 WAV up to 32 MB at 16–96 kHz.

System controller input requires the foreground app. The playback service handles direct Nintendo BLE. Writable authorized USB controllers take priority, followed by system controllers with vibration. Phone fallback is off by default. Android 12+ can expose DualSense lighting and sensors. Hold L3 or R3 for 180 ms and tilt for space or echo. Adaptive triggers require writable USB. Testing on a Galaxy S24 Ultra covered both Joy-Con 2 halves, system haptics and Bluetooth DualSense controls, touch gestures, motor and light status.

## Troubleshooting and privacy

- **Waveform moves but controls have no audible effect** — Check input history, DJ, key controls and effect level. On Windows, try Jam first and check System mix. ASIO, exclusive playback, hardware offload, disabled audio enhancements and incompatible devices may bypass effects. On Mac, check stereo output and recording access.
- **Buttons work but vibration is absent** — Check the master switch, intensity, battery and model. Look for competing controller software. Bluetooth pairing alone does not confirm writable vibration access.
- **Audio and privacy** — Captured audio stays in memory on the device. HaptiDeck does not store or upload it. System audio can include calls, notifications and games. Mixing affects those sounds too. Others may hear the controller speaker. Pause before calls. Optional Android playback capture creates no video stream.

## Building and testing

Run commands from the repository root. Build Mac in a separate working copy because the script overwrites the local application bundle.

| Target | Dependencies | Command |
| --- | --- | --- |
| Mac | Xcode command line tools, Homebrew Opus | `brew install opus` then `./build.sh test` |
| Windows portable | MSYS2 UCRT64, GCC, windres, CMake, Ninja, curl, tar, Python 3, Rust stable | `rustup target add x86_64-pc-windows-gnu` then `windows/build.sh` |
| Android | JDK 21, SDK 36, NDK 29.0.14206865, CMake 4.1.2 | `cd android && ./gradlew assembleDebug` |
| Shared panel | Chrome, Node.js, playwright-core | `npm install --prefix .build/parity playwright-core && NODE_PATH=.build/parity/node_modules node Tests/Panel.cjs` |
| Shared engine | C++17, zlib | `c++ -std=c++17 -O2 portable/check.cpp Sources/Engine.cpp -lz -o /tmp/ut-check && /tmp/ut-check` |

For the Windows offline package, use VS 2022 C++, Rust MSVC, Git, Python 3.12 x64 and pip. Run `windows/build-preview.ps1` to prepare dependencies and run offline tests. Extract [NSIS 3.11](https://sourceforge.net/projects/nsis/files/NSIS%203/3.11/) to `.build/tools/nsis-3.11` and save the [Microsoft WebView2 Evergreen x64 standalone installer](https://go.microsoft.com/fwlink/?linkid=2124701) as `.build/tools/WebView2Runtime.exe`. Run `windows/package.ps1`. Setup installs WebView2 only when missing.

Run `bash Tests/panel.sh` on a Mac desktop to exercise the panel with isolated preferences and simulated devices. Run `python3 Tests/version.py v0.13.0` to check version alignment. Compare the output of `Get-FileHash .\HaptiDeck-0.13.0.48-Windows-x64-Setup.exe` with SHA256SUMS.txt on the [release page](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.13.0).

[Research](docs/research.md) · [WaveBird license](WaveBird-LICENSE.txt) · [DualSense film](film/dualsense/SOURCES.md) · [Concept film](film/README.md) · [SDL](https://github.com/libsdl-org/SDL) · [Opus](https://opus-codec.org/)
