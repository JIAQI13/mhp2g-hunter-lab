# 大剑动画逐帧验收：静态标量模型与 Godot

**结论：修复后，27 对轨道、8,355 个 tick 的 6,366,510 个姿势和根运动标量，回读 JSON 后数值差均为 0。** 两轨时钟、事件和 active 也没有分歧。对照物是从本地反编译和指令字恢复的独立 Python 标量模型，不是 PSP 或 PPSSPP 的猎人帧。`exact` 是误差档，不能据此声称 VFPU 位精确、实际秒数相同或屏幕逐像素相同。

基线 `feat/greatsword-full-moves@8ee8a42`，Godot `4.8.stable.official.6b1d9928d`。下文 `G/`、`T/` 分别指 `godot-hunter-lab/scripts/`、`godot-hunter-lab/tests/`，`R/` 指本次本机临时目录 `/tmp/mhframes/`。完整证据、伪代码和条件见 `analysis/frame_exact_spec.md:7,32,52,69,106`；协议见 `analysis/frame_parity_plan.md:10`。

## 1. 量化结果

|样本|总计|exact|tight|visual|fail|
|---|---:|---:|---:|---:|---:|
|旧版，全部 tick|8355|0|8355|0|0|
|旧版，双轨对|27|0|27|0|0|
|修复后，整数 step=1|1909|1909|0|0|0|
|修复后，半步 step=0.5，含整数点|3791|3791|0|0|0|
|修复后，phase step=2|2655|2655|0|0|0|
|修复后，全部 tick|8355|8355|0|0|0|
|修复后，双轨对|27|27|0|0|0|
|敏感性实验，仅 oracle 换倒数表|8355|298|8057|0|0|

来源：`R/base/diff.md:7-30`、`R/strict/gs_frame_parity/diff.md:7-30`、`R/rcp_vs_final.md:7-30` 及各同名 JSON。分档取每行最差分量，再按每对跨模式最差行，互斥上界 `1e-7 / 1e-5 / 1e-3 / 其余`。超过 tight 即不通过，平移也用 `1e-5 m`，不另放宽。时钟、事件或 active 差异直接 fail。平移取源值差乘 0.01 转米（`G/hunter_view.gd:43,200,253`），欧拉角用弧度，basis 元素差不是旋转角差。

|类别|标量数|旧版 max abs|旧版 mean abs|旧版超 exact 帧|修复后 max / mean / 超 exact 帧|
|---|---:|---:|---:|---:|---:|
|通道及混合后 scale|1052730|0|0|0|0 / 0 / 0|
|通道 Euler (rad)|526365|1.67869481e-6|2.26674108e-8|7522|0 / 0 / 0|
|通道、local、world 平移 (m)|1579095|6.86645508e-7|1.11048733e-8|6454|0 / 0 / 0|
|local、world 旋转矩阵|3158190|2.74181366e-6|4.9269497e-8|8355|0 / 0 / 0|
|清根前 root (m)|25065|3.05175781e-7|7.12144994e-9|522|0 / 0 / 0|
|root_delta (m)|25065|4.57763672e-7|1.19779301e-8|941|0 / 0 / 0|

两轮每类超 tight、超 visual 均为 0 帧。详见两份 `diff.md:32-51`，JSON 的 `metrics` 含各类首差和局部/世界分项，逐对明细由 `tools/mh_frame_compare.py:402` 生成。按整数、半步、phase 顺序，索引从 0 起，下面数值为 oracle → Godot：

- 旧版首差 `1401:0+1501:1, t=0` 骨 2 Rx：`-0.2768835425376892 → -0.27688353991834447`，差 `2.61934474e-9 rad`。旧采集器重采 `_curve` 的双精度返回值，未先存 f32；此处不能单独归因于最终骨姿势。新版通过 `T/test_gs_frame_parity.gd:13-33,138-156` 直接观察 tick 的 `_sample_values`，以 f32 记录通道，逐次填 NaN 检测漏写。
- 旧版首个超 exact 是同帧骨 16 `local.basis.z.x`，`0.31612998247146606 → 0.3161298632621765`，差 `1.1920929e-7`。最大是 `1407:0+1507:1, t=207` 骨 14 `world.basis.y.z`，`-0.2709222733974457 → -0.27092501521110535`，差 `2.74181366e-6`。两轮矩阵都读 tick 返回的实际变换，不受通道观测方式变化影响。
- 修复后无首差、无缺行，最大误差 0。基线本已达 tight，本次解决的是运算顺序与可验证性问题，不是可见的大幅错姿或整帧错位。

## 2. 比较了什么

