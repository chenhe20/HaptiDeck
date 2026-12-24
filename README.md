# HaptiDeck

简体中文 · [English](README.en.md)　|　[MIT 开源许可](LICENSE) · [第三方许可与署名](THIRD_PARTY.md)

让手柄跟着音乐震动。打开 DJ，用摇杆改变音高和音色，用肩键循环一小段节拍，或在 DualSense 触摸板上滑动搓碟。

项目灵感来自《GTA 6》的夜店和《喷射战士 2》的等待界面。

## 下载

| 平台 | 安装包 |
| --- | --- |
| Windows 10 / 11 · x64 | [下载 Windows 版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-0.13.0.48-Windows-x64-Setup.exe) |
| macOS 14.4 及以上 · Apple 芯片 | [下载 Mac 版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.12.0/HaptiDeck-0.12.0-macOS-arm64.zip) |
| Android 10 及以上 | [下载 Android 版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.12.0/HaptiDeck-0.12.0-Android-debug.apk) |

> [!IMPORTANT]
> **Windows 安装提示**
>
> 安装包和可选的系统混音组件均未签名。部分设备默认勾选「启用系统混音」。启用需要管理员权限，会备份并替换当前设备的音效，降低整台电脑的音频保护，卸载后也不会自动恢复保护设置。只想跟拍或混音本地歌曲，可以取消勾选。

## 开始使用

1. **连接手柄。** 在 HaptiDeck 里选择手柄型号，点「连接」，按图示完成配对。支持 DualSense、两代 Switch Pro 和 Joy-Con。
2. **播放音乐。** 开启总开关，按提示允许音频访问。照常打开播放器放歌，手柄就会跟着节拍震动。
3. **试试 DJ。** 打开 DJ，推左摇杆滑音，推右摇杆滤波，按肩键循环节拍。可用操作因手柄和播放模式而异。

## 基本按键

开启 DJ 后，试试按住 R1 或 R 循环一小段节拍，再上下推左摇杆改变音高。

| DualSense | Switch Pro / Joy-Con | 效果 |
| --- | --- | --- |
| 左摇杆 | 左摇杆 | 上下滑音，向左倒放，向右加速 |
| 右摇杆 | 右摇杆 | 上推削弱低音，下拉削弱高音，左右调节回声 |
| □ / × / ○ / △ | Y / B / A / X | 搓碟、下坠、回声、三连切片 |
| L1 / R1 | L / R | 循环最近半拍或四分之一拍 |
| L2 / R2 | ZL / ZR | 降调或升调 |
| 方向键 ↑ / → / ↓ / ← | 方向键 ↑ / → / ↓ / ← | 升八度、升五度、降八度、降四度 |
| 触摸板 | — | 滑动搓碟，按下刹车 |

## 怎样改变正在播放的音乐？

- **Mac**　点击菜单栏的双波形图标，允许系统音频录制。开启 DJ 后，HaptiDeck 在兼容的立体声设备上播放处理后的声音，原声不会重复播放。
- **Windows**　安装前接好耳机或音箱。开启「系统混音」后，HaptiDeck 直接处理当前设备的声音。首次更换设备时需确认启用。也可以直接打开 MP3、FLAC 或 WAV 文件混音。
- **Android**　选择「系统声音」跟着音乐震动。想体验 DJ，可以点「演奏节拍」或打开本地 WAV 文件。
