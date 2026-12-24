# HaptiDeck

简体中文 · [English](README.en.md)　|　[下载](https://github.com/chenhe20/HaptiDeck/releases) · [更新记录](CHANGELOG.md) · [MIT 许可](LICENSE) · [第三方许可与署名](THIRD_PARTY.md)

**让手柄跟着音乐震动，也让手柄改变音乐。** 底鼓变成短促冲击，低音滑动时左右握把的重心随之变化。打开 DJ 后，可以用摇杆扫频、肩键切片和触摸板搓碟。

## 下载与首次使用

| 平台 | 安装入口 | 首次使用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | [v0.13.0 离线安装包 · Build 48](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-0.13.0.48-Windows-x64-Setup.exe) | 先接好常用耳机或音箱。支持的默认输出会预选系统混音，安装前请先阅读下方安全说明 |
| macOS 14.4+ · Apple Silicon | [在 Releases 中选择 Mac 安装包](https://github.com/chenhe20/HaptiDeck/releases) · [源码构建](#构建和验证) | 将 HaptiDeck.app 放入「应用程序」，打开后点击菜单栏双波形图标 |
| Android 10+ · arm64 / x86_64 | [v0.12.0 测试 APK](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.12.0) | 在设置中开启系统声音并授权，或直接使用「演奏节拍」。下文标明源码版新增功能 |

> [!WARNING]
> **Windows 安装包未签名。** 可选的 PRI System Rack 1.0.1 和音频处理组件（APO）也未签名。启用系统混音需要管理员许可，会备份并替换所选输出的现有音效，短暂中断声音。PRI 将整机的 `DisableProtectedAudioDG` 设为 `1`，降低 Windows 音频保护，可能影响受保护内容。**卸载后此设置仍会保留。** 需要保留原有保护时，请在安装时取消勾选「启用系统混音」。本地混音和系统声音跟拍仍可用。[安装、卸载与恢复说明](windows/pri/README.md)

1. 选中手柄型号，点「连接」，按照配对图连接手柄。右下角齿轮进入设置，确认总开关已开启。
2. 播放音乐，看波形是否变化，再按肩键查看最近操作。Windows 可先点「试奏」或打开自己的 MP3、FLAC 或 PCM WAV（WAV 最大 96 MB）。
3. 要改变外部播放器的声音，请选择「系统声音」并开启 DJ。Windows 还需确认当前输出显示「系统混音」。只有波形时，可能仅在分析声音。

[![HaptiDeck · 音乐触感演示](docs/motion.jpg)](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K.mp4)

[Switch Pro 与 Joy-Con 配对和按键](docs/nintendo.md)　·　[Blender 模型与实拍参照](film/show/README.md)

## 两个平台怎么处理声音

### macOS

HaptiDeck 用 [Core Audio Process Tap](Sources/Capture.swift) 读取系统声音，按低频、瞬态和左右声道能量驱动手柄。仅跟拍时保留原声。打开 DJ 且当前输出支持双声道混音时，应用排除自己的回放，使用 `mutedWhenTapped` 在采集期间静音被采集的原声，经私有聚合设备把处理后的立体声送回当前输出。这样只听到一份音乐，播放器进度和默认输出保持不变。混音失败时应用恢复原声并重试。

首次开启请允许系统音频录制，蓝牙直连还需蓝牙权限。自行构建的应用使用本地签名，未经 Apple 公证。权限异常时到「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」检查，重启应用后重试。[Mac 操作手册](RUN.md)

### Windows

| 模式 | 处理路径 | 能听到什么 |
| --- | --- | --- |
| 系统跟拍 | WASAPI 优先使用排除本应用的进程回环，必要时回退到默认设备回环 | 播放器原声。回环数据用于波形、震动和灯光，不会再播放一遍 |
| 系统混音 | Windows 共享模式输出 → PRI 的 APO → [HaptiDeck VST3](windows/vst3/README.md) → 当前播放设备 | 插件在音频回调中直接处理原有样本，不修改播放器音量、默认声卡或应用路由。控制数据超时约 160 毫秒后恢复原声 |
| 试奏或本地音乐 | 应用解码 → [混音引擎](Sources/Engine.cpp) → 默认输出 | 直接听到处理后的音频，无需 PRI。点「返回系统」切回 |

离线安装包内含 WebView2 运行时安装程序、PRI 和插件。正常交互安装时，确认输出设备并批准管理员请求后，安装器自动配置机架、加载插件并用静音检查处理回调。无需手动选插件路径或安装虚拟声卡。已有其他 PRI 配置时会停止自动配置，避免覆盖。静默安装和仅解压不会启用 PRI。

应用会跟随已授权的默认播放设备。第一次切换到新耳机或音箱，需在面板点「启用混音」并确认设备。关闭窗口后可从系统托盘暂停或退出。卸载时可选择恢复本包绑定的设备音效，PRI 需单独卸载。另有[独立的原生 APO 实验项目](windows/apo/README.md)，离线安装包使用 PRI 方案。

## 手柄与兼容性

| 型号 | 连接和操作 | 已知限制 |
| --- | --- | --- |
| DualSense | 关机后按住 Create + PS 至快闪，在系统蓝牙里配对。Windows 也可接 USB。支持触摸板、灯条、扳机和倾斜控制 | Windows 蓝牙波形震动与手柄外放仍在测试，外放需要原版手柄和可写 HID。蓝牙延迟和快速连按表现因设备而异 |
| 初代 Switch Pro | Windows 在「连接」选择型号，长按顶部 SYNC 后点「一键连接」。Mac 使用蓝牙 HID | Windows 的震动依赖驱动和手柄输出通道，部分连接可能只有输入 |
| 初代 Joy-Con L / R | Windows 长按两只内侧 SYNC 至灯来回闪，点一次「一键连接」。已连一只时只搜索另一只。Mac 可单只或双只使用 | Windows 实测有发现失败和短暂连接后断开的情况，双侧稳定连接尚未确认 |
| Joy-Con 2 L / R | 选中型号后分别长按内侧 SYNC，使用应用内低功耗蓝牙连接。支持单侧、双侧、体感鼓和开合声场 | Mac 已验证双侧输入与击打。Windows 分侧显示状态，适配器会影响连接质量 |
| Switch 2 Pro | 选中型号并长按顶部 SYNC，使用应用内低功耗蓝牙连接 | Mac 暂缺实机验证。Windows 低电量时可能有输入但没有震动 |

Windows 已在本机读取蓝牙 DualSense 按键与触摸板输入。自动测试覆盖五种手柄面板、模拟输入和音频处理。尚未在另一台全新 Windows 电脑上验证安装全过程，也未做三端同硬件延迟对比。[任天堂手柄指南](docs/nintendo.md)

## Mac 菜单栏

参见 [Joy-Con 和 Joy-Con 2 体感鼓](docs/nintendo.md)。Mac 可为左右手独立选择九种音色，双手合击加重音。开启 DJ 后快速交替三次即可切片。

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

Android 的系统手柄按键仅在应用前台接收，二代蓝牙直连由播放服务接收。Android 12 及以上可使用驱动开放的 DualSense RGB 灯条和体感传感器。短按 L3、R3 松手触发，按住 180 毫秒后倾斜控制混响与回声。播放器会话下对应空间滤波与回声鼓。自适应扳机需可写的 USB 连接。Mac 的倾斜空间效果、体感乐器、控制器外放和详细映射见 [Mac 手册](RUN.md)。

## Android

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

应用内播放支持 32 MB 以内的双声道 PCM16 WAV，采样率 16–96 kHz。Android 优先使用已授权且可写的 USB 手柄，再查找系统提供震动能力的手柄。手机震动回退默认关闭。三星 Galaxy S24 Ultra 已验证 Joy-Con 2 双侧输入与系统跟拍，以及蓝牙 DualSense 的按键、摇杆、滑动、马达和灯条状态。

## 常见问题与隐私

- **有波形，按键没改变音乐**　先确认面板有按键记录，打开 DJ 和对应按键功能，调高效果音量。Windows 可先试奏，再检查系统混音状态。ASIO、独占播放、硬件卸载、禁用音频增强或不兼容的声卡可能绕过插件。Mac 请检查双声道输出和录制权限。
- **有按键，没震动**　检查总开关、震动强度、电量和手柄型号。确认其他映射软件没有占用手柄。蓝牙配对成功不代表震动通道可写。
- **声音与隐私**　采集的声音仅在本机内存处理，不保存或上传。系统声音可能包含通话、通知和游戏音效，混音会影响这些声音。手柄外放可被旁人听到，通话前建议暂停。Android 可选的系统采集只请求音频，不创建屏幕视频流。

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

在 Windows 本机使用 MSVC 生成 Build 48 预览包，可运行 `windows/build-preview.ps1`。需要 VS 2022 C++、Rust MSVC、Git、Python 3.12 x64 和 pip。脚本在 `.build` 准备 SDK 与依赖并运行离线测试。`.build/probe.exe` 仅输出默认采集路径的统计值，加 `endpoint` 参数测试兼容回环，不写入录音。

制作离线安装包时，把 [NSIS 3.11](https://sourceforge.net/projects/nsis/files/NSIS%203/3.11/) 的 zip 解压到 `.build/tools/nsis-3.11`，把 Microsoft [WebView2 Evergreen x64 独立安装程序](https://go.microsoft.com/fwlink/?linkid=2124701) 保存为 `.build/tools/WebView2Runtime.exe`，运行 `windows/package.ps1`。安装包只在未检测到运行时时安装它。安装到当前用户，不附带虚拟声卡驱动。

发布前执行 `python3 Tests/version.py v0.13.0` 核对跨端版本。可将 Windows 的 `Get-FileHash .\HaptiDeck-0.13.0.48-Windows-x64-Setup.exe` 结果与 [Release](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.13.0) 中的 SHA256SUMS.txt 比较。

[技术调研](docs/research.md) · [WaveBird 许可](WaveBird-LICENSE.txt) · [DualSense 宣传片](film/dualsense/SOURCES.md) · [初版概念片](film/README.md) · [SDL](https://github.com/libsdl-org/SDL) 和 [Opus](https://opus-codec.org/) 许可随各自安装包分发。
