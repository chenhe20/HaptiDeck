# Undertone · 用手柄玩音乐

[4K 60 fps 成片](https://github.com/chenhe20/undertone/releases/download/v0.10.1/Undertone-4K.mp4) · [三个 Blender 场景](https://github.com/chenhe20/undertone/releases/download/v0.10.1/Undertone-Blender.zip)

| 时间 | 手柄动作 | 声音与画面 |
| --- | --- | --- |
| 0–6.67 秒 | Joy-Con 左右独立震动 | 808 在左右声道交替，握把位移和扩散环由两路触感峰值驱动 |
| 6.67–10 秒 | DualSense 触摸板 | 往返滑动改变播放速度和方向，漩涡随之反转 |
| 10–13.33 秒 | Switch Pro 按住 R | 四分之一拍循环，光线切成重复片段 |
| 13.33–16.67 秒 | 右摇杆下拉 | 低通截止频率降至约 132 Hz，漩涡收紧 |
| 16.67–20 秒 | 松开摇杆 | 高频恢复、片尾 |

原创音轨 144 BPM、48 kHz 立体声，AAC 编码前降低 3 dB，给峰值留出余量。Swift 按时间写入模拟手柄输入，调用应用的 C++ 混音和触感引擎，输出同一时基的音乐、参数与波形。界面来自 Mac SwiftUI 面板。固定机位，Blender Cycles 渲染手柄和摇杆、肩键行程，Metal 按帧合成。漩涡、光圈及夸大的震动位移为影片特效。实体手柄的响应和蓝牙延迟需另测。

## 模型与参考

- **PS5 Controller** by [Taohid Animation](https://sketchfab.com/taohidanimation), [Sketchfab original](https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Mesh preparation by [SafaElmali](https://github.com/SafaElmali/dualsense-studio/blob/77ad9437c85b0c8990b6a66b167a5f56332757a2/controller/ATTRIBUTION.md). Undertone adapted the proportions, materials and rig, added details, relit and reframed the scene. [原版建模记录](../dualsense/SOURCES.md)
- Switch Pro 和 Joy-Con L/R 由 nintendo.py 生成外壳、摇杆、按键、肩键、导轨、材质和灯组。建模参照 [Pocket Gamer 的 Pro 正面照片](https://www.pocketgamer.com/hardware-reviews/nintendo-switch-pro-controller-review-how-does-it-hold-up-against-the-joy-cons-o/)、[Joy-Con 实拍](https://www.ebay.com/itm/204881257130)及[正面产品图](https://www.walmart.com/ip/NINTENDO-Joy-Con-R-Joy-Con-gamepad-Left-gamepad-wireless-blue-red-for-Nintendo-Switch/963931758)。图片仅用于观察比例和表面。独立制作，模型尺寸为目测近似。

## 在 Mac 上重建

需要 Blender 5.3、Swift、Metal、Opus、ffmpeg、fontconfig、Python 3、NumPy、Pillow 和系统字体。将 v0.10.0 的 Undertone-DualSense.blend 放至 .build/ds，或依照原版建模记录生成。使用登录的桌面会话，在仓库根目录执行。

```sh
mkdir -p .build/show
blender -b .build/ds/Undertone-DualSense.blend --python-exit-code 1 -P film/show/dual.py
for kind in joy pro; do
  SAMPLES=22 blender -b --factory-startup --python-exit-code 1 -P film/show/nintendo.py -- "$kind"
done
python3 film/show/track.py
bash film/show/panels.sh
python3 film/show/assets.py
bash film/show/movie.sh 105 461 627 940 1150
bash film/show/movie.sh
```

输出位于 .build/show/Undertone-4K.mp4。带帧号运行只导出预览图。UI 纹理按当前系统字体和尺寸生成，面板尺寸变化后须同步调整 assets.py 和 vortex.metal。
