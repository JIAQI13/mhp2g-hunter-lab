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
| 转动视角 / 缩放 | 按住鼠标右键拖动 / 滚轮 |
| 动作库、换装和设置 | `Esc` |
| 训练 / 狩猎切换 | `M` |
| 切换节奏玩法 | `V` |

**角色**：仓库自带浅金发、玉绿剑士装和程序化动漫脸。个人 GLB 不随仓库分发，脸型可能和装有本地肖像的机器略有不同。要忽略本地模型，在启动命令后加 `-- --builtin-avatar`。详见 [换装说明](analysis/anime_avatar.md)。

**沙漠佣兵**：按 `Esc` →「猎人模型」→「沙漠佣兵」，或用 `bash Play.command -- --avatar=mercenary` 直接进入训练场。角色和贴图随仓库提供，不需要原始下载包。此选项不改变默认角色或武器。

佣兵改编自 [Wen Eriksen](https://sketchfab.com/weneriksen) 的 [Desert Mercenary Woman - Image to STL](https://sketchfab.com/3d-models/desert-mercenary-woman-image-to-stl-52ebd30caf494c36abfb0275476802de)（[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）。本项目移除固定长剑、减面、重摆姿势并绑定骨骼。详见 [素材署名、构建与验收](analysis/desert_mercenary.md)。

## 可选训练靶：巨型双足

启动时若系统「文稿」目录下有 `games/character/foot-target.glb`，训练场会优先使用双足靶。脚趾、前掌、足背和踝部有独立的近似命中区域，共用 500 HP，同一刀不重复扣血。`R` 重置，`M` 狩猎仍使用野猪。缺少本机模型时自动使用原野猪靶，也可以用 `bash Play.command -- --target=boar` 强制切回。

GLB 不随仓库分发。可选构建步骤（macOS，已装 Node.js、uv、Humanoit 和 Footsie 2 解剖图谱）：在仓库根目录运行 `uv run --python 3.12 tools/build_foot_target.py --humanoit ~/humanoit`。工具默认写入上述位置，不覆盖已有文件。可以用 `--out /绝对路径/新模型.glb` 指定新文件，再用 `bash Play.command -- --foot-glb=/绝对路径/新模型.glb` 试用。加载器只接受工具约定的左脚坐标、尺寸和 `FootShell` 网格，不接受整个人物 GLB。

来源：**BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International**（[原始数据库](https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html) · [条款](https://dbarchive.biosciencedbc.jp/en/bodyparts3d/lic.html) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）。Humanoit 对解剖图谱进行了简化和拟合；构建工具仅取其中的骨骼边界作参考，重新生成风格化外壳、趾甲和踝饰，由 Godot 放大、镜像。不包含 Footsie 2 的角色表皮、贴图、绑定或动画，不是编辑器原版角色导出。

## 启动排查

- 下载受限或没有 Git Bash：用 Godot 4.8 的项目管理器导入 `godot-hunter-lab/project.godot`，等首次导入完成后按 `F5`。也可以把 `GODOT_BIN` 设为 Godot 可执行文件的完整路径。
- 首次运行不要直接执行 `godot --path godot-hunter-lab`。启动器会先做一次 `--headless --import`，建立脚本类型和贴图缓存。更新后继续使用同一入口即可。
- 下载的引擎位于 `${XDG_CACHE_HOME:-$HOME/.cache}/mh-hunter-lab/` 下按版本和平台划分的目录。若本地缓存损坏，关闭游戏后移走相应的版本目录再启动。
