# 训练装备考证：マフモフ普通男装 + ゴーレムブレイド

日版 MHP2G `ULJM05500`。按加载槽 0–6（脚/主骨架、脸、头、胴、腕、腰、武器），本次选用的 `pack_id` 为 **`(1920, 2027, 2282, 2636, 2971, 3288, 3408)`**。这是训练用组合，不代表存档实装。`2027` 是默认脸示例，不属于套装；“巨象剑”是待确认的中文称呼。

## 如何重查

- 文本偏移均为 `databin/0015.bin` 文件起点算起的字节数。`decomp/088510a0.c:10` 将包 `0x0f` 载入 `0x089c7510`。块号 `b`、条目 `i` 从 0 起，按小端读 `B = u32(8 + 4*b)`，字符串起点 `B + u32(B + 4*i)`，读 UTF-8 至 NUL（`decomp/088513ac.c:6`、`decomp/088513cc.c:14`）。说明索引另查表，不直接用名称索引。
- 装备表地址为 `sysdir/PSP_GAME/SYSDIR/ULJM05500_EBOOT.BIN` 的虚拟地址（VA），不是文本偏移。以下表的文件偏移为 `VA - 0x08804000 + 0x25b4`，也可用 `tools/hunter_resource_selection_probe.py:24` 的 `offset`。文本包和上述七个 `databin/{pack_id:04d}.bin` 的整包 SHA-1 均与 `0x08976d00 + 20*pack_id` 处的 20 字节一致（`tools/hunter_mesh_probe.py:211`）。

## マフモフ：普通版五件

按 `decomp/088517a8.c:13`，角色描述符 `+0x40` 为 0 时取装备行首个 `u16`，否则取第二个。男装选第一列有独立依据：头部表 `i=59` 的 `ガーディアンヘルム` 两列为 `(53,0)`，说明 `0x55070` 标“男性専用”；`i=233` 的 `プライベートグラス` 为 `(0,213)`，说明 `0x57305` 标“女性専用”。

| 槽 | 普通版日文名 | 名称 b/i | 名称偏移 | 装备表基址 + 0x28×i → 行 VA | 男装基值 + 变体 = pack_id | 名称 / 变体读取（decomp/） |
|---|---|---|---|---|---|---|
| 0 脚 | マフモフブーツ | 15/235 | `0x72150` | `0x08970d30 → 0x089731e8` | 1715 + 205 = **1920** | `08851568.c:6` / `088517a8.c:14` |
| 2 头 | マフモフフード | 7/252 | `0x52354` | `0x08960750 → 0x08962eb0` | 2059 + 223 = **2282** | `088514b8.c:6` / `088517a8.c:25` |
| 3 胴 | マフモフジャケット | 9/242 | `0x5ab16` | `0x08964b70 → 0x08967140` | 2400 + 236 = **2636** | `088514e4.c:6` / `088517a8.c:37` |
| 4 腕 | マフモフミトン | 11/237 | `0x626d7` | `0x08968d10 → 0x0896b218` | 2742 + 229 = **2971** | `08851510.c:6` / `088517a8.c:45` |
| 5 腰 | マフモフコート | 13/236 | `0x6a377` | `0x0896cd48 → 0x0896f228` | 3080 + 208 = **3288** | `0885153c.c:6` / `088517a8.c:53` |

五件变体均非零，使用主表 `u16(0x089b16ac + 12*row + 2*slot)` 加变体，`row=0`（`decomp/08851c68.c:24`、`decomp/088d8cd0.c:8`、`decomp/08866e08.c:14`）。头部说明由 `u16(0x08997e6c + 2*252) = 150` 查块 8，`0x579f2` 明称波凯村特产、严寒雪山活动必备（`decomp/088514c4.c:6`）；这里取普通版，不取相邻的 `マフモフＳフード`。

**槽 1 例外：** 直接读外观字节 `+0x43`，没有防具名称行。男装备用基值 `s16(0x089b16c4 + 2) = -1`，回到主表；训练示例选变体 0，故 `2027 + 0 = 2027`。换脸需按实际外观重算（`decomp/088517a8.c:21`、`decomp/08866e08.c:12`）。

## ゴーレムブレイド：槽 6

