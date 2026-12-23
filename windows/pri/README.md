# HaptiDeck 40 · PRI System Rack 1.0.1

## 安装

在 Windows 10/11 x64 上，先接好平时使用的耳机或音箱。运行离线安装包，第二页会显示 Windows 默认播放设备。确认风险后勾选「我接受上述风险，安装并启用 PRI 系统混音」，按 Windows 提示批准管理员操作。无需指定声卡、路径、VST3 或预设。静默安装和仅解压模式均不启用 PRI。

**安全影响**　PRI 1.0.1 及其 APO 未签名。PRI 官方安装程序将整台电脑的 DisableProtectedAudioDG 设为 1，降低 Windows 音频引擎保护，可能影响受保护内容。这项设置在卸载后仍然保留。需要保持音频保护的电脑请跳过此选项。PRI 会备份并替换当前设备原有音效，重启 Windows Audio 时声音会短暂停顿。不会更改默认设备、播放器或应用音量。

打开 HaptiDeck，保持「系统声音」，用共享模式播放音乐。出现 HaptiDeck VST3 后试按手柄。安装检查验证默认输出的注册、专用机架和实际加载的插件路径。安装器会在共享模式发送静音，检查插件是否收到持续的处理回调，不采集或保存用户声音。ASIO、独占模式、硬件卸载、关闭音频增强或不支持系统音效的设备可能绕过处理。安装针对当前 Windows 用户和当时的默认输出，未授权的设备不会自动改动。

HaptiDeck 启动时会在托盘启动已配置的 PRI。若要在另一台电脑使用，请运行完整安装程序，勿复制已安装目录或旧电脑的 PRI 配置。已有其他 PRI 机架、其他版本或不一致的设备绑定会保留并中止自动配置。退出 HaptiDeck 后可重跑安装程序修复专用机架。安装程序不会自动升级 PRI。

## 检查和恢复

在安装目录运行 `.\HaptiDeckPRI.exe --check`。0 表示设备与机架匹配、PRI 已加载本包模块，且插件收到了实时回调。常见错误如下。

| 代码 | 含义 |
| --- | --- |
| 10、11 | Windows 接口或文件访问失败 |
| 12 | 默认输出不可用、系统音效关闭或设备已变化 |
| 13 | 检测到已有机架、不同设备或其他插件路径，已保留 |
| 14、15 | PRI 版本、系统保护状态、设备备份或插件哈希不符 |
| 16 | 专用机架无法安全退出或其他机架正在运行 |
| 17、18 | PRI 安装或用户配置写入失败，可能已取消管理员授权 |
| 19 | PRI 设备绑定失败或被取消 |
| 20–22 | 启动条件不满足或未能确认插件加载 |
| 23 | 恢复设备失败。保留安装目录，查看 PRI 日志后重试 |
| 24 | 未观察到连续处理回调，请检查该设备是否支持共享模式系统音效 |

卸载 HaptiDeck 时确认恢复，可调用 PRI 的官方工具还原本包绑定的设备。已存在的绑定不由本包解除。PRI 是独立安装的程序，可在 Windows 的已安装应用中单独卸载。其日志位于 %ProgramData%\PRISystemRack\Logs。音频保护恢复前须确认没有其他工具依赖该设置，并按安装前状态恢复，参阅[上游说明](https://github.com/pritezza/PRISystemRack/blob/v1.0.1/docs/WindowsAPO.md)。

## Upstream source and license

The independent [PRI System Rack 1.0.1 installer](https://github.com/pritezza/PRISystemRack/releases/tag/v1.0.1) is bundled unmodified. PRI and its JUCE dependency are distributed under GNU AGPL v3, without warranty. See AGPL-3.0.txt. The adjacent source.zip contains PRI v1.0.1, its notices, build scripts and installer recipe. Extract JUCE.zip (8.0.16-security, revision ea77444750de45e036e0279bb0291144bf8e3688) into external/JUCE in the PRI tree, removing the outer archive folder. Follow the build instructions in PRI's README.md. HaptiDeck communicates with these separate programs through their CLI, settings and standard VST3 hosting.
