# 更新记录

## 未发布

- 更新 [20 秒演示](film/encore/README.md)，横竖版均展示双握把震动、触摸板搓碟、Joy-Con 开合声场和 ZL / ZR 蓄力回弹。

### Mac 和 Android

- 两代 Switch Pro 和 Joy-Con 共用 ZL / ZR 触感。按下同侧短震，按住跟拍，双键蓄力后松手回弹。断连、关闭 DJ 或强度归零时停止。

### Android

- 普通模式优先读取播放器音效会话和频谱，可按应用选择音频范围。支持均衡器时可直接控制扫频、切分和低音。播放器未开放音效时可演奏鼓组或尝试系统采集。
- 新增可选的[完整混音](android/route/README.md)，通过 Shizuku 将媒体和游戏音频送入本机混音。此前 Galaxy S24 Ultra 的整曲变调验证使用独立 LiveMix 调试助手。新版 Shizuku 流程已在 Android 15 模拟器验证。
- 新增独立的「蓝牙增强」开关，支持初代 Pro 和 Joy-Con 的 HD 震动，以及 DualSense 的自适应扳机、灯条和震动。两项增强均默认关闭，需 Android 13 及以上主用户授权。
- 初代 Joy-Con 分左右输出，单只连接时取较强一侧。初代 Pro 的 USB 连接在后台检查震动启用应答。DualSense 蓝牙扳机的起振、持续和释放指令与 Mac 对齐。
- 新增图文手柄选择列表，Joy-Con 2 左右分开显示连接状态。切换手柄保留音频会话。双腕外翻触发两次短震，慢收留回声，快收落重拍。
- 新增五款手柄共 10,245 帧[输入回放](android/src/androidTest/java/studio/undertone/DeckReplay.java)。三星 Galaxy S24 Ultra 已匹配初代 Pro 和左 Joy-Con 的蓝牙设备，增强模式的实体震感和扳机阻力待验证。

## 0.13.0 · 桌面预览版 · Build 48

- Windows x64 提供离线安装包，包含 WebView2、VST3 和可选 PRI System Rack。已授权输出可自动跟随。PRI 未签名，启用时降低整机音频保护并替换设备音效，卸载后保护设置仍保留。详见[安装与恢复](windows/pri/README.md)。
- Windows 改进蓝牙 DualSense 连按处理、鼓点震感、灯条与扳机反馈，补齐触摸板手势图标，加入 MP3 和 FLAC 本地播放。
- Windows 新增初代 Switch Pro 和 Joy-Con 应用内配对，改进 Joy-Con 2 双侧输入与反馈。初代 Joy-Con 双持蓝牙稳定性仍待验证。
- macOS 修复初代 Joy-Con 单侧体感恢复，延长面板操作提示的可见时间。
- 新增[英文说明](README.en.md)，补充两端系统音频处理原理和首次使用步骤。

## 0.12.0 · 预览版 · Build 25

- Windows 与 Android 采用同一套离线面板，按 Mac 的布局显示波形、最近六次操作、分型号的连接图和底部设置。手柄参数分别保存。Windows 需要 WebView2 Runtime。
- 两端支持 Joy-Con 双手独立选音色、单独关闭敲击及按回收速度变化的开合声场。演奏混音使用内置节拍或本地 WAV。

- Mac 主面板从波形开始，底部保留连接状态与设置齿轮。设置页第一行和菜单栏右键均可启停。宣传片同步更新。
- Mac 版 Joy-Con 和 Joy-Con 2 增加独立的「敲击」开关，默认开启。开合声场提示只在每次启动后首次就绪时显示四秒。
- Mac 双 Joy-Con / Joy-Con 2 支持开合声场。双腕外翻抽离低音，慢收保留节拍回声，快收落重拍。原「体感鼓」开关更名为「体感」。
- Mac 操作记录缩小图标，摇杆方向标在外沿。Joy-Con 与 Joy-Con 2 的体感鼓支持左右手独立选音色，保留旧配置。
- Mac 面板固定在所点的菜单栏图标下方，打开和切换页面时保留原应用的键盘焦点。
- 换用双波形图标。Mac 最近六次操作加入左右摇杆、搓碟方向、倾斜与左右手体感鼓。Switch 2 Pro 收到输入后可启动 DJ 混音。
- Windows 与 Android 增加 Joy-Con 2、Switch 2 Pro 临时 BLE 连接，支持分侧震动、按键、双摇杆和体感触发。初代手柄可在驱动开放传感器时参与体感演奏。待实机验证。
- 宣传片 Field 版更新 Joy-Con 段，展示敲击、慢收回声和快收重拍。
- 20 秒版宣传片将片尾完整停留时间延长至约 2.17 秒，保留最后五秒的配乐。Groove 版按乐句重排鼓点与滑音，R 循环仅保留半拍。
- macOS 支持初代 Joy-Con 和 Joy-Con 2 体感鼓，可单手敲击、双手合击或交替切片。Joy-Con 2 独立识别左右轻挥与连续击打，底鼓和边击使用不同的震动包络。
- 新增五款手柄的连接指南。菜单栏右键可开关触感、连接手柄、打开设置、切换中英文或退出。缩短了 DJ 和体感鼓开关与文字的距离。
- Mac 波形面板改用 8 点小圆角和纯色底，移除描边。
- 宣传片从播放器点播开始，用动态频谱代替歌名，加入 DualSense 双握把震动特写，保留深色光场，片尾显示平台图标和手柄名称。

