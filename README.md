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
| Windows 10/11 · x64 | 优先使用 WASAPI 进程回环，排除本应用。旧系统回退到默认输出 | SDL3 手柄震动，初代 Switch Pro / Joy-Con 尝试 HD 震动，二代通过 WinRT 蓝牙直连，DualSense 支持分段灯效、扳机、搓碟和倾斜控制。蓝牙双声道波形与外放为实验功能 | 完整解压，保留两个 DLL，需要 [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/)。运行 HaptiDeck.exe。关窗后在托盘右键暂停或退出。未签名 |
| Android 10+ · arm64 / x86_64 | 用户授权后分析允许采集的媒体和游戏声音 | 系统手柄震动、二代 Nintendo 蓝牙直连、实验性 DualSense / Switch Pro USB 输出。可单独启用手机震动。应用内节拍与 WAV 支持前台演奏 | 安装 debug APK。点设置中的「系统声音」并授权。通知栏可停止。点「演奏节拍」无需录音权限 |

**Android 源码测试版**连接 Joy-Con 2 或 Switch 2 Pro 后直接申请系统声音授权。普通模式叠加音效，使用 [LiveMix 调试助手](android/route/README.md) 可在三星测试机上将媒体和游戏音频改送混音引擎，独立播放处理后的声音。Windows 和 GitHub 的 Android v0.12.0 安装包在系统采集时只驱动触感。

**Windows 本地预览版** 安装 Windows x64 离线包后，按 PS 键连接手柄，在设置里点击「按键试音」进入乐器独奏，× 是底鼓，○ 是拍手，△ 是三连镲，□ 是打碟。点「试奏」使用内置节拍，或点「打开音乐」实时处理自己的音乐。直接打开 MP3、FLAC、WAV 时，只有混音后的声音送往默认输出。系统触感模式只分析外部播放，不把回环音频或差值信号再次送往扬声器，也不更改系统音频路由。独立音源仅用于已有的静音总线，避免选择正在外放的设备。设置中的「灯条」可测试红绿蓝，蓝牙手柄外放默认关闭。

Switch 2 Pro 可在设置里的「连接诊断」查看电池电压、震动写入和重试次数。电压过低时，即使蓝牙写入成功，手柄也可能没有震感。低电量提示仅作提醒，不会禁止震动。

Windows 47 的初代 Switch Pro 和 Joy-Con 支持在应用内[一键连接](docs/nintendo.md)。双持时一次搜索左右两只，已有一只在用时仅搜索另一只。

Windows 47 的 Joy-Con 2 模式支持单只或双只。连接时自动向 Windows 请求高吞吐蓝牙参数。若蓝牙适配器不支持，则继续使用原有连接。连接页分开显示左右手柄状态。可在暂停触感时单独搜索和连接手柄。震动写入失败时仅对故障侧减速重试，只要输入持续到达就保留连接。长按手柄内侧 SYNC，等面板显示 L 或 R 后，开启 DJ，在设置里点「按键试音」即可听到各键的独立音色。SL、SR 分别对应 L、R 的动作，按键记录会标出所在手柄。双只连接时按键在对应一侧震动，单只连接时合并左右声道。用「敲击灵敏度」调节轻挥触发门槛。点「返回系统」结束试音。

Windows 47 使用 0.12.0.45 版混音插件。按键记录会用深色文字标出当前高亮的按键。连续按键、甩腕动作按顺序传递，队列可容纳 64 组事件。插件在超过 160 毫秒未收到控制数据时恢复直通，过期动作不会补播。

Windows 47 版附带 [HaptiDeck VST3](windows/vst3/README.md)，安装在应用的 VST3 子目录中。加载插件后手柄只控制宿主交给插件的音频。构建还需 Git 和 Python 3.12 x64，测试宿主仅供开发使用。

Windows 47 离线安装时，支持的默认播放设备会预选 [PRI 系统混音](windows/pri/README.md)。批准管理员操作后自动绑定设备、加载插件并静音自检。切换默认播放设备时，HaptiDeck 会自动跟随已授权的输出。首次换到另一台设备时，在面板点「启用混音」并核对设备名称。PRI 会替换设备音效并降低整机音频保护，卸载后保护设置仍保留。未勾选时不会安装 PRI。HaptiDeck 自研的系统混音实验组件单独构建。组件开发和签名状态见 [Windows APO](windows/apo/README.md)。

Windows 可直接打开包内的 Beat.wav，支持 96 MB 以内 WAV。Android 选择 32 MB 以内的双声道 PCM16 WAV，采样率 16–96 kHz。播放会循环，点设置里的「系统声音」切回。Windows 的手柄外放需原版蓝牙 DualSense 和可写的 HID 通道。

在 Windows 本机使用 MSVC 生成 Build 47 预览包，可运行 `windows/build-preview.ps1`。需要 VS 2022 C++、Rust MSVC、Python 3 和 pip。脚本在 `.build` 准备 SDK 与依赖并运行离线测试。`.build/probe.exe` 仅输出默认采集路径的统计值，加 `endpoint` 参数测试兼容回环，不写入录音。

