# 动漫剑士与 Humanoit 本地模型换装

## 当前启动效果

主场景默认 `auto`。本机有 `~/Documents/games/character/humanoit-portrait.glb`，
没有 `anime.glb`，所以现在显示 **Humanoit 程序化 Anime 脸 + Godot 自制浅金发髻和玉绿剑士装**。
这不是完整 Anime 预设，也没有更换现有武器、动作数据、控制器或伤害判定。

按 Esc 打开动作库，在「猎人模型」旁选择：

| 菜单 | `avatar_mode` | 行为 |
| --- | --- | --- |
| 自动（GLB 优先） | `auto` | 先找本地全身 GLB，找不到兼容模型就进动漫预览 |
| 动漫预览 | `preview` | Godot 自制浅金发和剑士装；有本机肖像时挂载肖像，否则使用原生动漫脸 |
| 雪山装 | `original` | 恢复原有的六个身体部件 |
| 沙漠佣兵 | `mercenary` | 加载仓库自带的[佣兵蒙皮模型](desert_mercenary.md)，失败则回到动漫预览 |

悬停下拉框可查看实际加载结果。取消「猎人模型」可看源骨架，武器选择与换装独立。
Inspector 可改 `avatar_mode`、`avatar_glb_path`；启动参数 `--avatar-glb=` 优先于 Inspector 路径。
从仓库根目录运行 `bash Play.command -- --builtin-avatar` 可跳过全身 GLB 与本地肖像，复现仅靠仓库资源的外观。
菜单只改本次运行。也可用 `--avatar=mercenary` 等参数指定表中模式；`--builtin-avatar` 不会屏蔽内置佣兵。
入口见 `godot-hunter-lab/scripts/main.gd:17,110,411,705`，
文件选择与回退见 `scripts/anime_avatar.gd:67,94,126`（下文 `scripts/` 与 `tests/` 相对 Godot 工程）。

## 素材来源与全身导出

- 本地 `~/humanoit/src/content/body-presets.js:19` 的 `Anime` 是基于 Petite 的体型、服饰与发型配方，不是独立的蒙皮模型。
  `~/humanoit/src/studio/figure.js:154` 的 `withSourcePortrait()` 会临时换回底层头部并隐藏插画发型，
  `~/humanoit/skills/humanoit-anime/SKILL.md:60` 也区分了视口与网格导出。因此普通全身 GLB 不能保证保留编辑器里的插画脸。
- `tools/humanoit_portrait.mjs` 只离线调用本地 Humanoit 的 `anime-surface.js`、`anime-eyes.js`、
  `anime-mouth.js` 和已有的 Three.js，生成单独静态脸、玉色眼睛和材质。没有读取 Epic 身体、Shadow Blonde 发型包或 `me.humanoit`。
  已使用 Node 24 复算，输出与本机 1,445,364 字节的肖像文件逐字节相同。首次生成可在本仓库运行
  `node tools/humanoit_portrait.mjs`，要求 `~/humanoit` 已安装依赖。文件独占创建，遇同名文件不覆盖。
  游戏运行不依赖 Node、Three.js、插件或 Blender。
- 若要用完整模型，按 `~/humanoit/README.md:53` 配好本地预览目录并在 Humanoit 运行 `npm run dev`。
  选 **Presets → Anime → Export → Game-ready GLB**，自行阅读并确认导出提示，输出到
  `~/Documents/games/character/anime.glb`，重新启动或切回「自动」。
  对应 `~/humanoit/src/app/dialogs.js:220`、`src/rig/game.js:1`、`src/epic/export-terms.js:9`。
  不使用 UE5 命名、静态 OBJ 或无骨骼 GLB 作为全身输入。
- 两个 GLB 均放在项目外，不随 Git 分发。`~/humanoit/LICENSES.md:3,5,24,34` 区分代码与模型、插画、内容包等素材；本次没有替用户确认完整模型的导出条款。

也可直接指定本地文件（`auto` 模式）：

```sh
python3 "$HOME/.hermes/cache/scratch/gs-audit/run_godot.py" -- --avatar-glb="$HOME/Documents/games/character/anime.glb"
```

## 保留动作的方法

```text
HunterView
  原有身体部件 0..5（换装时隐藏、跳过 CPU 蒙皮）
  原有武器 6 / SoftGreatsword（沿用旧挂点）
  Avatar
    Swordsman (Skeleton3D)
      AnimeOutfit (MeshInstance3D + ArrayMesh + Skin)
      AnimeHead (BoneAttachment3D → Head)
        HumanoitPortrait 或原生 Face / Expression
        发束与装饰
```

全身 GLB 路径改为 `Avatar → 坐标校准节点 → GLTFDocument 生成的场景`，保留其原有网格、皮肤与绑定骨架。
没有启动另一套动画时钟。`scripts/hunter_view.gd:216,424,543` 让新身体和原武器读取同一个
`_charge.display(animator.world_pose)`，保留右手拔刀、左手接握、收刀、蓄力停顿、抖肩及肩撞。
受击与上撩蓄力使用 `material_overlay`，没有改外部模型的原材质。

