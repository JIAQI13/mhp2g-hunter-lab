# 大剑帧验收计划

基线 `feat/greatsword-full-moves@8ee8a42`。只使用本工程提供的数据及本地反编译；不改其他玩法、按键入口或分支。比较对象为动画器输出，不是截图，也不是已取得的硬件真值。

1. 并行查证。主线从动画消费者回溯采样、原始单位与算术顺序，并实现独立 oracle。分线分别追踪 task/时钟、矩阵与混合、编写 Godot 导出器、开发比较器、核查本地模拟器观察条件。结果统一复核，证据不足的假设单列。
2. 冻结输入。以资产中所有 14xx:0 + 15xx:1 对为扫描集；以数据 gs_variants 及控制器 PLANS 分别驱动 28 组连续 phase，不补造输入。原始单位保留至比较器，平移类仅在那里乘 0.01 转米。
3. 基线和修正。先保存未改产品的结果；逐项解释首差，以独立常量或行为断言先红后绿。若证据要求更正模型，披露依据并重跑同一未改基线，而非调阈值。使用指定锁串行验证五套，最后跑全量并解析 JSON，列出文件后只做本地提交。
4. 验收。每个样本取最差分量分类，互斥上界为 1e-7 / 1e-5 / 1e-3 / 超限。覆盖不全、时钟或事件不符、非有限值直接失败。列出两侧数值、误差分布、近似来源与仍需动态验证项。

## 对接约定（v1）

- 一个 JSON 对象 `{version:1, frames:[...], checks:整数, failures:[]}`。各行含 `mode`（`integer`、`half`、`phase`）、`sub`、`phase`（非状态均 -1，否则从 0 开始）、`index`（每段从 0 开始）、`clip`（如 `1406:0`）、`secondary`（`1506:1`）、`step`、`frame`（主轨 tick 前）、`sample`（主轨实际 pose 取样时间）、`currentframe`（tick 后两轨数组）、`events`、`active`（均为两轨数组），以及以下扁平数值数组。
- `channels`：21×9，按骨号 Sxyz Rxyz Txyz，当前目标 clip 的未混合、未清根通道，缺省补 defaults；`scale`：实际混合后 21×3；`local` / `world`：各 21×12，每骨为 origin.xyz 后接 basis 的 x/y/z 三列逐列 xyz。`root`：清零前主轨根 T 在实际 pose 取样点的目标值；`root_delta`：tick 返回值。JSON 保留足够精度回读 f32。
- 先按主 ID 升序逐对跑 integer（step=1），再按升序逐对跑 half（step=0.5，全段含整数），每段 `set_animation(id,0,0)`，至第一次 `active[0]==false` 的 tick（含）。再按 sub 升序跑 phase，每个 sub 从 `set_animation(1001,0,0); tick(0)` 建立旧姿势，依次按三元组 set，每段 step=2 至第一次 inactive（含），段间不重置。该夹具验证 phase 采样与过渡，不主张是 FSM 的自然切点。
- 比较器按完整键对齐，拒绝缺行、重复、形状错误；每个 mode 分开出帧分档、全局按每对最差帧给 clip 分档。协议不规定数值算法。
