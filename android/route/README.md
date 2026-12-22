# LiveMix · Android 调试助手

在三星 Galaxy S24 Ultra、Android 17 主用户上验证。配套 APK 仍显示 0.12.0 Build 25，与 GitHub v0.12.0 发布包不同。其他系统版本、厂商和输出设备待测。

安装配套的 HaptiDeck.apk。Mac 通过 Android SDK 的 adb 连接已授权的手机，双击同目录的 LiveMix.command。保持终端开启，在两分钟内打开 HaptiDeck，连接手柄，允许系统声音。已经授过权且服务仍在运行时，可直接启动助手。

- 面板显示「混音」且终端出现 `audio pipe active` 后，左杆下推会整体降调，松开回原曲。若一侧显示「长按 SYNC」，请继续长按该侧 SYNC 进入配对。
- 在手机 HaptiDeck 设置中关闭总开关，或从通知停止服务。助手只服务一次，下次完整混音需重新运行。调试完成后可关闭手机无线调试。
- 只装 APK 时使用标准播放采集，外部播放器继续播放原声。设置中的内置节拍和 WAV 始终支持完整混音。

## 权限与边界

仅在自己的开发设备使用。脚本确认配套 APK 后，以已有的 ADB shell 调试权限临时注册音频路由。它会影响整台手机的媒体与游戏声音，可能短暂打断播放或增加延迟。使用期间请避开敏感音频。常规应用没有这项路由权限。助手依赖系统接口，系统升级可能导致失效。

APK 在用户批准的系统音频会话中才接受管道。助手重定向媒体和游戏，排除 HaptiDeck 自身。音频在手机上经只写管道进入混音引擎，未保存音频或传给电脑。没有视频流。进程结束时系统释放动态路由。音频长时间停滞时助手退出。若意外断线，请关闭总开关后重新启动助手。

## 从源码构建

先在 android 目录运行 `./gradlew assembleDebug`，回仓库根目录运行 `bash android/route/build.sh`。生成的 .build/LiveMix 包含 APK、助手和启动脚本。使用 JDK 21、Android SDK 36 和 Build Tools 36.0.0。运行 `LiveMix.command --check` 仅检查已安装的 APK 和服务状态。
