# HaptiDeck

[English](README.en.md) · [版本发布](https://github.com/chenhe20/HaptiDeck/releases/latest) · [MIT](LICENSE)

放首歌，左右握把跟着低音和鼓点震动。推摇杆变调，滑动触摸板搓碟，挥动 Joy-Con 敲鼓。

**下载**　[macOS](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-macOS.dmg) · [Windows](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-Windows-x64.exe) · [Android](https://github.com/chenhe20/HaptiDeck/releases/latest/download/HaptiDeck-Android.apk)

![点播放后握把跟着鼓点震动，滑动触摸板搓碟，翻转 Joy-Con 展开声场，按住 ZL 和 ZR 蓄力](docs/haptideck.webp)

点「连接」，选手柄，按图配对。首次连接时，DualSense 按住创建键和 PS 键，Switch 手柄长按 SYNC。双持 Joy-Con 时两只分别配对。

## 各平台实现原理

三端共用 C++ 音频引擎，根据低音强弱、鼓点起落和左右声道差异，分别控制两侧握把的震动。

| 平台 | 音频处理 |
| --- | --- |
| **macOS**<br>14.4+ · Apple 芯片 | 允许系统音频录制后，Core Audio Tap 读取默认立体声输出。开启 DJ 后只播放混音，通知和通话也会受影响。 |
| **Windows**<br>10/11 · x64 | WASAPI 回环读取系统声音，驱动手柄震动。完整混音可用本地 MP3、FLAC、WAV 或 [VST3 插件](windows/vst3/README.md)。 |
| **Android**<br>10+ · 64 位 | 读取播放器频谱跟拍，通过兼容的均衡器扫频、切分。本地 WAV 可直接混音。跨应用完整混音需 Android 13+ 主用户通过 [Shizuku](android/route/README.md) 授权音频路由。 |

## 手柄按键表

开启「DJ 互动」（Joy-Con 上为「DJ」）。以下操作适用于完整混音。波形上方会显示按键和效果。

| DualSense | Nintendo | 效果 |
| --- | --- | --- |
| 左摇杆 ↕ | 左摇杆 ↕ | 上推升调，下拉降调 |
| 左摇杆 ↔ | 左摇杆 ↔ | 左推减速至倒放，右推加速 |
| 右摇杆 ↕ | 右摇杆 ↕ | 上推削弱低音，下拉削弱高音 |
| 右摇杆 ↔ | 右摇杆 ↔ | 左推短回声，右推长回声 |
| □ / × / ○ / △ | Y / B / A / X | 搓碟、下坠、长回声、三连切片 |
| L1 / R1 | L / R | 按住循环半拍或四分之一拍 |
| L2 / R2 | ZL / ZR | 降调、升调 |
| ↑ / → / ↓ / ← | ↑ / → / ↓ / ← | 升八度、升五度、降八度、降四度 |
| 触摸板 | — | 滑动搓碟，按下刹车 |

- **DualSense**　开启「扳机乐器」可用 L2 / R2 变调。支持体感时，按住 L3 或 R3 左右倾斜，分别控制混响和回声。
- **Switch Pro / Switch 2 Pro / Joy-Con / Joy-Con 2**　在 macOS 和 Android 上同时按住 ZL 和 ZR 蓄力，松开时两侧握把回弹。
- **双 Joy-Con**　开启「体感」和「DJ」，双腕外翻展开声场。慢收留回声，快收落重拍。敲击可单独关闭。

## 第三方许可与署名

- **MIT**　WaveBird（Joshua Murphy）、windows-rs（Microsoft）、Shizuku API / Provider（RikkaW）、Steinberg VST 3 SDK。
- **其他组件**　Opus（BSD）、SDL 3（zlib）、dr_mp3 / dr_flac（MIT-0）、Gradle Wrapper（Apache 2.0）。WebView2 的许可和声明随 Windows 安装包提供。
- **手柄模型**　PS5 Controller 由 Taohid Animation 制作，SafaElmali 预处理，HaptiDeck 调整了模型、材质、灯光和动画（CC BY 4.0）。Nintendo 手柄由项目独立建模。