近战名称取块 3（`decomp/08851460.c:6`）。装备类别 5 按 `u16(0x089574c8 + 0x18*i)` 读模型 ID，加载 `0x0d3c + 模型 ID`（`decomp/08851e4c.c:10`、`decomp/088de504.c:46`、`decomp/08866f64.c:8`）。

| 日文名 | i | 名称偏移 | 装备行 VA | 模型 → pack_id |
|---|---:|---|---|---|
| ゴーレムブレイド | 34 | `0x31822` | `0x089577f8` | 3388 + 20 = **3408** |
| ゴーレムブレイド改 | 492 | `0x34050` | `0x0895a2e8` | 3388 + 20 = **3408** |
| ゴーレムブレイドＧ | 701 | `0x353d5` | `0x0895b680` | 3388 + 20 = **3408** |

三者共用外观，不能由包号反推强化等级；本次以 `i=34` 为例。`u8(0x08975984 + 20) = 0` 为大剑类型，`u16(0x089b16e0 + 2*0) = 3377` 是动作包，不是模型（`decomp/0885ccc8.c:6`、`decomp/088de6e0.c:15`）。

**中文译名未证实。** `u16(0x089972ac + 2*34) = 22` 指向说明块 4 的 `0x39027`，原文为“大型の骨から強化される大剣。”（`decomp/0885146c.c:6`）。这支持大型骨大剑候选，但日版装备名表没有“巨象剑”或“巨像剑”的中文对照；`databin/5370.bin:0x4a70` 的“洞窟の巨大剣”是剧情对白，不是型号证据。

## 格式与蒙皮

**静态已证。** 模型、骨架、纹理取本机提供的 PAC，非网络下载。`decomp/08867f2c.c:21,42,77,85,92` 给出成员用途。槽 7 的 TMH 由脸型变体选取：`decomp/08851f18.c:8-9`、`decomp/08866fa8.c:8-9`，基值表 `0x089b16dc`，偏移指针表 `0x089b177c`。本组合为 3945。胴 2636 材质用到贴图 0、1，导出器沿不越界的 UV 轴拼图（`tools/export_hunter_appearance.py:66`）。

**交叉验证。** `SiD3W4y/mhfu-re@7f536b6` 的 `doc/runtime.txt:3`、`doc/objects.txt:11` 用于核对动态装载和玩家对象的背景，不套用其地址来认定日版装备。导出走项目已有的 `vendor/mhfu-modkit@bac9955`；另用 `MHFU-ModKit/formats@ded92d8` 的 `tools/mhfu_model/{pac.py:51,skeleton.py:20,pmo_skin.py:91,pmo.py:140,tmh.py:79}` 独立读取。位置有符号整数除数按项目 /128、/32768 对齐；5551 的颜色展开方式不同，实测 RGB 最大差 1、Alpha 完全相同。七包共 3830 顶点、3316 三角形，三角顺序、UV、源权重与局部坐标复核通过（`tools/verify_hunter_appearance.py:22,71,107,172`）。两次导出共 8 个文件逐字节一致。

**展示近似。** 不替换 `hunter_data.json` 的 1877 动画骨架。1920 父级、双轨顺序及 S/R 一致，17 骨静置平移分量与 1877 不同，最大差 `3.814697265625e-5` 源单位。保留 `source_defaults` 与原逆绑定，姿势默认值沿用动画器（导出器 `:121-161`）。2282 的头槽映射为 `[-1,10,19,20,64,65,66]`。`decomp/088d17b0.c:73-78` 在骨数大于 4 时调用节点 4 的回调，继而调用 `088d6704`；特殊值继承父矩阵再合成局部与逆绑定（`decomp/088d6704.c:47-67,101`）。目前只将这三骨的静置变换沿父链折叠到主骨 20，未恢复动态摆动。影响 11 个顶点、28 条权重；导出时检查 12 个姿势共 2280 个采样点，包括全部特殊顶点。此处验证蒙皮代数，非真机抓帧（导出器 `:95,206`）。

## 训练与握持

下文 G、T 分别是 `godot-hunter-lab/scripts`、`godot-hunter-lab/tests`，R 为本机 `/tmp/mhframes/`。本节是训练沙盒设计，不声称是原机挂接、受击或提示音。

