# HaptiDeck · Pulse

**20 秒 · 60 fps**　[4K 横版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-Pulse-4K.mp4) · [竖屏版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.13.0/HaptiDeck-Pulse-9x16.mp4)

| 时间 | 画面与操作 |
| --- | --- |
| 0–5.03 秒 | 点播放，DualSense 灯条与两侧握把响应低音。触摸板搓碟、扳机升调、三连切片。 |
| 5.03–9.77 秒 | 左右 Joy-Con 依次挥动。两次向外翻腕，分别慢收和快收。 |
| 9.77–12.93 秒 | Switch Pro 肩键循环，左摇杆滑音。 |
| 12.93–15.70 秒 | ZL 左侧短震，加入 ZR 双侧蓄力，松开回弹。 |
| 15.70–20 秒 | 装入握把的 Joy-Con 接续滤波，切回 DualSense 和平台标识。 |

演示基于 Mac 源码版。影片用编排的输入驱动应用混音器和 SwiftUI 波形。双侧光环读取同一套握把触感算法，机身位移和粒子为放大的动画效果。配乐由 Sound 生成，DJ 操作只处理这条音轨。[模型署名与许可](../show/README.md#模型与参考)

<details>
<summary>重建 Pulse</summary>

准备 [DualSense 场景](../show/README.md#在-mac-上重建) 和一段可使用的 20 秒音频。播放器在 0.30 秒开始播放，动作按 152 BPM 编排。音频文件自带开场，影片从第 18 帧起处理音乐。以下命令从仓库根目录执行。

```sh
mkdir -p .build/show
blender -b .build/ds/Undertone-DualSense.blend --python-exit-code 1 -P film/show/dual.py
for model in joy pro; do
  GRIP=1 RIG_ONLY=1 blender -b --factory-startup --python-exit-code 1 -P film/show/nintendo.py -- "$model"
done
bash film/encore/pulse.sh prepare input.wav
bash film/encore/pulse.sh rig
bash film/encore/pulse.sh preview
PORTRAIT=1 bash film/encore/pulse.sh preview
bash film/encore/pulse.sh render
```

成片在 `.build/pulse/`。横版 3840 × 2160，竖版 1080 × 1920。两版共用同一条 48 kHz 立体声音轨。

</details>

## Encore · 15 秒

15 秒，60 fps。保留 [20 秒版](../show/README.md) 和默认构建入口。新剪辑单独写入 `.build/encore/`。

| 时间 | 画面与声音 |
| --- | --- |
| 0–1.09 s | 播放器启动，静止的灯条点亮，低音驱动左右握把和粒子 |
| 1.09–2.27 s | 触摸板来回搓碟，触点位置和回放速度取自同一条运动曲线 |
| 2.27–5.03 s | 原声恢复，握把回弹，三连切片和 R2 升调 |
| 5.03–8.20 s | Joy-Con 左底鼓、右边击、合击与接力切片 |
| 8.20–11.35 s | Switch Pro 肩键循环和右摇杆低通 |
| 11.35–15 s | 三款手柄切换，DualSense 重现开场双击，片尾回声 |

Swift 将编排的触控、按键和体感击打事件送入应用的混音器、JoyDrums 和触感分析器。界面取自 SwiftUI 面板，播放控件、触摸板上的波形、粒子和光圈为演示动画。模型及许可见 [来源记录](../show/README.md#模型与参考)。

按 20 秒版文档生成三个 Blender 场景后，在仓库根目录执行以下命令。默认生成原创配乐。也可向 prepare.sh 传入 20 秒 48 kHz 立体声 f32le 的本地音轨，开头对齐 152 BPM 的第一拍。脚本只改动音轨副本。

```sh
bash film/encore/prepare.sh
bash film/encore/render.sh
python3 film/encore/verify.py
```

输出为 `HaptiDeck-Encore-9x16.mp4` 和 `HaptiDeck-Encore-4K.mp4`。只改着色器时可用 `SKIP_RIG=1 bash film/encore/render.sh`。

## Chorus · 20 秒

保留 Encore 开头的播放器与体感鼓演示，后半段回到原版 20 秒音轨，完整保留最后五秒。在两个版本都用同一份输入音频和混音增益生成面板后，运行 `bash film/encore/chorus.sh .build/show`。参数指向原版的输出目录。脚本会检查拼接处的音频采样是否一致。

横屏与竖屏分别写入 `.build/chorus/HaptiDeck-Chorus-4K.mp4` 和 `.build/chorus/HaptiDeck-Chorus-9x16.mp4`。

## Variation · 20 秒

在 Chorus 生成后执行 `bash film/encore/variation.sh`。原版保留在 `.build/chorus/`，新片写入 `.build/variation/HaptiDeck-Variation-9x16.mp4` 和 `.build/variation/HaptiDeck-Variation-4K.mp4`。

R 键只循环一次。Joy-Con 方向键上、右依次升八度和五度。Switch Pro 再出场时左摇杆上推、回拉，随后右摇杆下压做低通。两段新演奏由应用混音器处理，Blender 和光场使用同一组摇杆坐标。第 14.6 秒起沿用 Chorus 音频母带。

## Groove · 20 秒

在 Chorus 生成后执行 `bash film/encore/groove.sh`，横竖成片位于 `.build/groove/`。设置 `PREVIEW=1` 可只输出六个检查帧。

- 0–5.03 秒，播放器起拍后展示双握把震动。短搓碟保留 61% 原曲直通信号，扳机升调在下一乐句前收尾。
- 5.03–9.77 秒，Joy-Con 底鼓与边击交替，随后双手合击，句尾回声。
- 9.77–16.88 秒，Switch Pro 的 R 循环持续 12 帧，左杆滑音在副歌落拍前收尾，留出一小节原声，再接右杆低通。
- 16.88–20 秒，回到 DualSense 握把冲击，片尾完整停留约 2.17 秒。

## Punch · 20 秒

在 Chorus 生成后执行 `PUNCH=1 bash film/encore/groove.sh`，横竖成片写入 `.build/punch/`。加 `PREVIEW=1` 可输出八个检查帧。只修改 Metal 着色器时可用 `SKIP_RIG=1` 重用该版本的动作、面板和音轨。

| 成片时间 | 操作 | 反馈 |
| --- | --- | --- |
| 4.32–4.70 秒 | DualSense △ | 以六分之一拍为单位重复切片，声场收成三角形 |
| 8.98–9.67 秒 | Joy-Con A | 每四分之三拍回声一次，光环从 A 键扩散 |
| 11.05–11.45 秒 | Switch Pro R | 四分之一拍循环四次，松开恢复原曲 |

波形上的高亮和手柄光环从实际按下帧开始计时。第 14.6 秒起沿用 Groove 的音频。

## Grip · 20 秒

运行 `GRIP=1 bash film/encore/groove.sh` 生成 `.build/grip/HaptiDeck-Grip-9x16.mp4` 与 `.build/grip/HaptiDeck-Grip-4K.mp4`。加 `PREVIEW=1` 检查切换前后的八帧。

15.70–16.88 秒，Joy-Con 装入握把，右摇杆接续 Switch Pro 的低通动作。红蓝手柄与握把共用一个运动轴，右摇杆的倾角和光圈位置由低通参数与模型坐标驱动。第 1013 帧（从 0 开始）切回 DualSense。音乐、总时长和片尾沿用 Punch。

## Field · 20 秒 · 底部设置入口

在 Chorus 生成后执行 `FIELD=1 bash film/encore/groove.sh`。新版写入 `.build/footer/HaptiDeck-Footer-9x16.mp4` 和 `.build/footer/HaptiDeck-Footer-4K.mp4`，保留 Grip 和旧 Field 成片。应用图标与名称在视频顶部居中，进入片尾时淡出。加 `PREVIEW=1` 可只渲染检查帧。

5.03–9.77 秒，Joy-Con 敲击三次后，两次向外翻转。7.63 秒慢收，回声随波纹散开。8.93 秒快收，重拍伴随双柄回弹。转角曲线同时驱动 Blender 模型和模拟的双手加速度输入，应用混音器处理声音，面板和光效读取同一次识别的声场宽度与回收速度。其余镜头沿用 Grip 的编排。

## Variety · 20 秒

准备好 Chorus 的音轨和模型后，运行 `VARIETY=1 bash film/encore/groove.sh`。横竖屏输出到 `.build/variety/`。`RUSH=1` 保留相同操作密度的上一版。

DualSense 在搓碟和扳机之间插入方向键升八度。Joy-Con 右手边击后接方向键升五度，快收声场后用 A 加回声。Switch Pro 用 Y 搓碟、按右摇杆加短回声，再把低通扫频交给握把上的 Joy-Con。制作脚本不含外部歌曲。
