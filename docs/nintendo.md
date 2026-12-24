# Switch Pro 与 Joy-Con

### Joy-Con 2 与 Switch 2 Pro · macOS 实验支持

菜单栏打开 HaptiDeck，点「连接」，在右上角选型号。取下 Joy-Con 2，长按[内侧 SYNC 小圆键](https://www.nintendo.com/jp/hardware/switch2/specs/assets/img/joyCon_switcher_img03.png)直到指示灯滚动，点「一键连接」。Switch 2 Pro 的 SYNC 在顶部 USB-C 旁。首次使用请允许蓝牙访问。若已在搜索，直接长按 SYNC 即可。

连接一只即可使用。第二只长按 SYNC，收到两侧输入后自动分左右。断开一侧时，保留另一侧并合并震动。总开关关闭时，单独连接不会启动系统音频采集。连接后点「开启音乐触感」。暂停状态下搜索 45 秒无结果会停止，可再试一次。

HaptiDeck 通过 CoreBluetooth 建立临时连接，退出后重新长按 SYNC。Joy-Con 2 已在 Mac 上验证双侧输入、体感鼓触发和系统混音。震动强度仍需按手感调节。协议参考 [WaveBird](https://github.com/murphyjt/wavebird/tree/98de7b6503989a53611c5fab0c0710aea46c90a4)。

### Windows 与 Android

Windows v0.13.0 预览版 支持在 HaptiDeck 内配对初代手柄。点「连接」，选择 Switch Pro 或 Joy-Con，长按 Pro 顶部或 Joy-Con 内侧的 SYNC，等指示灯来回闪烁后点「一键连接」。双持时，两只都进入配对模式后只需点一次。Windows 如提示配对，请确认。已配对的手柄可短按面键唤醒。初代 Joy-Con 在部分 Windows 蓝牙适配器上仍可能发现失败或短暂连接后断开。

Joy-Con 只连上一只时，可直接使用，也可以点「连接左手柄」或「连接右手柄」补上另一只。两侧都显示「已连接」才表示双持输入已就绪。若切换过电脑，旧配对无法回连，可点对应的「重新配对」，确认后只移除指定手柄的旧配对。附近有多只同侧手柄时请只让目标手柄进入配对模式。

二代在 Windows v0.13.0 和 Android v0.12.0 发布包中选择「一键连接」。

**Android 源码测试版**选 Joy-Con 2 或 Switch 2 Pro，点「开始连接」。长按 SYNC 约 3 秒，Joy-Con 2 左右分别操作。面板收到每侧第一帧输入后显示「已连接」。若只唤醒了手柄，继续长按 SYNC 进入配对。单纯连接无需音频授权。

第一次收到手柄输入后，Android 会弹出系统声音授权。取消后可点「开启系统声音」重试。普通采集使用播放音频接口。内置节拍和 WAV 可直接演奏。Android 10、11 蓝牙扫描会请求位置权限，12 及以上请求附近设备。源码版切换手柄时保留音频会话。

三星 S24 Ultra 实测双 Joy-Con 2 时，面板显示 L + R 后开启 DJ、体感。按键朝上，双腕外翻约 45°，展开时两下短震，波形下沿显示宽度。缓慢回正留回声，快速收回落重拍。算法只计算回收阶段的速度，展开时停留多久都可以。关闭「敲击」可保留开合。

| 机型 | 连接方式 | 演奏 |
| --- | --- | --- |
| Joy-Con 2 | 长按内侧 SYNC。双只分别操作 | 单只合并左右震动，双只分开。左底鼓、右边击、双手合击和交替切片 |
| Switch 2 Pro | 长按顶部 SYNC | 双侧震动，双摇杆、按键和甩腕重拍 |
| 初代 Joy-Con / Switch Pro | Windows 使用 SDL，Android 可用系统驱动或蓝牙增强，Pro 另支持 USB OTG | 体感需要驱动开放陀螺仪，Android 需要 12 或更高版本。系统未开放震动时仍可演奏 |

Android 源码版默认读取播放器会话和频谱，可通过兼容的均衡器扫频、切分。启用[完整混音](../android/route/README.md) 后可在兼容设备上独占处理媒体和游戏声音。按 R 循环，按 Y 搓碟，拨左摇杆滑音。应用通过 [excludeUid](https://developer.android.com/reference/android/media/AudioPlaybackCaptureConfiguration.Builder#excludeUid(int)) 排除自身音频，避免回授。Windows v0.13.0 可通过 [PRI 系统混音](../windows/pri/README.md) 直接处理共享模式的声音。旧版 Windows 和 Android v0.12.0 发布包在系统采集时仅驱动触感。应用内完整混音可用 Windows 包内 Beat.wav、Android「演奏节拍」或本地 WAV。

二代连接使用 [WinRT GATT](https://learn.microsoft.com/en-us/windows/apps/develop/devices-sensors/gatt-client) 和 [Android GATT](https://developer.android.com/develop/connectivity/bluetooth/ble/transfer-ble-data)，依据[广播格式](https://github.com/ndeadly/switch2_controller_research/blob/master/bluetooth_interface.md)分辨型号，从[通用输入报告](https://github.com/ndeadly/switch2_controller_research/blob/master/hid_reports.md)读取按键和双摇杆。参见 [Android 蓝牙权限](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions)。

### 初代 Switch Pro 与 Joy-Con 蓝牙配对

- Switch Pro 长按顶部 SYNC，Joy-Con 长按导轨上的 SYNC，看到指示灯滚动后在系统蓝牙中分别配对。两只 Joy-Con 需要各配对一次。
- Mac 在 HaptiDeck 下方选择「Switch Pro」或「Joy-Con」，打开总开关。设置中的「握把」会依次输出左侧、右侧、两侧短脉冲。连接一只 Joy-Con 时三下都发给同一只。双只接入后状态为「Joy-Con L + R」。只想保留震动时，关闭「DJ 互动」和「体感」。
- Windows 0.13.0 可在 HaptiDeck 中配对。识别到第一只 Joy-Con 时会继续查找另一只。断开一只后自动把两侧信号合到剩下的一只。可通过系统混音或本地音乐使用 DJ 互动。
- Android 先在系统蓝牙连接，再在应用中选中手柄。若能操作却没有震动，Android 13+ 主用户可打开「设置 → 蓝牙增强」，按提示[启动并授权 Shizuku](../android/route/README.md) 和「附近设备」。双 Joy-Con 分开震动，单只接收较强一侧。手机回退需手动开启。Switch Pro 可尝试 USB OTG，连接后开启并授权，HID 接口被系统占用时保留原驱动。

### ZL / ZR 握把反馈 · Mac 和 Android 源码测试版

两代 Pro 和 Joy-Con 共用触感算法。打开「DJ 互动」，轻按 ZL 或 ZR 触发同侧短震，按住随低音脉冲，双键长按约 0.72 秒蓄满后松手回弹。反馈由握把马达产生，强度跟随震动滑块。按键反馈独立于音乐触感延迟。

### Joy-Con 体感 · macOS 主分支

初代 Joy-Con 和 Joy-Con 2 均支持。「敲击」默认开启，跟随「体感」总开关。关闭「敲击」会停止击鼓、合击和交替切片，保留开合声场和已选音色。在「左手」与「右手」分别选择音色。每种手柄单独保存设置，下次甩腕生效。可选底鼓、军鼓、边击、边击＋镲、拍手、闭镲、三连镲、金属铃和木鱼。

按键朝上，下挥手腕击鼓。双手柄首次就绪时，波形右上角短暂提示开合声场的动作。体感鼓通过系统混音输出。最近六次操作以 L / R 区分，浅蓝色标记最新一击，波形右上角显示效果。

| 动作 | 声音与触感 |
| --- | --- |
| 左手 | 默认底鼓，左手短震 |
| 右手 | 默认边击＋镲，轻甩为边击，重甩叠加三连镲，右手短震 |
| 双手同时 | 在 70 毫秒内合击，叠加拍手，双手回弹 |
| 开合声场 | 同时打开「体感」和「DJ 互动」。按键朝上，双腕向外翻约 45°，低音逐渐抽离，声场展开并加入节拍回声。缓慢回正会留下回声，快速回正会触发一记低音和双手重震。力度随回正速度连续变化 |
| 左右交替 | 开启「DJ 互动」后，每次相隔 100–360 毫秒。第三击切入四分之一拍循环，第四击转三连切片，停手自动恢复 |

单只手柄可以演奏对应一侧。若提示「体感无信号」，先重新开关「体感」，再检查该侧蓝牙连接。体感失败时仍可使用原有按键和震动。音色选择通过模拟输入与混音测试。

### 交互

| 按键位置 | 功能 |
| --- | --- |
| Y / B / A / X | 搓碟、下坠、回声、切片 |
| L / R | 半拍、四分之一拍循环 |
| ZL / ZR | 降调、升调 |
| 左摇杆 | 水平控制速度，垂直控制音高 |
| 右摇杆 | 水平控制回声，垂直控制滤波 |
| 方向键 | 升八度、升五度、降八度、降四度 |
| − / + | 倒带、爬升 |

表中按键按原始 Nintendo 布局标注。Windows 和 Android 的初代手柄键值由系统驱动映射。单只可用按键依左右型号而定。Mac 的初代手柄读取 0x30 输入报告，二代读取 0x05。Nintendo 机型没有 DualSense 的触摸板、外放和自适应扳机。

### 技术与复测

- Joy-Con 2 逐个读取 [0x05 报告的体感样本](https://eimu.vante.systems/docs/devices/joycon2/#motion-block-0x2a)，按时间戳去重。轻挥结合角速度和加速度判断，连打时根据速度回落和再次加速识别下一拍。
- 初代 Joy-Con 在 macOS 上用 [0x40 子命令](https://github.com/dekuNukem/Nintendo_Switch_Reverse_Engineering/blob/master/bluetooth_hid_subcommands_notes.md#subcommand-0x40-enable-imu-6-axis-sensor)切换体感。每侧独立读取 [0x30 报告中的三组陀螺仪样本](https://github.com/dekuNukem/Nintendo_Switch_Reverse_Engineering/blob/master/imu_sensor_notes.md)，过滤单点尖峰，回稳后重新触发。

- 按 Nintendo 供应商 057e 与产品 2006、2007、2009 筛选。HD 震动使用两个独立的四字节频带描述，高频反映鼓头与清脆度，低频跟随音高，强度取左右触感波形。单只给两个位置写入较强一侧，双只恢复原始左右信号。静音和退出发送中性值。参考 [HID 报告布局](https://github.com/dekuNukem/Nintendo_Switch_Reverse_Engineering/blob/master/bluetooth_hid_notes.md)和[频率与幅度表](https://github.com/dekuNukem/Nintendo_Switch_Reverse_Engineering/blob/master/rumble_data_table.md)。
- Mac 使用 49 字节蓝牙报告。每个物理通道有独立序号，先启用震动，再请求完整输入。拒绝响应、写入失败和物理移除分别处理。Windows 使用 [SDL3 Switch HIDAPI](https://github.com/libsdl-org/SDL/blob/release-3.4.22/src/joystick/hidapi/SDL_hidapi_switch.c) 转发 10 字节震动指令，不支持时回退 SDL 兼容震动。Android 蓝牙增强发送 49 字节 HD 震动报告，保留系统输入模式。普通模式通过 [InputDevice](https://developer.android.com/reference/android/view/InputDevice#getVibratorManager()) 路由幅度，USB 直连 Pro 尝试 64 字节报告。
- 已测试虚拟输入、左右分配、热插拔、静音与错误路径。真机需确认三段握把测试、音乐间隙停振、拔掉一只后继续震动、接回后左右独立、暂停和退出停振。应用收到输入或写入成功不代表马达已实际动作。
