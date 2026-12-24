# HaptiDeck

[简体中文](README.md) · [Releases](https://github.com/chenhe20/HaptiDeck/releases/latest) · [MIT](LICENSE)

Feel the bass and drums in both grips. Bend pitch with a stick, scratch on the touchpad or drum with a pair of Joy-Con controllers.

**Download**　[macOS](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-macOS.dmg) · [Windows](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-Windows-x64.exe) · [Android](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-Android.apk)

![The grips pulse to the beat, the touchpad scratches the track, and two Joy-Con controllers spread the sound apart](docs/haptideck.webp)

Select **Connect**, choose your controller and follow the pairing guide. For first-time pairing, hold Create and PS on DualSense or hold SYNC on a Switch controller. Pair each Joy-Con separately.

## How it works

All three platforms share a C++ audio engine. Bass levels, drum hits and stereo differences drive the two grips independently.

| Platform | Audio processing |
| --- | --- |
| **macOS**<br>14.4+ · Apple silicon | With system audio recording permission, a Core Audio tap reads the default stereo output. DJ mode plays only the processed signal, including calls and notifications. |
| **Windows**<br>10/11 · x64 | WASAPI loopback drives haptics from system audio. For full mixing, open an MP3, FLAC or WAV file or use the [VST3 plug-in](windows/vst3/README.md). |
| **Android**<br>10+ · 64-bit | The player’s spectrum drives haptics. Compatible equalizers enable filter sweeps and beat cuts. Mix local WAV files directly. Mixing across apps requires [Shizuku](android/route/README.md) routing permission on the primary account of an Android 13+ device. |

## Controls

Enable **DJ Mix** (**DJ** on Joy-Con) with a source that supports full mixing. Inputs and effects appear above the waveform.

| DualSense | Nintendo | Effect |
| --- | --- | --- |
| Left stick ↕ | Left stick ↕ | Pitch up or down |
| Left stick ↔ | Left stick ↔ | Push left to slow down into reverse, right to speed up |
| Right stick ↕ | Right stick ↕ | Push up to cut bass, down to cut treble |
| Right stick ↔ | Right stick ↔ | Short echo on the left, long echo on the right |
| □ / × / ○ / △ | Y / B / A / X | Scratch, drop, long echo, triplet |
| L1 / R1 | L / R | Hold to loop half a beat or a quarter beat |
| L2 / R2 | ZL / ZR | Pitch down or up |
| ↑ / → / ↓ / ← | ↑ / → / ↓ / ← | Shift by +12, +7, −12 or −5 semitones |
| Touchpad | — | Swipe to scratch, press to brake |

- **DualSense** — Enable **Trigger Instruments** to bend pitch with L2 and R2. With motion support, hold L3 and tilt for reverb or R3 for echo.
- **Switch Pro / Switch 2 Pro / Joy-Con / Joy-Con 2** — On macOS and Android, hold ZL and ZR together to build vibration in both grips. Release for a kick.
- **Paired Joy-Con** — Enable Motion and DJ, then roll both wrists outward to widen the sound. Return slowly for an echo or snap back for a hit. Drumming has a separate switch.

## Third-party licenses and credits

- **MIT** — WaveBird (Joshua Murphy), windows-rs (Microsoft), Shizuku API / Provider (RikkaW) and Steinberg VST 3 SDK.
- **Other components** — Opus (BSD), SDL 3 (zlib), dr_mp3 / dr_flac (MIT-0) and Gradle Wrapper (Apache 2.0). The Windows installer includes the WebView2 license and notices.
- **Models** — PS5 Controller by Taohid Animation, prepared by SafaElmali and adapted by HaptiDeck for geometry, materials, lighting and animation (CC BY 4.0). HaptiDeck created the Nintendo controller models.
