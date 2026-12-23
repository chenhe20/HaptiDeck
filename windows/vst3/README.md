# HaptiDeck VST3 · Windows x64 · 0.12.0.39

此插件用于已有 VST3 宿主。插件和预览应用均未签名。它不安装驱动、不改默认设备，也不修改音频保护。只处理宿主交给插件的音频，无法单独接管 Spotify 桌面版等外部声音。

## 连接

1. 打开 HaptiDeck 39 至 41，选择系统声音，打开 DJ 互动和需要的按键功能。退出独奏、试奏或本地文件模式。
2. 在已安装并配置好的宿主里，添加包含 HaptiDeck.vst3 的父文件夹，扫描并将一个 HaptiDeck 实例插入需要处理的轨道或输出。安装包默认放在 %LOCALAPPDATA%\Programs\HaptiDeck\VST3 下。保留完整的 .vst3 文件夹。直接加载二进制的宿主可选择其中 Contents\x86_64-win\HaptiDeck.vst3。
3. 播放宿主里的音频。HaptiDeck 面板出现 “HaptiDeck VST3” 表示收到处理回调，此时按键控制这条音频。切换宿主的 Bypass 可对比原声。宿主停止音频回调后面板会断开。一次只使用一个激活的插件实例，同一 Windows 登录会话内使用。
4. 在宿主卸载插件或退出后再更新 HaptiDeck。完整安装包可在授权后重启专用 PRI 机架。

PRI System Rack 的插件栏支持 x64 VST3。其[上游说明](https://github.com/pritezza/PRISystemRack/blob/c0e7c93672f95567c2ee8123770974ac1eb3a125/README.md)写明，安装会降低 Windows 音频保护，启用输出会暂时移除该设备原有的音效。独立插件压缩包不含 PRI。Windows 41 离线安装包另附可选的 PRI 1.0.1，详见安装目录中的 PRI/README.md。

## 工作范围

- 32 位浮点音频，16–192 kHz，支持单声道和带前置左右的 2–8 声道。多声道只处理前置左右，其余声道直通。64 位宿主和 64 位浮点音频是两项不同能力。
- 插件在宿主回调内使用相同算法改写样本。与控制面板间传递按键、体感与分析结果，不传音频样本。控制超时约 160 毫秒，恢复原声。若已有活跃的 HaptiDeck 原生 APO，控制面板优先驱动原生效果。
- 已用 Steinberg SDK 3.8.1 验证完整目录包，独立的 Pedalboard 0.9.26 宿主直接加载包内 x64 模块。测试使用模拟手柄数据与合成音频，未改变系统输出。
- 此功能不解决系统宿主的发布签名。PRI 方案已在一台 Windows 11 电脑完成系统声音测试。

## 构建

在仓库根目录用 PowerShell 7 执行 windows/build-preview.ps1，使用 Windows x64 的 MSVC、Git、Rust 和 Python 3.12。插件构建脚本固定 Steinberg SDK 的提交。验证器与测试宿主只在开发环境运行，无需在用户机器上安装。插件遵循随包的 LICENSE 与 Steinberg-LICENSE.txt。
