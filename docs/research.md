# Undertone ｜ 音乐触感产品方案与技术证据

[Mac 实机版与测试记录](../RUN.md) · 以下保留最初产品方案

2026-12-22 · 产品讨论稿 · [打开 13.7 秒离线试听](../preview.html)

**Mac 上照常放歌，手柄无线连接，菜单栏打开一次。底鼓有撞击，808 有起伏，低频撤掉时双手安静。** 首批以 DualSense 和 Nintendo Switch 2 Pro 为目标，两者都要能成为日常主力。Windows 和初代 Switch Pro 保留。当前交付是体验原型和技术调研，未实现系统抓音和实机输出。

## 01 ｜ 打开之后发生什么

- **第一次**。主动打开音乐触感时申请系统音频采集权限，说明只在内存处理。DualSense 走系统蓝牙配对。Switch 2 Pro 在应用内搜寻，提示长按 SYNC，优先试临时会话。设备未连接时可预览节拍，无需登录。
- **日常**。菜单栏图标区分关闭、等待手柄、已连接但无音频、正在响应。点开只有一个小窗。选择手柄、夜场或轻触，调强度、鼓点冲击和低音厚度。设置按手柄记忆。关闭窗口后继续工作，关闭触感立即停振，结束采集并释放设备。
- **换耳机或音箱**。默认跟随 Mac 本机实际播放链路。重新识别输出、采样率和时间戳，清空旧队列，恢复该组合的同步值后淡入。换设备不要求重开 App。多输出只能选一个听音位置做同步参考。
- **听歌以外**。默认系统混音，游戏和提示音也可能触发。高级选项可限定播放器进程或排除应用。浏览器多标签共用音频进程时不能保证只取一个标签。遇到游戏或 Steam Input 同时控制手柄，提供一键让出，不与游戏轮流抢写。
- **灯光**。DualSense 灯条以暗紫或琥珀为底，低频决定亮度，重拍短暂提亮，段落改变才缓慢换色。灯光可关，默认不开扬声器和自适应扳机。Switch 2 Pro 先只使用状态指示，初代可探测 HOME 单色灯。两代均不承诺 RGB 灯效。
- **第一版建议**。一次驱动一只，暂缓多人同步。设置里保留一段校准声，无需选歌、导入、播放器账号、曲库和外接麦克风。演示页左侧时间线与“原始低频”是调研对照工具，日常界面采用右侧小窗。