- **握持。** 旧挂点测试首败 `1001:0 rear grip`（`R/grip-before/weapon_grip_results.json`）。3408 柄尾最低点偏离柄轴，且有侧护手，不能用最低点或整个截面包围盒的中心代替握柄中心。原偏移 `+24` 在 `1428:60` 副手四向探测失败（`R/practiceGear03/weapon_grip/weapon_grip_results.json`）。改为局部 `(0.4,0,tail_z+18)`，按 0.8 显示倍率沿柄后移 4.8 cm。持稳后主手骨 14 决定掌心和刃面，骨 18 在同向、同距时辅助定向，脱手时不拖拽。背挂走骨 10，3408 全部权重在武器骨 1，不缩短整把剑（`G/hunter_view.gd:175,190,233,270`）。
- **几何验收。** `T/test_weapon_grip.gd:36,85,138,158,186` 使用实际蒙皮手套顶点和四向最近剑柄三角面交点，要求四侧距掌心 `>0.4` 且 `≤4 cm`，主手距截面中心 `<2 cm`，副手距轴和局部截面中心均 `<3 cm`。12 个持剑姿势、3 个背挂姿势及原挂接回退通过。主手截面偏差最大 `0.01385 cm` 以内，双手样本的副手距主握柄轴最大 `0.01387 cm` 以内（`R/practiceFinal/weapon_grip/weapon_grip_results.json:samples`）。这是选定姿势的几何约束，不是所有帧的真实手指接触或 PSP 实测误差。
- **平地训练。** 初测 `R/practiceRed/training/training_results.json` 4 项中 3 败。`G/main.gd:91,185,578,647,671` 启动时冻结大野猪王及同一姿势的骨 2 胶囊，关闭 AI；命中沿用 `G/hunt_session.gd:183`、`G/hunter_combat.gd:72`。训练 HP 500，横斩 36、满蓄 143 为中性沙盒值。第 14 次横斩击破、剩余 32 仅计入实际扣血，90 次模拟调用重生；空挥不扣血（`T/test_lab.gd:331,381,434,446`）。
- **满蓄。** `G/hunter_controller.gd:789,871-921` 到释放时才写等级，故 `G/charge_meter.gd:32` 实时读取同一倍率修正计数；普通、加速、减速分别在计数 80、64、96 变金并单次发声。松手、自动释放、受击、重置及切换模式清除提示（`T/test_training.gd:89-154`）。无头不播放音频；GPU 检查播放状态，未做听感或实体手柄测试。

## 运行与验收

Godot `4.8.stable.official.6b1d9928d`。`R/practiceFinal/suites.json` 的 18 套均解析到 `failures: []`；全局 467964 个计数检查，另 `hunt_full_round` 无 checks 字段，单查 `success: true`。分项如下：

| 套件 | checks | 套件 | checks |
|---|---:|---|---:|
| gs_frame_parity | 84038 | animator | 10895 |
| controller | 478 | greatsword_all_moves | 117 |
| lab | 2212 | attack_events | 159 |
| bulldrome_assets | 354253 | bulldrome_controller | 95 |
| combat | 308 | gs_direction_truth | 21 |
| hunt_full_round | success | hunt_lab | 11801 |
| hunt_session | 64 | hunter_recovery | 1530 |
| latency `--verify` | 1 | sandbox_specials | 1737 |
| training | 31 | weapon_grip | 224 |

`R/practiceFinal/gs_frame_parity/diff.json`：相对独立标量预言机 8355 行 exact，最大误差 0；不含本次显示层握柄调整，边界见 `analysis/frame_parity_report.md:3`。`/tmp/mhpractice/gpu04/training_results.json`：37 项、`failures: []`，含 Godot 内部视口导出的 `training/outfit/drawn/full/hit.png` 五张图，无系统录屏。

在仓库根目录用已提供的资源与本地依赖复现；`--formats` 指向参考仓库根，导出目录不可已存在。只在准备重新生成时才替换工程资产。

```sh
set -e
out=$(mktemp -d /tmp/mh-training.XXXXXX)
python3 -B tools/export_hunter_appearance.py --out "$out/assets"
python3 -B tools/verify_hunter_appearance.py --formats /tmp/mhpractice/formats "$out/assets"
runner=/Users/jiaqi.liu/.hermes/cache/scratch/gs-audit/run_godot.py
python3 "$runner" --headless --import
for suite in training weapon_grip; do
  python3 "$runner" --headless -s "res://tests/test_$suite.gd" -- --results-path "$out"
  jq -e '.checks > 0 and .failures == []' "$out/${suite}_results.json"
done
mkdir "$out/gpu"
python3 "$runner" -s res://tests/test_training.gd -- --results-path "$out/gpu" --capture
jq -e '.checks > 0 and .failures == []' "$out/gpu/training_results.json"
```