制作离线安装包时，把 [NSIS 3.11](https://sourceforge.net/projects/nsis/files/NSIS%203/3.11/) 的 zip 解压到 `.build/tools/nsis-3.11`，把 Microsoft [WebView2 Evergreen x64 独立安装程序](https://go.microsoft.com/fwlink/?linkid=2124701) 保存为 `.build/tools/WebView2Runtime.exe`，运行 `windows/package.ps1`。安装包只在未检测到运行时时安装它。安装到当前用户，不附带虚拟声卡驱动。

## 手柄

| 型号 | macOS | Windows | Android |
| --- | --- | --- | --- |
| DualSense | 关机后按住 Create + PS，快闪后在蓝牙设置配对。已有人手确认无线短脉冲和系统混音 | 先在系统蓝牙里配对或接 USB。SDL3 增强报告和兼容震动路径待实机验证 | 蓝牙取决于系统是否暴露手柄振动器。USB OTG 接入后在开启前授权。HID 接口被占用时回退到系统振动器 |
| Switch Pro | 蓝牙 HID、独立左右 HD 震动、系统混音 | SDL3 HIDAPI、兼容震动、本地混音 | 蓝牙系统振动器，实验性 USB OTG |
| Joy-Con L / R | 单只或双只，蓝牙自动分左右、断开后合并 | 单只或双只，独立输出和按键合并 | 各自的系统振动器，单只折叠或双只分声道 |
| Joy-Con 2 L / R | 源码版「连接」→「Joy-Con 2」，长按内侧 SYNC 后点「一键连接」。临时 BLE 会话，已实测双侧输入、体感鼓触发和系统混音 | 选择 Joy-Con 2，支持单只和双只、甩腕、摇杆及按键 | 源码测试版选 Joy-Con 2，点「开始连接」，分别长按两侧 SYNC，允许系统声音 |
| Switch 2 Pro | 源码版「连接」→「Switch 2 Pro」，长按顶部 SYNC 后点「一键连接」。临时 BLE 会话，未实测 | 选择 Switch 2 Pro，支持双握把和按键、摇杆 | 选择 Switch 2 Pro，启动后长按顶部 SYNC |

**实测范围**　Mac 已收到 Joy-Con 2 双侧输入和击打事件。Windows 通过 GitHub Actions 上的 WebView2 启动、五款手柄设置切换、虚拟手柄和音频测试。Android 通过 API 35 模拟器界面及本地节拍测试。三星 Galaxy S24 Ultra 已验证 Joy-Con 2 双侧蓝牙输入和系统音乐跟拍震动。Windows 45 已在一台 Windows 11 电脑上验证双只 Joy-Con 2 蓝牙报告、左右震动指令和 UR22C 系统混音。实体快速连按、挥腕识别率、主观震感和其他电脑的兼容性待验证。其他 Android 手柄待测。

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

Android 的系统手柄按键仅在应用前台接收，二代蓝牙直连由播放服务接收。Windows 和 Android 的循环以 144 BPM 为基准，触感分析随实时输入变化。Mac 的倾斜空间效果、体感乐器、控制器外放和详细映射见 [Mac 手册](RUN.md)。


## 声音与隐私

- 音频在本机内存分析，应用不保存或上传采集的音频。Android 使用 [AudioPlaybackCapture](https://developer.android.com/media/platform/av-capture)，不创建屏幕视频流，不采集麦克风。播放方可拒绝采集，通话和部分受保护内容不会产生波形。
- [Windows 回环](https://learn.microsoft.com/en-us/windows/win32/coreaudio/loopback-recording)和 Mac 系统混音可能包含通知。Mac 开启 DJ 后，当前输出上的通话也会被处理，手柄外放可能让旁人听到声音。通话前可暂停。
- 有波形但无震动时，先检查设备状态和强度，再用内置节拍或 Beat.wav 排除播放器限制。Windows 请关闭同时占用控制器的映射软件后重试。Android 没有系统振动器时，蓝牙连接成功也可能只能接收按键。

## 构建和验证

在仓库根目录运行。Mac 构建会覆盖仓库内同名应用，请从独立工作副本构建。

| 目标 | 依赖 | 命令 |
| --- | --- | --- |
| Mac | Xcode 命令行工具、Homebrew opus | `brew install opus` 后运行 `./build.sh test` |
| Windows | MSYS2 UCRT64、GCC、windres、CMake、Ninja、curl、tar、Python 3、Rust stable | `rustup target add x86_64-pc-windows-gnu` 后执行 `windows/build.sh`，生成 .build/windows，脚本校验 SDL 3.4.22 与 WebView2 SDK 下载摘要 |
| Android | JDK 21、SDK 36、NDK 29.0.14206865、CMake 4.1.2 | `cd android && ./gradlew assembleDebug`，输出 build/outputs/apk/debug |
| 跨端面板 | Chrome、Node.js、playwright-core | `npm install --prefix .build/parity playwright-core && NODE_PATH=.build/parity/node_modules node Tests/Panel.cjs`，检查中英文、五款手柄和四种屏宽 |
| 共享引擎 | C++17、zlib | `c++ -std=c++17 -O2 portable/check.cpp Sources/Engine.cpp -lz -o /tmp/ut-check && /tmp/ut-check` |

运行 `bash Tests/panel.sh` 可在 Mac 桌面点按应用控件，截图输出至 .build/panel。测试模拟设备和音频状态，隔离用户偏好。

版本号由 VERSION、Info.plist、Windows 资源和 Android 构建号共同校验。发布前执行 `python3 Tests/version.py v0.12.0`，递增构建号，更新 CHANGELOG，使用带注释的 vX.Y.Z 标签。预览包放在 GitHub Releases，附 SHA-256。源码仓库不包含签名密钥和个人设备日志。

[技术调研](docs/research.md) · [WaveBird 许可](WaveBird-LICENSE.txt) · [DualSense 宣传片](film/dualsense/SOURCES.md) · [初版概念片](film/README.md) · [SDL](https://github.com/libsdl-org/SDL) 和 [Opus](https://opus-codec.org/) 许可随各自安装包分发。
