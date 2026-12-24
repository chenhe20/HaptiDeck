# HaptiDeck

[English](README.en.md) · [版本发布](https://github.com/chenhe20/HaptiDeck/releases/latest) · [MIT](LICENSE)

放首歌，左右握把跟着低音和鼓点震动。推摇杆变调，滑动触摸板搓碟，挥动 Joy-Con 敲鼓。

[macOS DMG](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-macOS.dmg)　·　[Windows EXE](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-Windows-x64.exe)　·　[Android APK](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-Android.apk)

![点播放后握把跟着鼓点震动，滑动触摸板搓碟，翻转 Joy-Con 展开声场，按住 ZL 和 ZR 蓄力](docs/haptideck.webp)

| 平台 | 播放与混音 |
| --- | --- |
| **macOS**<br>14.4+ · Apple 芯片 | 允许系统音频录制后，照常放歌。DJ 效果会作用于默认立体声输出，包括通知和通话。 |
| **Windows**<br>10 / 11 · x64 | 手柄跟随系统声音震动。要混音，打开 MP3、FLAC 或 WAV，或使用 [VST3 插件](windows/vst3/README.md)。 |
| **Android**<br>10+ · 64 位 | 兼容的播放器支持跟拍、扫频和切分。打开本地 WAV 可完整混音。其他应用的完整混音需 [Shizuku](android/route/README.md)。 |

## 接上手柄

点「连接」，选型号，按图配对。放歌后，波形上方会显示刚按的键和对应效果。

- **DualSense**　左右滑动触摸板搓碟，按下刹车。灯条和扳机反馈取决于连接方式。
- **Switch Pro / Switch 2 Pro**　混音时按住 R 循环四分之一拍，推左摇杆变调，松手回到原曲。
- **Joy-Con / Joy-Con 2**　双腕向外翻，声场拉开。慢慢收回留一段回声，快速收回落一个重拍。

[Mac 使用说明](RUN.md) · [手柄按键表](docs/controls.md) · [Nintendo 配对](docs/nintendo.md) · [第三方许可与署名](THIRD_PARTY.md)