- `scripts/anime_avatar.gd:5,51,111`：源 21 骨继续求值，显示层使用 22 个关节。源 2 为髋、9/10 为躯干、19/20 为颈头，
  11..14/15..18 为左右上肢，3..5/6..8 为左右下肢。上胸与脚趾使用父段旋转及静止偏移。
- `scripts/anime_avatar.gd:126,181,205`：按左右上臂和踝中点到头的方向对齐模型，消去导出父变换。
  用目标静止骨轴校准源旋转，将厘米转为米并加同一离地偏移。先锁手掌中心，再反求手腕位置。
  有中指近节时以腕到指根向量的 80% 估算掌心，否则沿前臂取 9 cm。脚踝跟随源位置。
- `scripts/anime_outfit.gd:157,426,518` 和 `scripts/anime_head.gd:85`：衣物、握拳、鞋靴使用原生蒙皮；
  脸与发束跟随头骨。校准靴底下移 27 mm，不改动画根节点。

**边界**：这是关节锚点重定向，不是约束骨长的全身 IK。比例差异大的模型可能出现拉伸。外部模型的额外手指、扭转骨保留静止局部姿势，
未做自动握拳、表情或发丝动力学。真实 Humanoit 全身导出尚未实测，尤其要检查掌心估算、手指、发型、肩部和服装穿插。
待机接地不代表所有动作都不穿地；例如 `1002:36` 右靴最低约 -3.33 mm，原装约 -2.07 mm。这里没有逐帧抬高角色去掩盖偏差。

## Godot 4.8 验收

复现换装与训练场渲染（后者需要图形会话，只读取引擎自身视口）：

```sh
runner="$HOME/.hermes/cache/scratch/gs-audit/run_godot.py"
out="$(mktemp -d)"
python3 "$runner" --headless -s res://tests/test_avatar_retarget.gd -- --results-path "$out"
jq -e '.failures == [] and .checks > 0' "$out/avatar_retarget_results.json"
python3 "$runner" -s res://tests/test_training.gd -- --results-path "$out" --capture
jq -e '.failures == [] and .checks > 0' "$out/training_results.json"
```

`tests/test_avatar_retarget.gd:114,198,230,261,378` 用 `GLTFDocument` 写入并回读两套**合成** 52 骨 GLB，
其中 Mixamo 夹具还改变每根骨骼的静止坐标轴和导出父节点。每套都扫 27 条大剑主轨加拔刀、收刀，共 29 条、2,015 个整数采样点，含末帧。
下表是手掌、踝关节、拔收刀握点与背挂过渡的最大位置误差，不是逐顶点或逐像素误差。

| 显示模型 | 最大误差 (cm) | 对应点 |
| --- | ---: | --- |
| 本机动漫预览 | 0.00003629 | `1424:38` 左掌 |
| Godot 命名 GLB 夹具 | 0.00003914 | `1429:4` 左掌 |
| Mixamo 命名 GLB 夹具 | 0.00003589 | `1003:28` 右握点 |

待机 `1:0` 蒙皮后靴底左/右为 +0.040/+0.177 mm，持剑 `1001:0` 为 +0.784/+0.046 mm，均小于 1 mm。
新增断言先暴露 `no overlay on uncharged avatar`，修正未启用 emission 时的能量读取后 1,887 项全过。
`tests/test_training.gd:35,69` 带渲染 41 项通过，导出训练、服装、拔刀、满蓄、命中五张图。

本次所有 headless 结果均解析 `failures == []`。34 个套件中 33 个合计 475,428 项，
另 `hunt_full_round` 按 `success == true` 验收。`gs_frame_parity` 对已有 Python 预言机的 27 条大剑主轨、
8,355 帧为 exact，最大绝对误差 0。此项验证源动画没有回归，不是 PSP 硬件真值，也不是对真实 52 骨模型的证明。

| 套件 | checks | 套件 | checks |
| --- | ---: | --- | ---: |
| gs_frame_parity | 84038 | animator | 10895 |
| controller | 478 | greatsword_all_moves | 117 |
| lab | 2213 | attack_events | 159 |
| avatar_retarget | 1887 | bulldrome_assets | 354253 |
| bulldrome_controller | 95 | charge_audio | 90 |
| charge_aura | 44 | charge_lab | 136 |
| charge_offset | 41 | charge_pose | 121 |
| charge_rhythm | 58 | combat | 308 |
| draw_handoff | 1422 | gs_direction_truth | 21 |
| hunt_full_round | success | hunt_lab | 11802 |
| hunt_session | 64 | hunter_recovery | 1530 |
| impact_audio | 58 | impact_feedback | 62 |
| latency | 1 | sandbox_specials | 1737 |
| soft_sword | 935 | training | 35 |
| upswing | 1367 | upswing_damage | 51 |
| upswing_fx | 35 | upswing_glow | 28 |
| upswing_lab | 205 | weapon_grip | 1142 |
