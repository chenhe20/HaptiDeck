# HaptiDeck

[简体中文](README.md) · English　|　[MIT license](LICENSE) · [Third-party licenses and credits](THIRD_PARTY.md)

Feel the beat through your controller. Turn on DJ to bend pitch and filter the music with the sticks, loop a beat with the shoulder buttons or scratch on the DualSense touchpad.

HaptiDeck was inspired by the nightclub in *GTA 6* and the waiting screen in *Splatoon 2*.

**20-second demo**　[4K landscape](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-Pulse-4K.mp4) · [Vertical](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-Pulse-9x16.mp4) · [Production notes](film/encore/README.md)

## Download

| Platform | Download |
| --- | --- |
| Windows 10 / 11 · x64 | [Windows 0.13.0](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-0.13.0.48-Windows-x64-Setup.exe) |
| macOS 14.4 or later · Apple silicon | [Mac 0.12.0](https://github.com/chenhe20/HaptiDeck/releases/download/v0.12.0/HaptiDeck-0.12.0-macOS-arm64.zip) |
| Android 10 or later | [Android 0.12.0](https://github.com/chenhe20/HaptiDeck/releases/download/v0.12.0/HaptiDeck-0.12.0-Android-debug.apk) |

> [!IMPORTANT]
> **Before installing on Windows**
>
> The installer and optional system mix components are unsigned. “Enable system mix” is preselected on some devices. It requires administrator approval, backs up and replaces the current device’s effects, and reduces audio protection across the PC. Uninstalling does not automatically restore that protection. You can uncheck it for beat-synced vibration and local mixing. See [setup and recovery](windows/pri/README.md).

## Get started

1. Choose your controller at the bottom of the panel, select Connect and follow the pairing guide. HaptiDeck supports DualSense, Switch Pro, Switch 2 Pro, Joy-Con and Joy-Con 2.
2. Open Settings in the lower right, turn on the master switch and allow audio access when prompted. Play a song in your usual player to feel bass and drum hits across both grips.
3. Enable DJ Mix on a supported audio source. Hold R1 or R to loop the last quarter beat, move the left stick up or down to bend its pitch, then release to return to the song.

## How each platform handles audio

All three platforms use the same C++ engine to turn drum hits, bass movement and stereo balance into vibration across the grips. Each platform offers a different way to process audio from other apps.

| Platform | Audio path | What you can do |
| --- | --- | --- |
| macOS | A Core Audio Tap reads the default output. With DJ enabled on a compatible stereo device, HaptiDeck mutes the original and plays the mix. | Click the double waveform in the menu bar and allow system audio recording to bend pitch, scratch and add echo. Calls and notifications on the same output are affected too. |
| Windows | WASAPI loopback tracks the beat. The optional PRI System Rack loads [HaptiDeck VST3](windows/vst3/README.md) on a shared-mode output to process the audio. | Feel the beat or mix an MP3, FLAC or WAV file. To remix another app’s audio, connect your headphones or speakers before installation and enable System Mix. Confirm each new output once. |
| Android | Version 0.12.0 uses AudioPlaybackCapture for media and games that allow capture. The source build adds spectrum analysis, EQ and optional routing through Shizuku. | Choose system audio for haptics. Try full mixing with the built-in beat or a local WAV file. The source build adds filter sweeps and rhythmic cuts on supported players, plus pitch bends in Full Mix. |

## Play with your controller

- **DualSense** — The light bar pulses to the beat. L2 stiffens with the bass and R2 kicks on drum hits. Lights and adaptive triggers depend on the connection.
- **Two Joy-Con controllers** — Flick each wrist down to play drums. With the buttons facing up, roll both wrists outward to widen the mix. Return slowly for an echo or quickly for a bass hit. These gestures require motion data and a compatible mixing mode.
- **Both generations of Switch Pro and Joy-Con** — In the Mac and Android source builds, enable DJ Mix. Tap ZL or ZR for a pulse on the same side. Hold to follow the beat, or hold both for about 0.72 seconds and release for a stronger rebound. The motors in the grips provide the feedback.

<details>
<summary>Full mix controls</summary>

| DualSense | Switch Pro / Joy-Con | Effect |
| --- | --- | --- |
| Left stick | Left stick | Move up or down to bend pitch, left to reverse or right to speed up |
| Right stick | Right stick | Push up to cut bass, down to cut treble or sideways to adjust echo |
| □ / × / ○ / △ | Y / B / A / X | Scratch, drop, echo, triplet slice |
| L1 / R1 | L / R | Loop the last half beat or quarter beat |
| L2 / R2 | ZL / ZR | Pitch down or up |
| D-pad ↑ / → / ↓ / ← | D-pad ↑ / → / ↓ / ← | Up an octave, up a fifth, down an octave, down a fourth |
| Touchpad | — | Swipe to scratch, press to brake |

Available controls depend on your hardware and drivers. See the [Mac guide](RUN.md) and [Nintendo pairing and motion guide](docs/nintendo.md).

</details>

## Android source build

The features below are not included in the 0.12.0 APK above. Standard mode works without Shizuku. HaptiDeck reads the spectrum through Visualizer. When the player or system exposes an equalizer, use the sticks for filter sweeps and the shoulder buttons for rhythmic cuts. Otherwise, play drums over the track. Choose players in Settings → Audio from.

Both optional switches are off by default and require the primary user on Android 13 or later. Follow the prompts to [start Shizuku and authorize HaptiDeck](android/route/README.md). Shizuku grants debugging privileges beyond audio and Bluetooth. Only authorize apps you trust.

| Setting | What it does |
| --- | --- |
| Full mix | Select All apps and allow system audio for this session. Compatible devices route media and game audio through HaptiDeck so you can change the pitch, loop a beat and scratch across the track. |
| Enhanced Bluetooth | Pair in system settings, select your controller in HaptiDeck and allow Nearby devices. This adds HD rumble for the original Switch Pro and Joy-Con, plus trigger, light bar and rumble output for DualSense. It works independently of Full mix. |

Android may display a microphone or screen-sharing prompt. HaptiDeck processes playback audio locally. It does not record the microphone or screen, save captured audio or upload it.

<details>
<summary>Build instructions and test coverage</summary>

Run these commands from the repository root.

| Platform | Build |
| --- | --- |
| Mac | Install Xcode Command Line Tools and Homebrew’s `opus`, then run `./build.sh test`. The build replaces the app bundle in the repository. |
| Windows | Follow the [Windows build workflow](.github/workflows/windows.yml) and run `windows/build.sh` in MSYS2 UCRT64. |
| Android | Use JDK 21, SDK 36, NDK 29.0.14206865 and CMake 4.1.2. Run `cd android && ./gradlew assembleDebug`. The APK is in `android/build/outputs/apk/debug/`. |

Mac passed 411 offline checks. The Android emulator replayed 10,245 [input frames](android/src/androidTest/java/studio/undertone/DeckReplay.java) across five controller models. Both Joy-Con 2 controllers vibrated to the beat on a Galaxy S24 Ultra. Enhanced Bluetooth device matching was verified for the original Switch Pro and left Joy-Con. Motor response and DualSense Bluetooth trigger resistance still need hands-on testing.

</details>

[Changelog](CHANGELOG.md)