## 拔刀交接

**根因。** `G/hunter_controller.gd:513,880,1006` 进入动作就更新 `flags410 & 8`。旧版 `b6c734c:G/hunter_view.gd:267-274` 把这个逻辑标志直接当成挂点选择，右手还在伸向背后时剑已经跟着左手。只改真实蒙皮显示层 `G/hunter_view.gd:270-393`；不改动作窗口、骨架、碰撞、伤害或 `G/main.gd:891-913` 的杆球调试图。

**静态已证。** `decomp_ovl/09a61398.c:121-123` 将 `FUN_09a8d428(hunter,0)` 写入 `hunter+0x7f2`。`09a8e5c0.c:262-266,304,588-595` 在大剑分支取 `2 → 骨10`（`0x17b0 = 10*0x250 + 0x90`）、`0 → 骨18`、`1 → 骨14`；`09a8e794.c:134-139` 两手分表。角色面朝 +Z，按 `assets/hunter_data.json` 的 `bones[11:19]` 肩臂父链及静置 X 符号，18 为右手、14 为左手。`09a8e5c0.c:2162-2224,2269,2290-2292` 还对武器节点写缩放；3408 的 `parts[6].surfaces[].vertices[][]` 仅引用骨 1，不能据此把整剑缩短。

`decomp/08864400.c:8-15` 的 GE 判定要求 `hunter+0xbe == 0`，再比较轨 0 的 `float(hunter+0x90)`。下表左列是 `decomp_ovl/09a8d428.c` 默认分支的选择，混合时还有 `09a8e318.c:65-66` 等路径；**GE 不是屏幕帧号**。右列是本项目为 3408 做的连续显示过渡，`t` 取 `animator._previous_frames[0]`，即本次推进前的轨道时间。姿势按 `floor(t)` 采样，混合可重复 `t=0`（`G/hunter_animator.gd:232-246,297-300`）。

|clip|原版选择器与行号|本机显示窗口，单位为动画时间|
|---|---|---|
|1002 站拔|`:75-87` GE16 从背转右，未给出左接时间|6..12 离背，右掌带剑过肩，34..38 左掌接后柄|
|1431 移动拔刀|`:17-35` GE6 右、GE20 左|0..4 离背，12..16 左接|
|1410 短按续接|`:37-39` 右|承接 1431 的转刃，4..8 左接|
|1003 站收|`:67-74` 右，GE38 回背|10..14 左手松开，34..40 归背|
|1017 移动收刀|`:45-52` 右，GE44 回背|16..22 左手松开，40..46 归背|
|1412 防御|`:41-44` 转公共分支，未证实逐帧切挂|背剑进入时 6、8 右握，10 左接，22 恢复普通握法；已持剑不再回背|

**拟合依据。** `R/drawprobe.txt:23,36,49`：站拔 `t=12` 两掌相距约 109 cm，`t=38` 缩至约 49 cm，移动拔刀 `t=16` 约 47 cm，后两者双掌连线与左腕轴点积均约 0.99。`G/hunter_view.gd:279-342` 用当前右掌作为支点，固定绕柄半转方向，按掌距滑向后握点；子帧只插值腕部朝向，不改人体骨架。`G/hunter_view.gd:344-386` 防御时以进入前的 clip 区分背剑与已持剑，离背先向右转，避免跨 180° 改向；右掌随后转为托刀身，不能再要求双掌同时握柄。小反冲 `1413 → 1412@40` 不重播拔刀（`G/hunter_controller.gd:1003,1014-1019`）。

### 交接验收

`T/test_draw_handoff.gd:23-110,115-159` 用控制器跑站拔收、移动长按、移动短按、移动收刀、背剑防御、举剑防御，记录 259 次调用，另查小反冲恢复和 6 条 clip 的 0.5 步长。移动长按从 1431 进入 `1401@56`；短按在 GE10 进入 1410，实际最后一次 1431 采样为 8，随后进入 `1428@32`，不能回背重拔（`G/hunter_controller.gd:41,45,895-900,929`；结果 `samples[].route=tap`）。

