# HaptiDeck

简体中文 · [English](README.en.md)　|　[MIT 开源许可](LICENSE) · [第三方许可与署名](THIRD_PARTY.md)

让手柄跟着音乐震动。打开 DJ，用摇杆改变音高和音色，用肩键循环一小段节拍，或在 DualSense 触摸板上滑动搓碟。

项目灵感来自《GTA 6》的夜店和《喷射战士 2》的等待界面。

**20 秒演示**　[4K 横版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-Pulse-4K.mp4) · [竖屏版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-Pulse-9x16.mp4) · [制作记录](film/encore/README.md)

## 下载

| 平台 | 安装包 |
| --- | --- |
| Windows 10 / 11 · x64 | [Windows 0.13.0](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-0.13.0.48-Windows-x64-Setup.exe) |
| macOS 14.4 及以上 · Apple 芯片 | [Mac 0.12.0](https://github.com/chenhe20/HaptiDeck/releases/download/v0.12.0/HaptiDeck-0.12.0-macOS-arm64.zip) |
| Android 10 及以上 | [Android 0.12.0](https://github.com/chenhe20/HaptiDeck/releases/download/v0.12.0/HaptiDeck-0.12.0-Android-debug.apk) |

> [!IMPORTANT]
> **Windows 安装提示**
>
> 安装包和可选的系统混音组件均未签名。部分设备默认勾选「启用系统混音」。启用需要管理员权限，会备份并替换当前设备的音效，降低整台电脑的音频保护，卸载后也不会自动恢复保护设置。只想跟拍或混音本地歌曲，可以取消勾选。详见[安装与恢复](windows/pri/README.md)。

## 开始使用

1. 在面板底部选手柄，点「连接」按图配对。支持 DualSense、Switch Pro、Switch 2 Pro、Joy-Con 和 Joy-Con 2。
2. 打开右下角设置里的总开关，按提示允许音频访问。照常放歌，低音和鼓点会带动左右握把震动。
3. 打开「DJ 互动」。支持完整混音时，按住 R1 或 R 循环最近四分之一拍，上下推左摇杆改变音高，松手回到原曲。

## 三个平台怎么处理声音

三端共用 C++ 引擎，把鼓点、低音和左右声道差异转成两侧握把的震动。要让滑音、循环和搓碟作用于整首歌，还需要接管播放器的音频输出。

| 平台 | 实现方式 | 可以怎么玩 |
| --- | --- | --- |
| macOS | Core Audio Tap 读取默认输出。开启 DJ 后，兼容的立体声设备只播放混音。 | 授权系统音频录制后，可实时滑音、搓碟、加回声。同一输出上的通知和通话也会受影响。 |
| Windows | WASAPI 回环分析节拍。可选的 PRI System Rack 在共享模式的输出设备上加载 [HaptiDeck VST3](windows/vst3/README.md) 处理原声。 | 跟拍震动或打开 MP3、FLAC、WAV 混音。要改变播放器原声，安装前接好耳机或音箱，启用「系统混音」。新设备需单独确认。 |
| Android | 0.12.0 用 AudioPlaybackCapture 读取允许采集的声音。源码版还支持频谱分析、均衡器和可选的 Shizuku 路由。 | 「系统声音」跟拍，本地 WAV 可完整混音。源码版可对兼容播放器扫频和切分，开启「完整混音」后可整曲变调。 |

## 手柄玩法

- **DualSense**　灯条跟拍，L2 随低音加重，R2 随鼓点弹动。灯光和自适应扳机取决于连接方式。
- **双 Joy-Con**　手腕下挥击鼓。按键朝上，双腕外翻展开声场，慢收留回声，快收落重拍。需要体感数据和对应的混音功能。
- **两代 Pro 和 Joy-Con**　Mac 和 Android 源码版开启「DJ 互动」后，轻按 ZL / ZR 触发同侧短震，按住跟拍，同时按住两键约 0.72 秒蓄满，松开回弹。触感来自握把马达。

<details>
<summary>完整混音按键表</summary>

| DualSense | Switch Pro / Joy-Con | 效果 |
| --- | --- | --- |
| 左摇杆 | 左摇杆 | 上下滑音，向左倒放，向右加速 |
| 右摇杆 | 右摇杆 | 上推削弱低音，下拉削弱高音，左右调节回声 |
| □ / × / ○ / △ | Y / B / A / X | 搓碟、下坠、回声、三连切片 |
| L1 / R1 | L / R | 循环最近半拍或四分之一拍 |
| L2 / R2 | ZL / ZR | 降调或升调 |
| 方向键 ↑ / → / ↓ / ← | 方向键 ↑ / → / ↓ / ← | 升八度、升五度、降八度、降四度 |
| 触摸板 | — | 滑动搓碟，按下刹车 |

实际可用按键取决于设备和系统驱动。详见 [Mac 手册](RUN.md) 和 [Nintendo 配对与体感](docs/nintendo.md)。

</details>

## Android 源码版

以下功能尚未包含在上方的 0.12.0 APK 中。普通模式无需 Shizuku。HaptiDeck 通过 Visualizer 读取频谱，在播放器或系统开放均衡器时，可用摇杆扫频、肩键切分。无法修改原曲时，按键可演奏鼓组。可在「设置 → 音频范围」选择播放器。

以下两个开关默认关闭，需在 Android 13 及以上系统的主用户账号下使用。按应用提示[启动 Shizuku 并授权](android/route/README.md)。调试权限超出音频和蓝牙范围，请只授权可信应用。

| 设置 | 用途 |
| --- | --- |
| 完整混音 | 选择「全部应用」并允许本次系统声音访问。兼容设备将媒体和游戏声音送入 HaptiDeck，整首歌可变调、循环和搓碟。 |
| 蓝牙增强 | 在系统蓝牙配对后选择对应手柄，允许「附近设备」。支持初代 Pro 和 Joy-Con 的 HD 震动，以及 DualSense 的扳机、灯条和震动。可独立于完整混音使用。 |

系统可能显示麦克风或共享屏幕授权。HaptiDeck 仅在本机分析播放音频，不录麦克风或屏幕画面，不保存或上传采集的声音。

<details>
<summary>源码构建与验证范围</summary>

在仓库根目录运行。

| 平台 | 构建 |
| --- | --- |
| Mac | 安装 Xcode 命令行工具和 Homebrew 的 `opus`，运行 `./build.sh test`。构建会替换仓库内的同名应用。 |
| Windows | 参照 [Windows 构建流程](.github/workflows/windows.yml)，在 MSYS2 UCRT64 中运行 `windows/build.sh`。 |
| Android | JDK 21、SDK 36、NDK 29.0.14206865、CMake 4.1.2。运行 `cd android && ./gradlew assembleDebug`，APK 位于 `android/build/outputs/apk/debug/`。 |

Mac 通过 411 项离线检查。Android 模拟器通过五款手柄共 10,245 帧的[输入回放测试](android/src/androidTest/java/studio/undertone/DeckReplay.java)。Galaxy S24 Ultra 已验证双 Joy-Con 2 跟拍震动。蓝牙增强仅确认匹配初代 Pro 和左 Joy-Con，实体马达响应及 DualSense 蓝牙扳机阻力待验证。

</details>

[更新记录](CHANGELOG.md)
