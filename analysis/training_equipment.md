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

- **握持。** 旧挂点测试首败 `1001:0 rear grip`（`R/grip-before/weapon_grip_results.json`）。3408 柄尾最低点偏离柄轴，且有侧护手，不能用最低点或整个截面包围盒的中心代替握柄中心。原偏移 `+24` 在 `1428:60` 副手四向探测失败（`R/practiceGear03/weapon_grip/weapon_grip_results.json`）。改为局部 `(0.4,0,tail_z+18)`，按 0.8 显示倍率沿柄后移 4.8 cm。主手骨 14 决定掌心和刃面，骨 18 在同向、同距时辅助定向，脱手时不拖拽。背挂走骨 10，3408 全部权重在武器骨 1，不缩短整把剑（`G/hunter_view.gd:174,189,232,269`）。
- **几何验收。** `T/test_weapon_grip.gd:36,54,107,127,155` 使用实际蒙皮手套顶点和四向最近剑柄三角面交点，要求四侧距掌心 `>0.4` 且 `≤4 cm`，主手距截面中心 `<2 cm`，副手距轴和局部截面中心均 `<3 cm`。12 个持剑姿势、3 个背挂姿势及原挂接回退通过。主手截面偏差最大 `0.01385 cm` 以内，双手样本的副手距主握柄轴最大 `0.01387 cm` 以内（`R/practiceFinal/weapon_grip/weapon_grip_results.json:samples`）。这是选定姿势的几何约束，不是所有帧的真实手指接触或 PSP 实测误差。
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