在角色局部空间比较相邻挂接旋转、柄尾与剑尖轴点位移，排除相机与人物移动。验收上限是工程约束，不是 PSP 参数：每步 `<45° / 60 cm / 150 cm`，防御另限 `<40° / 135 cm`（转角、剑尖），0.5 步长转角 `<15°`。表中首步是从前一 clip 最后姿势到新 clip 首次采样，不是整段峰值。1412 首步取背剑路线，峰值含举剑路线；1412 子帧只测背剑入防至 22。数据为 `R/{批次}/draw_handoff/draw_handoff_results.json` 的 `samples` 和 `half_step_max_deg`。

|clip|首步旧 → 新 (°)|新单步峰值 (°)|柄尾 / 尖峰值 (cm)|新半步峰值 (°)|
|---|---:|---:|---:|---:|
|1002|138.97 → 7.34|41.25|57.23 / 135.54|11.46|
|1431|119.82 → 6.72|26.92|29.26 / 62.80|9.06|
|1410|续接首步 25.17|25.17|30.99 / 84.55|11.34|
|1003|150.14 → 3.46|28.95|30.67 / 87.35|7.65|
|1017|151.79 → 4.16|30.77|26.62 / 88.90|9.26|
|1412|101.80 → 27.01|37.97|55.61 / 123.51|10.86|

- **RED。** `drawRed02` 首版 582 项中 119 败，站拔首步柄尾/尖跳动 193.47 / 303.69 cm。后续按可见网格把柄轴线段从 `[-70,-5]` 校准为 `[-68,0]`，并扩充覆盖，不能直接对比两个批次的通过率；转角与轴端算法不变。`R/drawB/weapon_grip/weapon_grip_results.json` 在 1002、1410、1017 的右手网格检查共 6 败。`drawGuardRed` 首次加入防御，`drawGuardSlow` 在 `1412:2` 半步跳转 22.8°。固定旋向后 `drawCatchRed` 在 `1412:10` 左掌仍距柄 18.08 cm；提前接柄后 `drawCatchMeshRed` 在 `1412:6` 单步转角 44.59°，再将转动均摊至整个离背过程。
- **GREEN。** `drawFinal` 站拔首步柄尾/尖位移 14.00 / 11.11 cm。`T/test_weapon_grip.gd:56-83,138-156` 在指定接触区间按 2 单位步长做手套对剑柄网格的四向检查，要求截面中心偏差 `<2 cm`，防御 `t=6,8` 查右掌，`10..22` 查左掌。`R/drawFinal/suites.json` 的 19 套均核验 `failures == []`，共 470304 项计数检查，另有 `hunt_full_round.success == true`。与上表 18 套相比新增 `draw_handoff=1422`，`weapon_grip` 从 224 增至 1142，其余计数相同。`R/drawFinal/gs_frame_parity/diff.json` 仍是 8355 行 exact、最大误差 0，仅指猎人骨架相对标量预言机。
- **观察与边界。** Godot 内部视口 `R/{drawVideoFinal,rearFilm,guardFilmFinal}/capture_results.json` 各导出 82 张，均 `failures: []`。`R/draw-handoff.mp4` 是站拔收正常速度及 0.4 倍速，非系统录屏。未覆盖强制中途反向切换、所有受击中断或逐指穿模。若要断言 PSP 逐帧一致，还需在可进入战斗的模拟器逐调用读取 `+0x324/+0x90/+0xbe/+0x7f2`、骨 10/14/18 与武器矩阵，按同一求值阶段对齐。

从仓库根目录复测交接（使用已导入资产，不重新导入）：

```sh
set -e
out=$(mktemp -d /tmp/mh-draw.XXXXXX)
runner=/Users/jiaqi.liu/.hermes/cache/scratch/gs-audit/run_godot.py
for suite in draw_handoff weapon_grip; do
  python3 "$runner" --headless -s "res://tests/test_$suite.gd" -- --results-path "$out"
  jq -e '.checks > 0 and .failures == []' "$out/${suite}_results.json"
done
jq '{ticks:(.samples|length),half_step_max_deg}' "$out/draw_handoff_results.json"
```

## 原创软胶大剑

训练和狩猎默认使用莓粉色软胶大剑。`Esc / Start` 打开动作库，取消勾选「软胶大剑（关闭用原剑）」恢复 3408；「猎人模型」单独控制骨架调试图。训练中 `Q` 拔刀、`K` 横斩，长按 `J` 至金色提示后松手（`G/main.gd:140,486,554-561,799-807,919-925`）。这是本项目的原创外观，不是从 PSP 提取的武器。