资产 `godot-hunter-lab/assets/hunter_data.json` 的 `clips` 中，14xx:0 和 15xx:1 共 54 键，27 对。`gs_variants` 中 28 个非空 sub（0 至 29，缺 13、23）共 52 个 phase 引用其中 23 对；额外的 1412 至 1415 也做全段扫描。两轨分骨而非互相按权重叠加，21 骨合起来每行 `189 channels + 63 scale + 252 local + 252 world + 3 root + 3 root_delta = 762`。`world` 对应模型空间 `node+0x90`，不含实体变换和逆绑定。详见 `tools/mh_frame_oracle.py:149-193,240-261`、`G/hunter_controller.gd:30`、`T/test_gs_frame_parity.gd:72-92,106-164`。

每行按 `(mode,sub,phase,clip,secondary,index)` 对齐。`frame` 为 tick 前主轨时间，`sample` 为实际姿势时间，`currentframe` 为 tick 后双轨时间。通常先采后进；非负 pose 时间截为整数，根位移用连续时间，越界 tick 采末键并计入。过渡中时间会重复，不能用 `frame` 去重。整数和半步各 27 段，另 52 段按 `PLANS` 顺序，每个 sub 用 `1001` 的 `tick(0)` 初始化，每段运行至首次 inactive 再接下一段。共对齐 106/106 段。不是实际操作录像，不为 2/14/15/17/18 增加输入入口，也未模拟弹刀生产端。非同步切轨、中途连续打断、额外叠层、非单位骨缩放与实体条件修骨不在这组样本内。

`tools/mh_frame_compare.py:57-90,125-209,278-378` 另从资产生成段清单及预期长度；缺段、两侧一起截短、重复键、非有限值、输入 `failures` 非空均不接受。负测：对 `1406,1506` 首行 `values[100]` 加 1，定位到骨 11 Sy `1 → 2` 并 fail；删半步末行并将前行改为 inactive，仍检出应有 385 行、实有 384 行。未修改原始转储。

## 3. 从 RED 到 GREEN

1. 保留旧产品导出 `R/base/gs_frame_parity_results.json`（84032 checks，`failures=[]`）。先加 `T/test_gs_frame_parity.gd:94-104`，`R/red/gs_frame_parity_results.json` 的 84038 checks 有 5 条失败：1401 t=1 骨 2 Ty，1404 t=21 根 Tz、t=22 根差 Z，`f32(1/3)` 的混合权重，1407 t=207 骨 14 `local.basis.z.x`。
2. `G/hunter_animator.gd:40-49,275-355` 对 pack 1877 还原 s16 单位，在原单位按 `08862fd8` 顺序求三次 Hermite，左出右入，最后按 `08863190` 换算。`088632d0` 先转直角单位，再按 `Rz Ry Rx` 的列构造矩阵。`G/hunter_animator.gd:215-226,356-396` 改为两乘一加、沿用同一权重多项式，按 `0885fe3c` 归一化并限幅。保持公开接口、资产、时钟、GE、控制器和状态图不变。
3. 第一次修复后只剩 t=22 根差常量的十进制解析问题，两份导出都是 `-3.7883758544921875`。断言改用完全相等的 `-248275.0 / 65536.0`，仍用 `==`，未放宽任何阈值。核实 VFPU 饱和前缀后 oracle 也显式限幅，重生成的 `R/verified/{oracle,lut}.json` 与修复前生成的对应文件逐字节相同。最终 `R/strict/gs_frame_parity/gs_frame_parity_results.json` 有 84038 checks、`failures=[]`，与 `T/gs_frame_parity_results.json` 默认忽略文件逐字节相同。

## 4. 串行回归

本机 `R/regress.py strict` 通过指定锁逐套执行 `test_*.gd`，只接受本轮产生的 JSON，检查退出码、脚本错误及 `failures == []`。完整结果 `R/strict/suites.json:1`，各目录有 `run.log` 和原 JSON。`T/results_writer.gd:1` 让 animator 和 bulldrome_assets 在指定结果目录时输出真实失败明细，默认仍兼容旧计数；latency 和 sandbox_specials 补写 JSON。未删减既有断言。

|套件|checks|failures|
|---|---:|---|
|gs_frame_parity|84038|`[]`|
|animator|10895|`[]`|
|controller|478|`[]`|
|greatsword_all_moves|117|`[]`|
|lab|2211|`[]`|
|attack_events|159|`[]`|
|bulldrome_assets|354253|`[]`|
|bulldrome_controller|95|`[]`|
|combat|308|`[]`|
|gs_direction_truth|21|`[]`|
|hunt_full_round|无计数字段，另验 `success=true`（`T/test_hunt_full_round.gd:129`）|`[]`|
|hunt_lab|11800|`[]`|
|hunt_session|64|`[]`|
|hunter_recovery|1530|`[]`|
|latency `--verify`|1|`[]`|
|sandbox_specials|1737|`[]`|

