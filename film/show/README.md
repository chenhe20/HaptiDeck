# HaptiDeck · 0.11.1 宣传片

[新版 20 秒演示与制作记录](../encore/README.md)

[4K 60 fps 成片](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K.mp4) · [无声版](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-4K-Silent.mp4) · [三个 Blender 场景](https://github.com/chenhe20/HaptiDeck/releases/download/v0.11.1/HaptiDeck-Blender.zip)

| 时间 | 手柄动作 | 声音与画面 |
| --- | --- | --- |
| 0–0.30 秒 | 打开播放器 | 播放器与 DualSense 同屏，光标移到播放键 |
| 0.30–1.09 秒 | 开始播放 | 播放器频谱随音乐跳动，灯条亮起，握把向外发出冲击波 |
| 1.09–2.67 秒 | DualSense · △、○ | 三连切片时播放器仍在画面中，随后切入 HaptiDeck 面板，长回声带出同心波纹 |
| 2.67–4.25 秒 | R2 | 按压升调，松开复原 |
| 4.25–5.83 秒 | 触摸板 | 往返搓碟，漩涡反转 |
| 5.83–6.62 秒 | DualSense 双握把 | 左、右、双侧冲击和回弹，光圈沿握把轮廓向外扩散 |
| 6.62–8.20 秒 | L3 与倾斜 | 倾斜加深混响 |
| 8.20–12.93 秒 | Joy-Con · ↑、A | 左右握把独立回弹，升八度、长回声 |
| 12.93–17.67 秒 | Switch Pro · R、右摇杆 | 四分之一拍循环、低通扫频与释放 |
| 17.67–20 秒 | 片尾 | 平台图标和手柄名称，仓库地址取自项目 README |

开场的通用播放器从第一帧开始显示，横版保留约 1.48 秒，竖版保留约 1.68 秒。原创配乐为 152 BPM、48 kHz 立体声。Swift 写入模拟输入，调用应用的混音引擎、触感分析和灯效算法。每拍的实际低频和瞬态强度驱动波纹位移及回弹。波形和按键序列来自 Mac 面板，灯条辉光根据可见的发光区域合成。握把特写按两拍编排四次冲击，分析出的左右震动强度调节冲击幅度。光圈、残影及放大的位移为影片特效。

![Switch Pro 片段](../../docs/switch-pro.jpg)

## 动画工程

| 场景 | 60 fps 帧区间 | 可编辑动作 |
| --- | --- | --- |
| DualSense | 0–473 | 面键、扳机、摇杆、机身倾斜、灯条 |
| Joy-Con | 474–757 | 独立惯性与回弹、左右按键 |
| Switch-Pro | 758–1099 | 肩键下压、右摇杆倾斜、姿态回正 |

成片在上表的动画帧之前增加 18 帧播放器开场，第 1038 帧开始淡入品牌与开源地址，最后 132 帧完整展示片尾。Blender 工程保存模型和动画曲线，成片的材质与光照由 studio.metal 计算，界面、频谱与漩涡由 vortex.metal 合成。check.py 重新打开场景，比对导出的姿态数据。原版短片和工程保留在 v0.10.1 的发布附件中。

## 模型与参考

- **PS5 Controller** by [Taohid Animation](https://sketchfab.com/taohidanimation), [Sketchfab original](https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Mesh preparation by [SafaElmali](https://github.com/SafaElmali/dualsense-studio/blob/77ad9437c85b0c8990b6a66b167a5f56332757a2/controller/ATTRIBUTION.md). HaptiDeck (formerly Undertone) adapted the proportions, materials and rig, added details, relit and reframed the scene. [原版建模记录](../dualsense/SOURCES.md)
- Switch Pro 和 Joy-Con L/R 由 nintendo.py 生成外壳、摇杆、按键、肩键、导轨、材质和灯组。建模参照 [Pocket Gamer 的 Pro 正面照片](https://www.pocketgamer.com/hardware-reviews/nintendo-switch-pro-controller-review-how-does-it-hold-up-against-the-joy-cons-o/)、[Joy-Con 实拍](https://www.ebay.com/itm/204881257130)及[正面产品图](https://www.walmart.com/ip/NINTENDO-Joy-Con-R-Joy-Con-gamepad-Left-gamepad-wireless-blue-red-for-Nintendo-Switch/963931758)。图片仅用于观察比例和表面。独立制作，Switch Pro 按[任天堂公布的外形尺寸](https://www.nintendo.com/hk/hardware/switch/accessories/procon.html)重建，宽 152、高 106、厚 60 毫米。正面投影按照片轮廓拟合，侧面曲率为近似值。

Switch Pro 的 R 键、右摇杆和壳体独立绑定。Blender 和 Metal 使用相同的长焦投影，镜头距中心 34 个模型单位，触点标记和机身使用相同的投影参数。

## 在 Mac 上重建

需要 Blender 5.3、Swift、Metal、Opus、ffmpeg、Python 3、NumPy、Pillow 和系统字体。将 v0.10.0 的 Undertone-DualSense.blend 放至 .build/ds，或依照原版建模记录生成。使用登录的桌面会话，在仓库根目录执行。

```sh
mkdir -p .build/show
blender -b .build/ds/Undertone-DualSense.blend --python-exit-code 1 -P film/show/dual.py
for kind in joy pro; do
  SAMPLES=22 blender -b --factory-startup --python-exit-code 1 -P film/show/nintendo.py -- "$kind"
done
python3 film/show/track.py
bash film/show/panels.sh
bash film/motion/rig.sh
python3 film/show/assets.py
bash film/show/movie.sh 105 461 627 940 1150
bash film/show/movie.sh
```

默认输出位于 .build/show/HaptiDeck-4K.mp4。带帧号运行只导出预览图。UI 纹理按当前系统字体和尺寸生成，面板尺寸变化后须同步调整 assets.py 和 vortex.metal。


横版为 3840 × 2160。运行 `PORTRAIT=1 bash film/show/movie.sh` 导出竖屏版，手柄、频谱和面板分别排版。两种比例都会另存无声版。

若使用自备音频，在生成面板前将配乐命令替换为 `python3 film/show/track.py --audio "input.wav" --start 0`。起点为秒，需留足 20 秒。按键编排以 152 BPM 的强拍起点为准。可用 `MIX_LEVEL=0.21 bash film/show/panels.sh` 调低效果深度，随后重新生成三套动画和视频。
