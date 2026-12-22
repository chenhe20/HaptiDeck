# Undertone · DualSense study

**PS5 Controller** by [Taohid Animation](https://sketchfab.com/taohidanimation) · [original model](https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6) · [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).

Mesh preparation by [SafaElmali / dualsense-studio](https://github.com/SafaElmali/dualsense-studio/blob/77ad9437c85b0c8990b6a66b167a5f56332757a2/controller/ATTRIBUTION.md) separated parts, named controls and baked transforms. The original mesh is distributed under CC BY 4.0. This study adapts its proportions, recreates material surfaces, adds curved key transfers and seating rings, rigs sticks, key travel and hinged triggers, and adds original lighting, cameras and animation. The source credit and license link accompany the Blender file and film. This is an independent visualization. No Sony endorsement or official CAD data.

## 照片与拟合

- [实物正面](https://www.ebay.com.my/itm/116151956744)用于提取 14 个按键和摇杆中心以及四条投影边界。以宽 1100 像素的参照图为坐标系，拟合透视、取景、旋转、握把横向收放和纵向比例。误差是拟合用点的像素残差，不能推断实物尺寸公差。
- [肩键斜视](https://www.pawnamerica.com/Product/Sony_PlayStation_5_DualSense_CFI_ZCT1W_Adaptive_Trigger_Wireless_Controller_1328_23422041328)和[顶部实物](https://www.pawnamerica.com/Product/Sony_PS5_Blu-ray_Edition_CFI_1115A_825GB_4K_Game_Console_24523032031)用于目视核对扳机轮廓和高光。照片不作为贴图或片中素材。
- 模型对应标准白色 DualSense。相机、材质和控制器按键动画在 Blender 中可编辑。影片后期沿用 Undertone 的原创音乐和图形。宣传片里的透视及光线为演示效果，未模拟零件内部精确尺寸。

## 重建

在仓库根目录运行。需要原版短片所列工具。新旧渲染目录分开。渲染脚本跳过已有帧，修改材质或相机后请另存旧帧。

```sh
mkdir -p .build/ds
curl -fLsS https://raw.githubusercontent.com/SafaElmali/dualsense-studio/77ad9437c85b0c8990b6a66b167a5f56332757a2/controller/dualsense.glb -o .build/ds/a.glb
echo 'e55e172f3a6704769818954970fda2d29038a31f85ba7358a36d0549df4f9d30  .build/ds/a.glb' | shasum -a 256 -c -
python3 film/score.py
blender -b --factory-startup -P film/dualsense/studio.py -- save
blender -b --factory-startup -P film/dualsense/studio.py -- 40 420
python3 film/cut.py --dualsense
```
