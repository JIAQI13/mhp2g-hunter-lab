# 沙漠佣兵：从静态雕塑到可玩角色

在训练场按 `Esc` →「猎人模型」→「沙漠佣兵」。也可以在仓库根目录运行：

```sh
bash Play.command -- --avatar=mercenary
```

不需要下载原包、运行 Python 或安装插件。默认仍是 `auto`；本次换装不写入设置。
要看金属原剑，取消勾选「软胶大剑（关闭用原剑）」。两种武器都沿用游戏的挂点。

## 来源与修改

原始下载包 `license.txt` 的署名：

This work is based on "Desert Mercenary Woman - Image to STL" (https://sketchfab.com/3d-models/desert-mercenary-woman-image-to-stl-52ebd30caf494c36abfb0275476802de) by Wen Eriksen (https://sketchfab.com/weneriksen) licensed under CC-BY-4.0 (http://creativecommons.org/licenses/by/4.0/)

本仓库的 `godot-hunter-lab/assets/desert_mercenary.glb` 是修改版。改动包括移除原来一体的长剑、
补口、减面、重塑静止姿势、调整长发、鞋底和握拳、绑定骨骼及重算法线。三张 2048 × 2048 的
底色、法线和金属度/粗糙度贴图随 GLB 内嵌。作者、来源、许可和修改说明也写入 `asset.extras`。

原包虽名为 Image to STL，实际使用的是包内 `scene.gltf`、`scene.bin` 和 PNG。
原始 glTF 有 9 个网格分块、552,683 个顶点、956,560 个三角形，没有皮肤、骨骼动画或能单独卸下的剑。
直接挂到玩家节点只会移动整座雕塑。

## 离线构建

只有重新制作角色时才需要原始 glTF ZIP 和 Python 3 标准库。以下命令生成临时文件，不覆盖仓库中的模型：

```sh
out="$(mktemp -d)"
python3 tools/build_mercenary.py "$HOME/Downloads/desert_mercenary_woman_-_image_to_stl.zip" --out "$out/mercenary.glb"
cmp "$out/mercenary.glb" godot-hunter-lab/assets/desert_mercenary.glb
```

- 输入 ZIP SHA-256：`ef9eb1421ceefdb6d9195250472b9232aba4e48c33fe551290b6b59020f2fcad`。
- 输出 GLB SHA-256：`0d3a28ff5d1517401502ea3592ad541a245ad83aece7befd63ad5da291823b8e`。
  两次本机构建逐字节一致。输出 14,784,588 字节、83,375 个含 UV 接缝的顶点、115,282 个三角形。

此工具专为这一份雕塑标定，不能当通用自动绑骨工具使用。

1. `tools/build_mercenary.py:15` 校验 `scene.bin` 的 SHA-256，确认四套 UV 相同后合并分块。
2. `tools/mercenary_cut.py:12,55,90` 从剑尖沿连通边找剑身，在原坐标 Y=0.0471 处截断，检查切口只有一个闭环并补 55 个三角形。此时剩余 911,202 个三角形。
3. `tools/build_mercenary.py:44,124,175,201,217,240` 在同一网格单元内仅合并连通边，单独保留 UV 岛；将错步、屈肘的造型拟合到面向 +Z 的 22 关节 A 姿势，收拢背后长发并弯曲左手。
4. `tools/build_mercenary.py:259,286,337,371` 按连通区域和身体标记分配权重，平滑六轮，每顶点最多保留四个关节，归一化后写入蒙皮、逆绑定矩阵、法线与材质。

## 游戏接入

以下路径相对 `godot-hunter-lab/`。`scripts/main.gd:114,411,705` 提供启动参数、当前模型提示和菜单切换。
`scripts/anime_avatar.gd:67,126` 通过 `GLTFDocument` 读取原始 GLB；`.glb.import` 使用 `keep`，
不依赖预先生成的场景文件。`--builtin-avatar` 禁用用户个人模型，不屏蔽内置佣兵。佣兵资源缺失时回到动漫预览。

`scripts/anime_avatar.gd:181,205` 复用[原有重定向](anime_avatar.md)：游戏继续求值 21 骨源动作，
新身体使用 `Skeleton3D` 和 22 关节蒙皮。源动作提供掌心、脚踝和躯干姿势，武器仍使用原有背挂、右手拔刀和左手接握。
换装不改变角色控制器、攻击窗口、位移或伤害。

## Godot 4.8 验收

在开发机上串行运行。`--builtin-avatar` 用来排除个人 GLB 的影响。带画面复测可将第二条 Godot 命令的
`--headless` 改为 `--resolution 1366x768`，在用户参数末尾追加 `--capture`，只读引擎视口。

```sh
runner="$HOME/.hermes/cache/scratch/gs-audit/run_godot.py"
out="$(mktemp -d)"
python3 "$runner" --headless -s res://tests/test_mercenary.gd -- --builtin-avatar --results-path "$out"
jq -e '.failures == [] and .actual_mode == "mercenary" and .sweeps.mercenary.frames == 2015' "$out/mercenary_results.json"
python3 "$runner" --headless -s res://tests/test_training.gd -- --builtin-avatar --avatar=mercenary --results-path "$out"
jq -e '.failures == [] and .checks > 0' "$out/training_results.json"
```

| 验收 | 实测 |
| --- | --- |
| `tests/test_mercenary.gd:34,78` | 248 项通过。验证实际加载的有贴图蒙皮、权重、受击闪光及清除、切回旧外观。待机 `1:0` 左右鞋底最低点为 −0.006 和 −0.194 mm。 |
| `tests/test_avatar_retarget.gd:198,230` | 27 条大剑主轨加拔刀、收刀，共 29 条、2,015 个整数帧，含末帧。双掌、双踝及拔收刀交接锚点最大偏差 0.00003627 cm，位于 `1424:60` 左掌。 |
| `tests/test_training.gd:69,88,136` | 内置默认启动 38 项、指定佣兵 37 项、带画面指定佣兵 43 项通过。包含切换、重置、拔刀、满蓄命中 143，训练靶 HP 从 500 降至 357。 |
| 全量 headless 回归 | 35 个套件逐份解析 JSON，均为 `failures == []`。其中 34 个合计 475,677 项，另 `hunt_full_round` 的 `success == true`。 |

另通过 Godot 视口抽查 12 张不同角度与姿势，包括背剑、拔刀换手、蓄力、横扫、上撩、翻滚与跑步。
**锚点误差不等于网格误差**：待机时掌心到最近手部主权重顶点为左 1.72 cm、右 1.25 cm。
右拳保留一小段与手指融合的握柄，没有独立指骨、表情或动态抓握。裙摆和长发靠蒙皮跟随，
没有独立布料碰撞；大幅动作仍可能拉伸或穿插，待机鞋底测量也不保证所有动作均不穿地。