- **形状和挂接。** `G/soft_sword.gd:44-117,158-193` 在初始化时旋转放样生成 `ArrayMesh`，用圆顶、收颈、凸纹、双圆护手、金属底托与防滑柄构成轮廓；高光和轮廓光模拟有色硅胶，无外部网格或贴图。`G/hunter_view.gd:273-277,382-403` 沿用右手拔刀、左手接柄的显示挂点，应用原倍率、厘米到米的转换和脚底修正。
- **回弹。** `G/soft_sword.gd:119-181` 将刚性剑尖的世界位移投影到柄的横截面，用速度和速度差驱动双轴阻尼弹簧，弯角上限 0.76 rad。局部 `z ≤ 32` 不形变，以上按等曲率圆弧弯曲。模拟步更新弹簧，重复重绘不推进；背挂、重置、换装和大幅传送时清空。`G/main.gd:381-401,610-632` 只读训练或狩猎的攻击记录，**弯曲部分不会移动碰撞体、改变伤害或延长攻击窗口**。极端弯曲时外观与判定可能分离。
- **刀光。** `G/soft_sword.gd:20-42,129-156,195-216` 将 `Trail3D` 放在弯曲后的尖端；寿命 0.15 秒，宽度与颜色沿轨迹衰减。攻击记录 1/2/3/91/92/93 生效或延迟剩至 2 步以内，且刚性尖端单步移动超过 0.055 m 时发光。自定义材质按 `CUSTOM0` 的切向和有符号半宽展开光带，着色器就绪后再绑定（Godot `6b1d9928d` 的 `scene/3d/trail_3d.cpp:71-85,610-635,920-942`）。

### 软胶剑验收

- **RED。** `R/softRed/soft_sword/soft_sword_results.json` 的默认替换和隐藏原剑两项均失败。`R/softGpuRed2/soft_sword_results.json` 中轨迹长度超过 2.5 m 但增亮采样点为 0。仅补顶点展开仍为 0；`R/softVariants/{normal,rebind}32.png` 对照发现同一着色器在配置完毕再绑定时可见。
- **GREEN。** `T/test_soft_sword.gd:19-112` 检查三个握柄点、剑尖跟随、换装、攻击时机、回弹方向与稳定性。`R/softFinal/soft_sword/soft_sword_results.json` 935 项，横斩峰值 0.618215 rad，发光 10 个模拟步。无头不检查像素。`T/test_soft_sword.gd:114-151` 对固定姿势开关刀光，横纵间隔各 2 像素，计数红色通道增量大于 0.1 的采样点，同时验证收招消散。`R/softGpuGreen2/soft_sword_results.json` 938 项，增亮 1299 点，`failures: []`。
- **回归与预览。** `R/softFinal/suites.json` 20 套均 `failures: []`，相对 `drawFinal` 只新增 `soft_sword=935`，合计 471239 项计数检查，另查 `hunt_full_round.success == true`。`R/softFinal/gs_frame_parity/diff.json` 8355 行 exact、最大误差 0，仅指原猎人骨架相对标量预言机。`R/softVideoFinal/capture_results.json` 共 438 帧，`failures: []`；第 97 帧横斩扣 36，重置后第 310 帧可见满蓄提示，第 331 帧扣 143（帧号从 0 起）。`R/soft-sword.mp4` 来自 Godot 内部视口，前段隐藏训练靶和 HUD 展示外观，后段为正常训练视角。

复测（Godot 4.8，使用已导入资产，第二次调用需图形显示）：

```sh
set -e
out=$(mktemp -d /tmp/mh-soft.XXXXXX)
runner=/Users/jiaqi.liu/.hermes/cache/scratch/gs-audit/run_godot.py
python3 "$runner" --headless -s res://tests/test_soft_sword.gd -- --results-path "$out"
jq -e '.checks > 0 and .failures == []' "$out/soft_sword_results.json"
python3 "$runner" --fixed-fps 30 -s res://tests/test_soft_sword.gd -- --results-path "$out/gpu" --capture
jq -e '.checks > 0 and .failures == [] and .light_pixels > 100' "$out/gpu/soft_sword_results.json"
```