## [0.11.1](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.11.1) · 2026-12-22 · Build 18

- Mac 按键序列采用各平台键形。DualSense 区分面键、肩键、扳机和触摸板，Switch Pro 与 Joy-Con 分别显示十字键与独立方向键。新增 12 组模拟按键截图。
- 影片重建初代 Switch Pro 的肩键、握把、壳体厚度和分模线，调整镜头透视。Windows 和 Android 仅同步版本号。
- 宣传片改为 DualSense 开场，新增按键、扳机、灯条和倾斜混响演示。仓库与片尾统一为 [chenhe20/HaptiDeck](https://github.com/chenhe20/HaptiDeck)。

## [0.11.0](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.11.0) · 2026-12-22 · Build 17

- Undertone 更名为 HaptiDeck。应用标识保持不变。Windows 和 Android 同步更名。
- Mac 使用石墨底色、冰蓝开关、蓝紫波形。菜单栏图标区分暂停、等待和连接。鼠标操作隐藏焦点框，Tab 键保留焦点指示。
- DualSense、Switch Pro、Joy-Con 可在 Mac 显示最近六次按键和演奏效果。Switch 2 Pro 仍限实验性触感。
- [宣传片](film/show/README.md) 更新 Switch Pro 外壳、肩键、摇杆与材质，加入实时按键提示和开源片尾。

## [0.10.1](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.10.1) · 2026-12-22 · Build 16

- Mac 菜单栏开关以底色和滑块方向区分开关状态，滑杆支持连续拖动。修复窗口顶边越界，精简问号说明，按键检测提示随进度刷新。
- Mac 通过 242 项离线检查，面板交互测试覆盖 33 个截图场景。设备连接与音频状态为模拟。Windows、Android 仅同步版本号。
- [20 秒 4K 短片与三款手柄的 Blender 工程](film/show/README.md)。演示左右震动、搓碟、切片和低通扫频。


## [0.10.0](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.10.0) · 2026-12-22 · Build 15

- Switch Pro、Joy-Con L / R 支持。Mac 加入蓝牙 HD 震动、左右配对和系统 DJ。Windows 新增按设备输出的 HD 指令及兼容震动回退。Android 新增左右振动器路由、摇杆合并和实验性 Switch Pro USB 通道。
- [新版 20 秒短片](https://github.com/chenhe20/HaptiDeck/releases/download/v0.10.0/Undertone-DualSense.mp4)改用按实拍校正的 DualSense 模型。底模来自 Taohid Animation，详见[署名与改动](film/dualsense/SOURCES.md)。
- Mac 242 项离线检查通过。[Windows 虚拟设备](https://github.com/chenhe20/HaptiDeck/actions/runs/51073925527)验证双 Joy-Con 加入、移除、单只输出和 Pro 停振。共享引擎验证 1024 档输入，Android 15 模拟器验证播放、混音和手机震动请求，JVM 检查设备筛选与分路。三端均待任天堂实体手柄测试。

## [0.9.0](https://github.com/chenhe20/HaptiDeck/releases/tag/v0.9.0) · 2026-12-22 · Build 14

首个三平台私测版。

- Windows x64 新增托盘、系统回环、波形、相位、手柄自动重连、兼容震动、DualSense 灯光和扳机输出、本地 WAV 混音。
- Android 10+ 新增系统播放采集、前台通知、手柄与可选手机震动、实验性 DualSense USB、内置节拍及本地 WAV 演奏。
- macOS 保留 0.8.1 的系统混音与控制器路径。三个平台使用同一 C++ 分析与混音代码。
- 增加 GitHub Actions 版本校验、跨采样率测试、Windows 虚拟手柄输入和输出测试。附 20 秒原创新片、Blender 源文件和校验摘要。

### 验证记录

| 环境 | 已验证 | 尚未验证 |
| --- | --- | --- |
| Mac arm64 | 本地编译、签名校验、226 项离线检查 | 0.9.0 未重启替换用户正在运行的应用 |
| [Windows x64](https://github.com/chenhe20/HaptiDeck/actions/runs/51068348766) | 原生编译和启动、虚拟音频设备、按键改变混音、虚拟手柄收到马达和灯光指令、暂停停振 | 真实 WASAPI 播放设备、蓝牙与 USB 实体手柄、扳机力度 |
| Android 15 模拟器 | 安装、冷启动、第二个应用播放音乐时采集到波形、停播后归零、系统震动请求、模拟 X 键改变混音、停止服务 | 真机 USB 接口占用、蓝牙振动器、触感与延迟 |
| [共享引擎](https://github.com/chenhe20/HaptiDeck/actions/runs/51068348905) | 44.1 / 48 / 96 kHz 合成底鼓、混音差异、灯色、扳机释放和静音 | 真实曲库长时间听感 |

## [0.8.1](https://github.com/chenhe20/HaptiDeck/tree/v0.8.1) · 2026-12-22 · Build 13

导入已有 Mac 版本。修复回放回调停滞后原声恢复，增加退避重试，保留手柄输入与触感。更早版本的功能演变和实测记录见 [Mac 手册](RUN.md)。