[WaveBird 的配对提示和暂不配对选项](https://github.com/murphyjt/wavebird/blob/98de7b6503989a53611c5fab0c0710aea46c90a4/WaveBird/Pairing/PairingSheet.swift)明确指出写入长期配对可能覆盖主机记录。验证临时会话时，要测输出、断开、回主机三步。若临时会话做不到完整触感，先提示取舍，默认不写入长期配对。

## 02 ｜ 手里应该是什么感觉

| 音乐事件 | 目标感受 | 设计起点 |
|---|---|---|
| 鼓和 808 同时进入 | 两手短促、结实的一击，接着有重量 | 瞬态优先，在鼓头短暂压低持续层，约 60–100 ms 后恢复 |
| 808 长音、滑音 | 能摸到延续、滑动和收尾 | 跟随响度包络，音高趋势映射到实测有效振动范围，低置信度只跟强度 |
| 连续切分鼓 | 即便上个音还在，下一击仍然清楚 | 保护动态余量，检测真实起音，避免按固定 BPM 补拍 |
| 低沉男声、军鼓、踩镲 | 人声不持续嗡，踩镲不扎手 | 保留低频，按谐波持续性和瞬态证据降低中高频权重，默认克制细节 |
| Break 后重拍回归 | 即使旋律还响，双手也能安静下来 | 静音门带迟滞，弱段冻结自动增益，禁止把背景声抬成低音 |

低频信号只做低通能留下音色，却容易让持续音占满振幅。只取节拍会损失低音线条和切分。建议把**真实低频波形、鼓点瞬态、持续包络**分别保留，按硬件能力重新组合。混音下的鼓与贝斯会重叠，目标是知觉上的分层，无法仅凭频段恢复录音棚的独立音轨。

[Feel the bass](https://pubmed.ncbi.nlm.nih.gov/31697113/) 两项实验分别有 22 人和 18 人，使用汽车低音炮与振动背包，加入触觉后观察到更强的敲击、身体运动及更高的律动和愉悦评分。手掌上的偏好仍需单独测试。[实时双频触觉音乐播放器研究](https://pubmed.ncbi.nlm.nih.gov/24808330/)提供双频编码先例。[Apple Music Haptics](https://developer.apple.com/documentation/mediaaccessibility/music-haptics) 为已知曲目调取触感轨。本产品要求未知音乐、DJ 现场混音和视频都能响应，首选实时信号分析。

## 03 ｜ 关键开源证据和复用边界

| 参考 | 可以验证的部分 | 产品影响 |
|---|---|---|
| [MacGameFix 引擎](https://github.com/MathiasKowoll/MacGameFix/blob/fe912cf1f3463cdc44d5f1d6b7ea079aa8e185d9/engine/README.md) · [实测记录](https://github.com/MathiasKowoll/MacGameFix/blob/main/docs/vibration.md) | Mac 上将第 3、4 通道重采样到 3 kHz，以每块 64 帧送到蓝牙 DualSense。项目有游戏实测记录 | 先独立验证波形输出。无需引入 Wine 或虚拟游戏设备 |
| [bridgeplay](https://github.com/hendrayoga/bridgeplay/blob/main/docs/dualsense-bluetooth.md) | 作者在 macOS 27、CrossOver 26.3 和普通 DualSense 上验证过传输原型，包含录制波形和游戏灯效 | 参照单写入线程、有限缓冲和延迟计数。当前 Mac 为 26.6.2，需单测 |
| [WaveBird](https://github.com/murphyjt/wavebird) · [Pro 2 编码](https://github.com/murphyjt/wavebird/blob/98de7b6503989a53611c5fab0c0710aea46c90a4/WaveBird/Profiles/ProControllerProfile.swift) · [传输](https://github.com/murphyjt/wavebird/blob/98de7b6503989a53611c5fab0c0710aea46c90a4/WaveBird/Transports/BLE/BLETransport.swift) | MIT，CoreBluetooth 连接 Switch 2 Pro，42 字节报文，左右各一组高低频参数，约 15 ms 刷新，处理写队列满 | 优先评估抽取物理连接与编码部分。项目要求 macOS 26+，产品最低版本另测 |
| [S2P-XInput-Lite](https://github.com/duoduo-88/S2P-XInput-Lite) · [算法源码](https://github.com/duoduo-88/S2P-XInput-Lite/blob/7cb2d7eb26a43031ca83673bd290cc877a2ca1b9/src/audio_haptics.py) | Windows 六频段，分离冲击、重量、锐度、延续，含人声衰减和高频节奏。第一段覆盖 20–120 Hz | 最接近 Switch 2 Pro 目标。用同曲同强度对比，专项测 808 与底鼓重叠。GPL-3.0，实现复用前核对分发要求 |
| [DualSense BT Audio](https://github.com/Jindantesparda/dualsense_BT_audio) | Windows WASAPI 系统声音，可只开触感，支持低音到全频调节。项目自报该路径约 100–200 ms | 证明链路可运行，不能把该延迟当成所有蓝牙路径的下限 |
| [DualSense Client](https://github.com/DualSenseClient/DualSenseClient) · [Fancy Haptics](https://store.steampowered.com/app/5086120/Fancy_Haptics/) | 前者有音频联动灯光、蓝牙触感和配置管理，后者是 Steam 免费同类产品，覆盖实时声音和两类振动风格 | Windows 已有免费替代。可验证的差异是 Mac 无线双手柄覆盖、音乐细节、长期舒适度和换输出后的同步 |
| [RenHDrum](https://github.com/trzz1214/RenHDrum) · [SDL 初代驱动](https://github.com/libsdl-org/SDL/blob/5bd067cf1f16f27db721d142d2fbb6fbcde85c78/src/joystick/hidapi/SDL_hidapi_switch.c) | 前者以游戏 HD Rumble 数据为输入，后者有左右编码、HOME 单色灯与普通震动写入节流 | 可借鉴设备适配。SDL 普通路径以 30 ms 控制写入，原始效果路径还要自行限速 |

**兼容性口径**。[Sony 官方说明](https://www.playstation.com/en-us/support/playstation-gaming-on-pc/)未对 Mac 提供该游戏触觉特性的兼容承诺。[chiaki-ng](https://github.com/chiaki-ng/chiaki-ng/blob/main/docs/setup/controlling.md) 记录了 Mac USB 四声道配置。USB 可作为波形对照和诊断路径，蓝牙是正式验收目标。所有社区实现都需要在独立菜单栏应用、目标系统和实际固件上复核。

## 04 ｜ 系统声音、无线触感与时钟

建议 SwiftUI MenuBarExtra 加 Core Audio、IOHID 和 CoreBluetooth。将信号分析、设备曲线和测试向量放进独立可移植的 C++ 库，Windows 托盘端使用相同算法。原生回调只写预分配的环形缓冲，界面降采样读取电平，不参与发送时序。

1. **声音入口**。Mac 使用 [Core Audio Tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) 和[全局混音排除自身](https://developer.apple.com/documentation/coreaudio/catapdescription/initstereoglobaltapbutexcludeprocesses%3A)，不静音源进程，不改默认设备。参考 [AudioCap](https://github.com/insidegui/AudioCap) 和 [SyncHz](https://github.com/jcongaku/SyncHz)。Windows 用 [WASAPI loopback](https://learn.microsoft.com/en-us/windows/win32/coreaudio/loopback-recording)，应用选择走[进程树采集](https://learn.microsoft.com/en-us/samples/microsoft/windows-classic-samples/applicationloopbackaudio-sample/)。需区分没有权限、没有音频、输出切换和源本身受保护。独占、远端独立播放或受保护的内容可能没有本机可读信号。
2. **分开快慢分析**。先以 48 kHz 内部时间基准、约 5 ms 更新试验。用因果滤波和快慢包络差找低频突增，配合较高频攻击声判定鼓头。用更长窗口跟踪 25–90 Hz 的延续与滑音。40 Hz 一个周期就要 25 ms，等待几个周期确认音高会错过第一击。先发冲击，后补纹理。若缺少音高证据则保持稳定载频。输入可按曲目慢速归一化，输出另设峰值、持续功率和占空比限制。
3. **DualSense**。优先单独发触感波形，参考 MacGameFix 的 0x32 路径，约 21.3 ms 一块。低频主体居中，细节保留少量双声道差，按握把实测频响补偿。灯光与波形共用一个写入调度器，拥塞时先减少灯光更新。普通 rumble 与波形模式互斥，避免更新灯光意外切回普通震动，参见 [SDL PS5 驱动](https://github.com/libsdl-org/SDL/blob/5bd067cf1f16f27db721d142d2fbb6fbcde85c78/src/joystick/hidapi/SDL_hidapi_ps5.c)。
4. **Switch 2 Pro**。以低频参数表示持续重量，高频参数表示鼓头轮廓。每侧分别控制。载频范围由实测决定，不直接把音乐 35 Hz 写成手柄 35 Hz。小于刷新间隔的瞬态做峰值保持，拥塞丢弃过时状态，停止帧有最高优先级。初代 Switch Pro 另做发送节奏和频响表。
5. **同步**。从同一音频事件到耳朵和手掌分别计时。初值结合[系统报告的播放延迟](https://developer.apple.com/documentation/avfaudio/avaudioionode/presentationlatency)与实测手柄路径。附加等待取 max(0, 听音延迟 − 触感延迟)。耳机声音更晚时可延后触感。手柄更晚时只能缩短采集、分析和排队，实时系统混音不能预知下一击。默认保留原声路径，不为强行对齐给所有声音加延迟。切换输出后按输出标识、手柄和连接方式恢复校准，允许手动微调。
6. **故障处置**。断流、睡眠、关停和权限撤销都触发清空缓冲与停振。链路已断时无法保证发出最后一帧，需实测手柄自身超时和重连后清零。恢复时先软启动，避免回放旧鼓点。诊断只保留计时、溢出、丢帧、强度统计，无原始音频。

## 05 ｜ 怎样判断值不值得继续做

| 验证顺序 | 方法 | 建议过关条件，均待实测 |
|---|---|---|
| 无线输出 | 两只手柄各自播放同一组轻脉冲、低强度扫频、滑音与停顿。DualSense 增加 USB 对照和灯光并发 | 左右能独立驱动，停振可靠，30 分钟不掉线、不发生持续积压。Switch 2 Pro 断开后验证主机仍能连接 |
| 抓音与切换 | 本机文件、浏览器、Apple Music、Spotify 分别测试。内置、USB、蓝牙耳机、音箱、AirPlay 分开记录 | 原声不被改路，换设备能恢复，不能采集时有明确状态。重点测试耳机和手柄同时无线 |
| 物理同步 | 用接触传感器采握把、麦克风采实际发声，接入同一时钟，连续测 100 个脉冲。无需消费者日常开麦 | 记录有符号偏移、绝对误差 P50/P95 和漂移。首轮目标中位绝对误差 ≤30 ms，P95 ≤50 ms。未达标要列明组合与瓶颈 |
| 音乐偏好 | 同一音量，随机次序比较普通强度映射、低频直通、分层渲染。先关灯，按握把加速度和主观强度匹配后再盲听，最后单测灯光 | 用鼓贝叠加、纯男声、密集切分、突然停顿和完整曲目评估。若仅更响、更强时获胜，继续调整动态。最后连续听 20 分钟看疲劳和机械噪声 |

首个验证版本围绕两条独立无线输出和一段固定参考编排。确认硬件能表达目标触感，再让实时分析追近参考曲线。这样可以分辨“算法没听懂鼓点”和“手柄没把鼓点打出来”。已有免费应用能对声音做出震动，继续投入的判据是听完一首歌后仍愿意把手柄握在手里。

## 试听范围

[preview.html](../preview.html) 为独立离线概念样机。原创 140 BPM、8 小节，音频与曲线共用事件时间表。三种模式、延迟、灯色、手柄选择和触感开关可交互。原始低频也是示意曲线，未对混音执行真实分离。设备选项展示功能差别，未模拟各型号机械频响。此阶段不安装驱动，不访问蓝牙和系统音频。
