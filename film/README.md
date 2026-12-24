# Undertone · 初版短片

[新版 20 秒演示与制作记录](encore/README.md)

[成片](https://github.com/chenhe20/HaptiDeck/releases/download/v0.9.0/Undertone.mp4) · [可编辑 Blender 工程](https://github.com/chenhe20/HaptiDeck/releases/download/v0.9.0/Undertone.blend)

参考 [OpenAI Voyager 的 GPT-Ada 影片](https://openai.com/index/voyager/) 中浅色网格、工程线稿与机械特写的切换。手柄为原创概念模型，内部线圈示意触感原理。没有使用参考片的画面、模型或音轨。

| 帧序号，从 0 起 | 画面 |
| --- | --- |
| 0–39 | 程序生成的等高线波形 |
| 40–139 | 线稿转实物、摇杆滑音 |
| 140–229 | 马达分解、扳机回弹 |
| 230–309 | 面键切片、RGB 节奏 |
| 310–339 | 波形与标题 |
| 340–419 | 手柄和 Mac 界面。截图上按配乐数据重新绘制动态波形 |
| 420–479 | 标识和平台 |

Blender 文件存放 3D 资产、材质、摄影机和关键帧。图形章节、字幕、界面和音轨由合成脚本添加。Blender 时间轴比表中序号大 1。音乐为 48 kHz 双声道原创合成，144 BPM，24 fps 每拍 10 帧。

### 重建

在 macOS 仓库根目录执行，需要 Blender 5.3、Python 3、NumPy、Pillow、FFmpeg 和系统 Helvetica Neue、SF Mono 字体。脚本会跳过已存在的渲染帧，改动镜头后需将旧的 .build/film 移走。

```sh
python3 film/score.py
blender -b --factory-startup -P film/studio.py -- save
blender -b --factory-startup -P film/studio.py -- 40 420
python3 film/cut.py
```

输出位于 .build/film。score.py 同时生成应用内试听素材 media/Beat.wav。
