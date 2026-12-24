# 许可与署名

[MIT](LICENSE) 适用于 HaptiDeck 自有源代码，包括界面、音频引擎、平台适配和影片制作脚本。第三方内容沿用各自的许可证。商标、第三方模型及宣传素材单独处理。

| 项目 | 用途 | 许可 |
| --- | --- | --- |
| [WaveBird](https://github.com/murphyjt/wavebird/tree/98de7b6503989a53611c5fab0c0710aea46c90a4) | Joy-Con 2 和 Switch 2 Pro 蓝牙传输、按键与震动格式参考 | [MIT，Joshua Murphy](WaveBird-LICENSE.txt) |
| [dr_mp3 / dr_flac](https://github.com/mackron/dr_libs/tree/dfbebc36e7a17a0f9511798c1bd77d96f0e74413) | Windows 本地音乐解码 | [MIT-0](third_party/dr_libs/LICENSE) |
| [Opus](https://opus-codec.org/) | Mac 与 Windows 手柄音频编码 | [BSD 许可与署名](third_party/Opus.txt) |
| [SDL 3.4.22](https://github.com/libsdl-org/SDL/tree/release-3.4.22) | Windows 手柄输入输出 | [zlib](third_party/SDL.txt) |
| [WebView2 SDK 1.0.2903.40](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.2903.40) | Windows 离线界面加载器 | 发布包附 WebView2-LICENSE.txt、WebView2-NOTICE.txt |
| [windows-rs](https://github.com/microsoft/windows-rs) | WinRT 蓝牙接口 | [MIT，Microsoft](third_party/windows-rs.txt) |
| [Shizuku API / Provider 13.1.5](https://github.com/RikkaApps/Shizuku-API) | Android 可选完整混音与蓝牙增强 | [MIT，RikkaW](android/src/main/resources/META-INF/Shizuku-API-LICENSE.txt) |
| [Gradle Wrapper](https://github.com/gradle/gradle/tree/v9.1.0) | Android 构建脚本与封装器 | [Apache 2.0](third_party/Apache-2.0.txt) |
| [PS5 Controller，Taohid Animation](https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6) | 影片与 macOS 配对图。SafaElmali 预处理，HaptiDeck 调整比例、材质、绑定、灯光与动画。见[来源与改动](film/dualsense/SOURCES.md) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |

Nintendo 手柄为独立建模。参考照片与调研链接见[制作记录](film/show/README.md)。产品名称和标识归各自权利人所有。HaptiDeck 是独立项目。

## Windows VST3

[Steinberg VST 3 SDK 3.8.1](https://github.com/steinbergmedia/vst3sdk/tree/v3.8.1_build_84) is used under the MIT license. The Windows bundle includes Steinberg-LICENSE.txt. The separate Pedalboard test host and NumPy are development tools and are not distributed.

## PRI System Rack 1.0.1 (optional Windows installer component)

The offline installer includes the unmodified [official installer](https://github.com/pritezza/PRISystemRack/releases/tag/v1.0.1) as a separate program. The PRI folder includes AGPL-3.0.txt, the PRI source tree and JUCE 8.0.16-security source archive. See [source and rebuild instructions](windows/pri/README.md).
