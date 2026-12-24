# 大剑训练场

Clone 后打开仓库根目录，按系统选择一个启动入口。直接进入平地训练场，面前的靶怪不会主动攻击。

| 系统 | 启动 |
| --- | --- |
| Windows 10/11 | 双击 `Play.cmd`（使用 Git for Windows 附带的 Bash） |
| macOS | 双击 `Play.command`，或在终端执行 `bash Play.command` |
| Linux | 在仓库根目录执行 `bash Play.command`（自动下载需 `curl`、`sha512sum`、`unzip`） |

启动器优先使用已有的 Godot 4.8 稳定版。找不到时会从 Godot 官方 GitHub Release 下载对应系统的标准版，用仓库内的 SHA-512 校验值核对后解压到用户缓存。首次可能需要等一会儿。之后可以离线玩，不需要管理员权限、游戏镜像、Python、Node.js、Humanoit 或额外素材。

**试第一刀**：原地按 `Q` 拔刀，等拔刀完成后按住 `J`，看到「蓄力已满」时松手。看靶怪血量和伤害数字，按 `R` 重置。

| 操作 | 按键 |
| --- | --- |
| 移动 / 闪避 / 收刀 | `WASD` / 空格 / `U` |
| 纵斩 / 横扫 / 上撩 | `J` / `K` / `J + K`，纵斩和上撩可长按蓄力 |
| 转动视角 / 缩放 | 方向键 `← ↑ ↓ →`、手柄右摇杆或按住鼠标右键拖动 / 滚轮 |
| 动作库、换装和设置 | `Esc` |
| 训练 / 狩猎切换 | `M` |
| 进入舞步战 / 返回训练 | 键盘 `B` / 按下手柄右摇杆 `R3` |
| 切换节奏玩法 | `V` |

训练和狩猎都从猎人身后开始。镜头跟随猎人移动，松开转镜输入后保持当前角度，不会自动跟着敌人或猎人转身。`WASD` 和左摇杆按镜头方向移动。打开动作库后，方向键用于菜单，右摇杆仍可转动视角。

**角色**：仓库自带浅金发、玉绿剑士装和程序化动漫脸。个人 GLB 不随仓库分发，脸型可能和装有本地肖像的机器略有不同。要忽略本地模型，在启动命令后加 `-- --builtin-avatar`。详见 [换装说明](analysis/anime_avatar.md)。

**沙漠佣兵**：按 `Esc` →「猎人模型」→「沙漠佣兵」，或用 `bash Play.command -- --avatar=mercenary` 直接进入训练场。角色和贴图随仓库提供，不需要原始下载包。此选项不改变默认角色或武器。

