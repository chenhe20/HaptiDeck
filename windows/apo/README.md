# HaptiDeck Windows 系统音效开发包 31

目标是 Windows 11 x64 的共享音频输出。此包未签名，未通过 HLK 或硬件认证。请勿安装其中的 INF、CAT、DLL。普通应用安装器不含此组件，安装现有应用不会接管 Spotify。未改变播放器音量、系统默认输出、路由或音频保护。

## 音频与设备

同一份 HaptiDeckAPO.dll 复用 Sources/Remix.hpp。输出端音效在混音后处理音频，手柄数据由应用按当前输出端点发送，音频样本留在宿主内。控制超时后释放效果。支持 16–192 kHz 的 32 位浮点，1–8 声道。单声道复制到左右再合并。超过两声道时要求声道掩码包含前置左右，只改这两个声道，其他声道原样保留。独占和 ASIO 等绕过共享引擎的路径不在范围内。

下表均为开发候选。只读识别成功和 INF 工具检查通过，仍需签名后的真机验证。

| 配置 | 已读取的驱动和输出 | 共存方案及待测风险 |
| --- | --- | --- |
| UR22C | Yamaha 2.1.9.0，Music、Voice、DAW | 分别关联三个实测 Wave172f0048000x 接口。换采样率、USB 模式后需复查引用名 |
| V9Pro | MCHOSE USB 10.0.26100.8972，GLOBAL 扬声器 | 只给扬声器引脚增加 FX，不写微软保留的 MSFX。需验证系统原有增强仍生效、麦克风未受影响 |
| AMDDisplay | AMD 10.0.1.41，e2DPOut2Topo | 沿用 FX 第 0 项，保留已有 SFX、MFX 和关联。其他显示接口待核实 |
| Realtek897 | Realtek 6.0.9273.1，SingleLineOutTopo | 已有厂商 EFX。实验复合列表先列原 CLSID，再列 HaptiDeck。验证加载顺序、无重复和驱动更新前禁止发布 |

## 另一台电脑怎样扩展

1. 在目标系统运行 lab 里的 outputs.exe。它只枚举活动播放端，读取共享格式、拓扑、PnP 硬件型号、驱动版本和 FX 配置，不播放、录制或上传音频。在 PowerShell 7 中运行 lab/inventory.ps1 可查看 LabCandidate。Review 表示没有吻合的候选，无法查询的端点会单独报告。蓝牙需要连接并启用播放，配对记录不能证明兼容性。
2. 对新硬件手工审查实际接口、引脚、效果位置和原厂增强，补充 profiles.json。每个硬件系列保持稳定且归属本组织的 ExtensionId。只在开发阶段由 profiles.ps1 和 extension.inf.in 生成独立扩展。不要对所有音频设备通配，也不要在客户机修改已签的 INF。现有 Windows PnP 匹配只约束硬件 ID 和系统版本，驱动版本与效果冲突检查仅属于诊断工具，尚未接入安装器。
3. 使用全新系统和既有 OEM 驱动环境验证，覆盖默认设备切换、外接重连、休眠、用户切换、更新、退出与卸载。核实已有增强、输入、音量、路由和音频保护均未改变。对比实际物理输出与参考，验证按键处理无叠加及空闲直通。还要验证系统音频服务与应用的跨会话控制页、实时线程约束和访问权限。
4. 每个发布目标通过测试后，再将对应微软签名的原始驱动包加入安装器的支持列表。未知或冲突设备保持原声。当前没有通用安装保证。

## 复现本地检查

从仓库根运行 windows/build-preview.ps1，再执行以下 PowerShell 命令。开发环境使用 WDK 10.0.26100 的 c 目录。

~~~powershell
./windows/apo/inventory.ps1 -Probe ./.build/outputs.exe
./windows/apo/test-profiles.ps1
./windows/apo/package-dev.ps1 -WdkRoot ./.build/tools/wdk/c
~~~

构建运行独立宿主 apo-check.exe，不注册 DLL。七档采样率、五种声道布局和两种缓冲方式合计 70 组测试，另检查非法格式、静音、控制超时和帧长度。44.1、48、96 kHz 每档进行 2,000 块跨进程模拟手柄测试，覆盖 19 个按键和扳机、滑动、滤波、混响、回声、手腕和 Joy-Con。设备测试覆盖 6 个正例与 54 个拒绝条件。InfVerif /h、/w 与 Inf2Cat 只检查打包，生成的 CAT 仍未签名。

## 走正式签名流程

1. 用发布组织的 Microsoft Entra 全局管理员账号[注册 Windows Hardware Developer Program](https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/hardware-program-register)。准备可代表组织签约的联系人及有效 EV 代码签名证书。依后台要求签署验证文件和协议。不要将私钥或令牌密码交给他人。
2. [微软证书要求](https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/code-signing-reqs)要求提交时账户关联有效 EV。具体提交文件可以使用该账户已登记的合规签名证书，使用 SHA-256。EV 用于验证发布主体，不能单独证明 APO 获准在受保护宿主中加载。
3. 在隔离的[Windows HLK 测试环境](https://learn.microsoft.com/en-us/windows-hardware/test/hlk/)中为目标系统、硬件和音效运行适用的完整播放列表。按项目和提交规则组合测试日志及驱动，生成并签署 .hlkx。此处的开发 ZIP 不能直接当成 .hlkx。微软的[签名方式说明](https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/driver-signing-offerings)将 Attestation 列为测试场景，零售发布按 WHCP 走。
4. 在 Partner Center 的 Hardware 区域[新建硬件提交](https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/hardware-certification-submissions)，选择目标系统，上传签署的 .hlkx。审核通过后下载微软返回的包。按[扩展 INF 发布要求](https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/submit-dashboard-extension-inf-files)管理 ExtensionId 和发布范围。
5. 从源码运行 verify-returned.ps1，传入 PackageRoot、Profile 和 Windows SDK 的 SignTool 路径。将官方返回文件原样放在 effect 和对应配置名目录中。脚本核对 INF、CAT 发布者和文件归属，异常时停止。这一步不能替代后台认证状态、受保护音频加载或跨电脑测试。签名后不要再修改任何包内文件。

参考 [APO 实现](https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects)、[设备扩展匹配](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/using-an-extension-inf-file)、[多端点效果共存](https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/pkey-compositefx-endpointeffectclsid)。