## 5. 复现

在仓库根执行，使用空结果目录，避免误读旧文件。两份大转储和逐对明细不入库。

```sh
set -e
out=$(mktemp -d /tmp/mhframes-check.XXXXXX)
python3 tools/mh_frame_oracle.py --all-gs --out "$out/oracle.json"
python3 /Users/jiaqi.liu/.hermes/cache/scratch/gs-audit/run_godot.py \
  --headless -s res://tests/test_gs_frame_parity.gd -- --results-path "$out"
python3 tools/mh_frame_compare.py --oracle "$out/oracle.json" \
  --godot "$out/gs_frame_parity_results.json" --out "$out/diff.json" --report "$out/diff.md"
jq -e '.ok and .failures == [] and .inputs.oracle.failures == [] and
  .inputs.godot.failures == [] and .coverage.matched_segments == 106 and
  .frames.exact == 8355 and .max_abs_error == 0' "$out/diff.json"
```

单对复现：将 oracle 的 `--all-gs` 换成 `--clips 1406,1506`，比较器也加 `--clips 1406,1506`，Godot 仍用全量导出；只验整数和半步，预期 2 段、578 行（`R/single_diff.md:7-21`），不要套用全量计数。敏感性复现：仅 oracle 另加 `--rcp-lut vendor/ppsspp-1.20.4/assets/vfpu/vfpu_rcp_lut.dat`，另存输入和报告，用 `.ok and .failures == []` 验 tight 而非要求零差。

## 6. 与 PSP 真值的距离

**数值敏感性，非实测。** 仅将曲线 `vrcp` 换成本地 PPSSPP 表路径（`tools/mh_frame_oracle.py:50-72`），首个超 exact 在 1401 t=1 骨 5 Rx，`-1.1315522193908691 → -1.1315521001815796`。峰值是 1407 t=216 骨 14 `world.basis.x.z`，`0.02963078022003174 → 0.02963346242904663`，差 `2.68220901e-6`。全部 27 对仍达 tight；世界平移和根差单分量峰值分别 `8.39233398e-7 m`、`9.15527344e-7 m`（`R/rcp_vs_final.md:25-51`）。按显示比例单次不到一微米，预计肉眼难辨。该实验不约束累计漂移、三角函数、VRSQ、归约舍入、JIT 或真机误差上界。

**时序推断。** `088590a8` 的两次 VBlank 唤醒条件与 `088d85c4` 的 `2*rate` 步长是两件事。若稳定唤醒且每轮推进一次、rate=1、没有停顿或过渡，按本地模拟器默认时基约 29.97 轮/秒、59.94 动画单位/秒。不是实测 Hz，不能给任意 task 填固定秒数（`analysis/frame_exact_spec.md:32-50`）。

**需动态验证。** 本次只做 PPSSPP 离线可行性检查，未启动模拟器或使用系统录屏，取得猎人帧 0。实际执行的检查节选如下，完整记录在 `R/ppsspp.md:1`。

```sh
cat tools/ppsspp_observe.py
cat analysis/ppsspp_local_build.json
cat analysis/ppsspp_observation.json
find -P runtime/ppsspp-{local-data,private-home}/memstick/PSP/{SAVEDATA,PPSSPP_STATE} -mindepth 1 -print | wc -l
otool -L runtime/ppsspp-local-build/{PPSSPPHeadless,PPSSPPSDL.app/Contents/MacOS/PPSSPPSDL}
```

工程内上述存档目录共 0 条目，未找到可直接回放的 GE dump。历史 R5 只确认日文 Dolby 启动画面，后续为黑帧（`analysis/ppsspp_observation.json:156,505,536`）。本地 SDL 已链接 FFmpeg，但 R6 留存仅片头，不能推断已进入训练场，也不能证明永久卡死（`runtime/ppsspp-private-home/r6-api.ndjson:1`）。`runtime/ppsspp-local-src/headless/Headless.cpp:145,449,598,637` 的 `--screenshot` 是比对输入；同目录树 `GPU/GPUState.h:209` 的 8 个 4×3 槽不是整套 21 骨。

下一步需要同版本可进入猎人场景的存档或可复现输入。优先在模拟器内部按 `088d85c4` 入口和 `088637bc` 前后关联 VBlank 序号、双轨 ID/t/step、旧槽、根差，再在 `08860320` 后比对 `node+150/+190/+90`。先采 1407 峰值附近和一个有过渡的动作，区分调度、算术和实体修骨差异；不能用片头或单张渲染图替代这些观测。
