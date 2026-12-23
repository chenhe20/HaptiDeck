# HaptiDeck

[github.com/chenhe20/HaptiDeck](https://github.com/chenhe20/HaptiDeck)

[MIT 开源](LICENSE) · [第三方许可与模型署名](THIRD_PARTY.md)

**让手柄跟着音乐震动。** 底鼓产生短促冲击，808 滑音改变左右握把的重心。连接手柄后照常放歌，也可以用摇杆滑音、肩键切片、触摸板搓碟。

[下载 v0.12.0 测试版](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.12.0)　·　[旧版宣传片 · 20 秒 · 4K 60 fps](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K.mp4)　·　[无声版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K-Silent.mp4)　·　[更新记录](CHANGELOG.md)

[![HaptiDeck · 音乐触感演示](docs/motion.jpg)](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K.mp4)

[Switch Pro 与 Joy-Con 配对和按键](docs/nintendo.md)　·　[Blender 模型与实拍参照](film/show/README.md)

## 选择平台

0.12.0 · Build 25。三端均在底部选择手柄，点「连接」查看配对图。右下角齿轮打开设置，第一行是总开关。Windows 和 Android 共用内置离线面板，Android 为触屏加大了点击区域。

| 平台 | 系统播放时 | 手柄交互 | 安装 |
| --- | --- | --- | --- |
| macOS 14.4+ · Apple Silicon | 默认输出分析，支持立体声实时混音 | DualSense 蓝牙波形与普通震动、灯光、扳机、触摸板、体感和扬声器。两代 Switch Pro 与 Joy-Con 支持震动和 DJ，Joy-Con 支持体感鼓和开合声场 | 解压后打开 HaptiDeck.app，点击菜单栏的双波形图标，允许系统音频录制。仅本地签名，未公证 |
| Windows 10/11 · x64 | WASAPI 回环，跟随默认输出，读取前两声道 | SDL3 手柄震动，初代 Switch Pro / Joy-Con 尝试 HD 震动，二代通过 WinRT 蓝牙直连，DualSense 尝试 RGB 和扳机。打开本地 WAV 后可混音、搓碟 | 完整解压，保留两个 DLL，需要 [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/)。运行 HaptiDeck.exe。关窗后在托盘右键暂停或退出。未签名 |
| Android 10+ · arm64 / x86_64 | 用户授权后分析允许采集的媒体和游戏声音 | 系统手柄震动、二代 Nintendo 蓝牙直连、实验性 DualSense / Switch Pro USB 输出。可单独启用手机震动。应用内节拍与 WAV 支持前台演奏 | 安装 debug APK。点设置中的「系统声音」并授权。通知栏可停止。点「演奏节拍」无需录音权限 |

**Android 源码测试版**默认使用播放器公开的音乐会话。系统会把 RECORD_AUDIO 显示为麦克风权限，应用用它读取 [Visualizer](https://developer.android.com/reference/android/media/audiofx/Visualizer) 的波形和频谱，不打开麦克风。连接 Joy-Con 2 或 Switch 2 Pro 需要附近设备权限。切换手柄保留音频会话。

在「设置 → 音频范围」中可多选应用。默认模式按播放器发出的音乐会话通知过滤，选定应用后关闭全局频谱回退。如果音乐已在播放，暂停再播放可让支持的播放器重新发送通知。

| 可用能力 | HaptiDeck 的响应 |
| --- | --- |
| 音乐会话开放且系统均衡器可用 | 左摇杆扫频，右摇杆高通或低通，L2 / R2 突出低频或高频。L1 / R1 半拍或四分之一拍切分，△ 三连切分。短按播放一次，长按持续，结束后恢复。已启用的均衡器不接管 |
| 系统开放频谱 | 响度与低频占比驱动波形和节拍震动。通话期间只使用播放器单独开放的音乐会话 |
| 播放器未开放音效会话 | 可以在设置里开启「系统采集」，系统会弹出共享提示。允许采集的媒体支持波形、触感和并行音效，播放器保留原声 |
| 播放器与设备均未提供信号 | 保留手柄输入。可用内置节拍测试 |

默认播放器模式下，方向键可独立演奏。↓ 为 808 底鼓，→ 为军鼓，↑ 为闭镲（按住连奏），← 为边击。R3 短按金属铃，Create 触发倒带音，Options 触发上升音。音乐会话下，□ 切换为电话音色，× 下坠，○ 触发立体声回声鼓。左摇杆上下扫频，左推扫动凹口滤波，右推节奏抽吸。触摸板横滑搓碟，按下刹车。Joy-Con 双腕外翻削减低频，支持虚拟环绕的输出同时展开声场，慢收带回声，快收恢复低频。切分、回声鼓和本地循环使用 Mac 的节拍估计规则，未锁定节拍时使用 140 BPM。外部音乐的切分通过改变增益实现，逐帧倒放、移调和循环需使用应用内播放或独占混音。

「系统采集」按 Android 用户 ID（UID）筛选，共享 UID 的应用视为同一来源。选择应用不会改变播放器的采集策略。普通系统授权下无法独占外部播放器的原声。开发用的 [LiveMix 调试助手](android/route/README.md) 只在开启系统采集且选择全部应用的调试流程中可用。GitHub 的 Android v0.12.0 发布包仅支持基础系统采集。

没有调试助手时，应用内播放支持完整混音。Windows 可直接打开包内的 Beat.wav，支持 96 MB 以内 WAV。Android 选择 32 MB 以内的双声道 PCM16 WAV，采样率 16–96 kHz。播放会循环，点设置里的「系统声音」切回。手柄外放仅在 Mac 提供。

## 手柄

| 型号 | macOS | Windows | Android |
| --- | --- | --- | --- |
| DualSense | 关机后按住 Create + PS，快闪后在蓝牙设置配对。已有人手确认无线短脉冲和系统混音 | 先在系统蓝牙里配对或接 USB。SDL3 增强报告和兼容震动路径待实机验证 | 蓝牙取决于系统是否开放手柄振动器和 [RGB 灯条](https://developer.android.com/reference/android/view/InputDevice#getLightsManager())。USB OTG 接入后在开启前授权。HID 接口被占用时回退到系统振动器 |
| Switch Pro | 蓝牙 HID、独立左右 HD 震动、系统混音 | SDL3 HIDAPI、兼容震动、本地混音 | 蓝牙系统振动器，实验性 USB OTG |
| Joy-Con L / R | 单只或双只，蓝牙自动分左右、断开后合并 | 单只或双只，独立输出和按键合并 | 各自的系统振动器，单只折叠或双只分声道 |
| Joy-Con 2 L / R | 源码版「连接」→「Joy-Con 2」，长按内侧 SYNC 后点「一键连接」。临时 BLE 会话，已实测双侧输入、体感鼓触发和系统混音 | 选择 Joy-Con 2，支持单只和双只、甩腕、摇杆及按键 | 源码测试版选 Joy-Con 2，点「开始连接」，分别长按两侧 SYNC，允许系统声音 |
| Switch 2 Pro | 源码版「连接」→「Switch 2 Pro」，长按顶部 SYNC 后点「一键连接」。临时 BLE 会话，未实测 | 选择 Switch 2 Pro，支持双握把和按键、摇杆 | 选择 Switch 2 Pro，启动后长按顶部 SYNC |

**实测范围**　Mac 已收到 Joy-Con 2 双侧输入和击打事件。Windows 通过 GitHub Actions 上的 WebView2 启动、五款手柄设置切换、虚拟手柄和音频测试。Android 通过 API 35 模拟器界面及本地节拍测试。三星 Galaxy S24 Ultra 已验证 Joy-Con 2 双侧蓝牙输入和系统音乐跟拍震动。源码测试版另已在 S24 Ultra 上读取 DualSense 蓝牙按键、摇杆、触摸板滑动、马达与 RGB 灯条状态。其他 Android 手柄及 Windows 真机蓝牙待测。

Windows 按底部所选型号匹配 SDL 手柄。选择初代 Joy-Con 时会查找另一侧。Android 优先已授权且可写的 USB 手柄，再找系统可震动的手柄。手机回退默认关闭，界面显示实际选择的输出。三端未做同一硬件上的延迟对比。

## Mac 菜单栏

主分支新增 [Joy-Con 和 Joy-Con 2 体感鼓](docs/nintendo.md)。Mac 可为左右手独立选择九种音色，双手合击加重音。开启 DJ 后快速交替三次即可切片。

连接手柄后，波形上方保留最近六次操作，包括按键、推杆方向、触摸板滑动、倾斜和体感鼓，右侧短暂显示对应效果。图标对应实体键形，最新输入高亮。下沿显示左右震动或滤波范围，右侧短条显示立体声相位。

**DualSense · Switch Pro · Joy-Con**

<img src="docs/key-icons.png" width="292" alt="三种手柄的输入序列与混音反馈，从上到下依次为 DualSense、Switch Pro、Joy-Con">

<p><img src="docs/sequence.png" width="300" alt="六次按键和 R1 循环提示">　<img src="docs/waiting.png" width="300" alt="等待连接"></p>

左键打开面板。右键或按住 Control 点按，可开关触感、连接手柄、进入设置、切换语言或退出。语言支持简体中文、English 和跟随系统。

点击面板右下角齿轮，第一行是总开关。暂停时仍可调整各项效果，冰蓝色为已选，灰色为关闭。问号悬停显示、点击固定，再点收起。菜单栏图标被挤出时，重新打开 HaptiDeck.app 可唤出面板。

<p><img src="docs/mac.png" width="300" alt="总开关暂停，三项演奏已选">　<img src="docs/dj-off.png" width="300" alt="DJ 互动关闭，扳机和体感乐器已选"></p>

## 演奏

| 操作 | 听感 |
| --- | --- |
| 左杆上下、左右 | 滑音、倒放或加速 |
| 右杆上下、左右 | 削低频或高频、短回声或长回声 |
| 左、下、右、上四颗面键 | 搓碟、下坠、回声、三连切片 |
| L1 / R1 · L2 / R2 | 半拍或四分之一拍循环、连续降调或升调 |
| 方向键 ↑ → ↓ ← | +12、+7、−12、−5 个半音 |

Android 的系统手柄按键仅在应用前台接收，二代蓝牙直连由播放服务接收。Windows 的循环以 144 BPM 为基准。Android 12 及以上可使用驱动开放的 DualSense RGB 灯条和体感传感器。短按 L3、R3 松手触发，按住 180 毫秒后倾斜控制混响与回声。播放器会话下对应空间滤波与回声鼓。自适应扳机需可写的 USB 连接。Mac 的倾斜空间效果、体感乐器、控制器外放和详细映射见 [Mac 手册](RUN.md)。


## 声音与隐私

- 音频在本机内存分析，应用不保存或上传采集的音频。Android 源码测试版默认通过播放器音效会话和系统频谱工作。可选的系统采集使用 [AudioPlaybackCapture](https://developer.android.com/media/platform/av-capture)，不创建屏幕视频流，不采集麦克风。播放方可拒绝采集。
- [Windows 回环](https://learn.microsoft.com/en-us/windows/win32/coreaudio/loopback-recording)和 Mac 系统混音可能包含通知。Mac 开启 DJ 后，当前输出上的通话也会被处理，手柄外放可能让旁人听到声音。通话前可暂停。
- 有波形但无震动时，先检查设备状态和强度，再用内置节拍或 Beat.wav 排除播放器限制。Windows 请关闭同时占用控制器的映射软件后重试。Android 没有系统振动器时，蓝牙连接成功也可能只能接收按键。

## 构建和验证

在仓库根目录运行。Mac 构建会覆盖仓库内同名应用，请从独立工作副本构建。

| 目标 | 依赖 | 命令 |
| --- | --- | --- |
| Mac | Xcode 命令行工具、Homebrew opus | `brew install opus` 后运行 `./build.sh test` |
| Windows | MSYS2 UCRT64、GCC、windres、curl、tar、Python 3、Rust stable | `rustup target add x86_64-pc-windows-gnu` 后执行 `windows/build.sh`，生成 .build/windows，脚本校验 SDL 3.4.22 与 WebView2 SDK 下载摘要 |
| Android | JDK 21、SDK 36、NDK 29.0.14206865、CMake 4.1.2 | `cd android && ./gradlew assembleDebug`，输出 build/outputs/apk/debug |
| 跨端面板 | Chrome、Node.js、playwright-core | `npm install --prefix .build/parity playwright-core && NODE_PATH=.build/parity/node_modules node Tests/Panel.cjs`，检查中英文、五款手柄和四种屏宽 |
| 共享引擎 | C++17、zlib | `c++ -std=c++17 -O2 portable/check.cpp Sources/Engine.cpp -lz -o /tmp/ut-check && /tmp/ut-check` |

运行 `bash Tests/panel.sh` 可在 Mac 桌面点按应用控件，截图输出至 .build/panel。测试模拟设备和音频状态，隔离用户偏好。

版本号由 VERSION、Info.plist、Windows 资源和 Android 构建号共同校验。发布前执行 `python3 Tests/version.py v0.12.0`，递增构建号，更新 CHANGELOG，使用带注释的 vX.Y.Z 标签。预览包放在 GitHub Releases，附 SHA-256。源码仓库不包含签名密钥和个人设备日志。

[技术调研](docs/research.md) · [WaveBird 许可](WaveBird-LICENSE.txt) · [DualSense 宣传片](film/dualsense/SOURCES.md) · [初版概念片](film/README.md) · [SDL](https://github.com/libsdl-org/SDL) 和 [Opus](https://opus-codec.org/) 许可随各自安装包分发。
