# Android 音频与蓝牙

普通模式直接使用播放器开放的音效和频谱。部分播放器会限制采集或均衡器。想先试试整首歌变调和循环，可以在 HaptiDeck 里打开本地 WAV。

## 选配 Shizuku

Android 13 及以上的主用户可在设置里分别开启两项功能。两项默认关闭，支持情况取决于手机系统。

| 开关 | 什么时候用 |
| --- | --- |
| 完整混音 | 让手柄直接改变其他应用的媒体和游戏声音。选「全部应用」，允许本次系统声音访问，等面板显示「混音中」。 |
| 蓝牙增强 | 初代 Switch Pro 或 Joy-Con 只有按键、没有震动，或想用 DualSense 的灯条和扳机。先在系统蓝牙配对，再选对应手柄并允许「附近设备」。 |

[安装并启动 Shizuku](https://shizuku.rikka.app/zh-hans/guide/setup/)，回到 HaptiDeck，开启所需功能并确认授权。Shizuku 提供的系统权限超出音频和蓝牙范围，请只授权可信应用。手机重启后可能需要重新启动 Shizuku。

系统可能提示录制或共享屏幕。HaptiDeck 只在本机处理播放音频，采集过程中不保存声音或画面。关闭「完整混音」即可恢复普通播放。可在 Shizuku 的已授权应用中撤销权限。

## Android audio and Bluetooth

For full mixing without extra software, open a local WAV in HaptiDeck. Effects on other players depend on the audio access they provide.

On Android 13 or later, the primary user can [start Shizuku](https://shizuku.rikka.app/guide/setup/) and grant HaptiDeck access. This grants privileges beyond audio and Bluetooth. Enable only the features you need. Shizuku may need to be restarted after a reboot.

- **Full mix** processes media and game audio. Select all apps and allow system audio access for the session. Audio stays on the device.
- **Enhanced Bluetooth** adds vibration for original Switch Pro and Joy-Con controllers, plus lights and trigger effects for DualSense. Pair in Android settings first and allow Nearby devices.