佣兵改编自 [Wen Eriksen](https://sketchfab.com/weneriksen) 的 [Desert Mercenary Woman - Image to STL](https://sketchfab.com/3d-models/desert-mercenary-woman-image-to-stl-52ebd30caf494c36abfb0275476802de)（[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）。本项目移除固定长剑、减面、重摆姿势并绑定骨骼。详见 [素材署名、构建与验收](analysis/desert_mercenary.md)。

## 可选 Boss：踏星舞者

按 `B` 或 `R3` 开战，也可以用 `bash Play.command -- --dance-boss` 直接进入。默认**三式连战**，每式 6 秒，循环 12 击（默认 30 Hz，不计命中减速）。金色预警，红色才有伤害，蓝紫色足迹不伤人。猎人 100 HP，舞者 500 HP，任一方倒下即结束。

| 招式 | 读招与应对 |
| --- | --- |
| 月影倒行 | 提踵换重，交替后滑四次。横移避开纵向光轨，别跟着舞者后退，等第五拍回冲落地后反击。 |
| 折光侧滑 | 转脚尖、侧开扫弧、追步收脚。判定跟脚移动，前后拉开身位，等第四次扫完再靠近。 |
| 双轮回旋 | 右前掌定轴，左腿收放，第二圈加速。可贴近轴心躲两道外环，看到中心亮起立即撤出；也可全程退到大圈外。 |

关掉动作库，用 `[` / `]` 或十字键左右循环切换「三式连战 → 月影倒行 → 折光侧滑 → 双轮回旋 → 交替三步」。切换会重开双方；三式新招和原三步均可单独循环。原三步仍是后交叉、侧开、前踏，第三拍后反击。`C` 切全景，`R` / 十字上保留所选模式重开，`B` / `R3` 返回训练，`M` 转到普通狩猎。

本机有动态 `Footsie-2.glb` 时沿用原双腿，没有动态模型时使用内置简化双腿。两者都是裸足，左右脚踝各一条珍珠脚链。舞步战独立于训练靶轮播和 `V` 节奏玩法。详见[视频观察、落点与战斗规则](analysis/dance_boss.md)。

## 可选训练靶：巨型双足

训练场依次尝试系统「文稿」目录 `games/character/` 下的 `Footsie-2.glb`（动态下半身）、`foot-study.glb`（静态拟合双足）、`foot-target.glb`（风格化双足）。没有本地文件仍可直接用内置野猪，也可用 `bash Play.command -- --target=boar` 强制切回。所有训练靶共用同一套伤害规则，500 HP，同一刀不会因接触多个部位重复扣血。`M` 进入狩猎时仍使用野猪。

**动态版**：在 Humanoit 的 `Feet → Shape → Open Footsie 2 study` 选择站立姿势，`Keep this frame` 后以 `Rigged model` 导出自包含的 `Footsie-2.glb`（测试使用 342 骨、2048 px/tile）。放入上述目录后重启，按 `C` 切到全景查看，无需预处理脚本。仅支持该版拟合网格和骨架。Godot 在加载时裁出腰部到脚底的网格，保留原始蒙皮权重、趾甲与足部贴图，生成不透明丁字款泳裤和一对珍珠脚链。上腿从两侧脚踝取色，平滑替代原贴图中烘焙的短裤纹理，不修改源文件。

动态靶采用高腰长腿比例。`leg_proportions.gd` 在双脚着地的站姿下同步调整网格和泳装，抬高膝位、收窄腰部与脚踝，按新腿长重新绑定骨架。双腿逆运动学和命中区跟随新比例，最后整体放大 11 倍。`test_leg_proportions.gd` 在放大前的尺度上测量站姿网格截面和膝关节高度，以泳装腰口和最低点估计腰线与内侧腿长，不代表完整人体的实测尺寸。

| 动态靶操作 | 按键 |
| --- | --- |
| 锁定或切换动作 | `N`：重心转移 → 提踵 → 张趾 → 蜷趾 → 站立 → 自动轮播 |
| 暂停或继续靶子，猎人仍可操作 | `P` |
| 猎人跟随（默认）与全景切换 | `C` |
| 恢复血量、回到动作起点，保留当前选择和暂停状态 | `R` |

本地测试的 GLB 没有内嵌动画。这里用 `Skeleton3D` 和双腿逆运动学重建 Humanoit `src/motion/foot-tests.js` 的五组测试动作，每组 120 个模拟步（默认 4 秒），不是动捕回放，也不模拟原工具的皮肤折痕和软组织。20 个足部和 16 个腿部近似命中区逐步跟随骨骼，靶子不主动攻击。

**静态拟合版**（macOS，需 uv）：如果只想保留原来的静态双足和 20 个命中区，使用同一个导出文件，在仓库根目录运行：

```bash
uv run --python 3.12 tools/build_foot_study.py ~/Documents/games/character/Footsie-2.glb
bash Play.command -- --foot-glb="$HOME/Documents/games/character/foot-study.glb"
```

工具截取左右脚各自的静态网格、趾甲及足部区域的颜色、法线、粗糙度贴图，按姿势生成命中区和珍珠脚链。脚链与 Godot 柔光材质是本项目制作的。公开拟合版不含演示的原始研究网格和绑定。模型及贴图须自行取得并遵守相应授权，不随仓库分发。

**风格化版**（macOS，需 Node.js、uv、Humanoit 和 Footsie 2 解剖图谱）：运行 `uv run --python 3.12 tools/build_foot_target.py --humanoit ~/humanoit`。仅此版本使用 **BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International**（[原始数据库](https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html) · [条款](https://dbarchive.biosciencedbc.jp/en/bodyparts3d/lic.html) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）。工具从 Humanoit 简化和拟合的图谱中取骨骼边界，生成外壳、趾甲和踝饰，由 Godot 放大、镜像，不使用角色表皮或贴图。

两种静态构建工具均不覆盖已有文件。可以用 `--out /绝对路径/新模型.glb` 指定新文件，再用 `bash Play.command -- --foot-glb=/绝对路径/新模型.glb` 试用。显式指定的文件无效时直接回退野猪。三种靶子的个人模型与贴图都不随仓库分发。

## 启动排查

- 下载受限或没有 Git Bash：用 Godot 4.8 的项目管理器导入 `godot-hunter-lab/project.godot`，等首次导入完成后按 `F5`。也可以把 `GODOT_BIN` 设为 Godot 可执行文件的完整路径。
- 首次运行不要直接执行 `godot --path godot-hunter-lab`。启动器会先做一次 `--headless --import`，建立脚本类型和贴图缓存。更新后继续使用同一入口即可。
- 下载的引擎位于 `${XDG_CACHE_HOME:-$HOME/.cache}/mh-hunter-lab/` 下按版本和平台划分的目录。若本地缓存损坏，关闭游戏后移走相应的版本目录再启动。
