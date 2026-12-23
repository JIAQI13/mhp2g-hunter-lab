# 大剑蓄力：设计、分工与验收

2026-12-22，基线 `266973e`。目标是不用盯进度条也能判断松手时机，并让玩家在继续蓄力、顶住来袭、迎击之间做选择。以下新参数都是训练场设计，不声称来自 PSP。

## 基线与取舍

路径相对 `godot-hunter-lab/scripts/`。基线 `hunter_controller.gd:789` 在技能修正后用 30/60/80 分档，`:875` 初始化自动释放预算，`:902` 起按动画门限计数。`charge_meter.gd:31` 观察按住态，不用松手后才写入的 `state.level`。保留原超时行为和攻击记录，不添加未经证实的过蓄降档。

`hunter_view.gd:382` 计算挂点、`:405` 在 CPU 蒙皮；`main.gd:396` 按模拟步驱动软剑，`:923` 按渲染帧画图。这里不另建 Skeleton3D 或 AnimationTree，不改原始轨道、不改碰撞用的世界矩阵。只让显示定格，输入、碰撞、怪物和升档计数仍按模拟步运转。

## 并行实施

1. 动作：在显示姿态副本做短锁姿、耸肩、下压、分档压缩和微颤，保持脚底与双手挂接；松手复位。测渲染幂等与源矩阵不变。
2. 视觉：复用原生网格与空间着色器，在换段前约 150 ms 收环，分档爆闪。用显式相位，不依赖 shader TIME，不在每帧创建设备资源。
3. 声音：统一升档事件，合成三级顿音与低频底音，保留旧满蓄通知且不重播。停止、打断和复位要分开处理。
4. 狩猎：上撩的有效攻击形状与怪物主动攻击形状同帧相交才允许相杀。检查非活动帧、身体接触、特技、死亡与重复提交。训练靶不主动出招。
5. 主线：用可调 Resource 和显式开关隔离现代玩法。精准松手换取下一轮提速；蓄力中翻滚键主动顶肩，以体力换短时减伤和蓄力进度；接入相杀奖励。按同一升档事件控制镜头、手柄和声光。保持经典模式的输入和伤害。暂不把三招全部改成同质蓄力，不新增按键组合。

## 验收

先写失败测试再实施。分别测手动/自动松手、窗口两侧、技能修正、加速消费、减伤接触快照、致死优先、切模式清理、两种剑与锁姿同帧松手。跑全部 headless 套件并解析 `failures == []`、完整狩猎和标量逐帧 diff。用 Godot 内部视口验证可见性，不用系统录屏。硬件手感与原机时序不由这些测试证明。

## 实施结果与操作

以下行号为本次实现，脚本相对 `godot-hunter-lab/scripts/`。默认进入经典训练。非攻击态用 `V / L3` 或 `Esc` 面板切换节奏玩法；`M / 十字下` 切换训练与狩猎，保留规则选择，清除在途奖励和声光。经典保留蓄力条及原伤害，节奏隐藏进度条、只短暂提示奖励或追击。两种模式共用升档反馈，均可关闭变焦与震屏。见 `main.gd:150,452,645,738,873`。可在 Inspector 调 `assets/charge_tuning.tres`，默认值见 `charge_tuning.gd:3-15`。

| 操作 | 规则与边界 | 依据 |
|---|---|---|
| `Q` 拔刀，按住 `J / Y`，第三档红闪松开 | 取跨档之后第 1 至 6 个模拟步的松手边沿。自动出刀、提前松手均不奖励。中性训练靶的攻击倍率 130→156，伤害 143→171；普通满蓄仍为 143。 | `hunter_controller.gd:778,954`；`charge_rhythm.gd:51`；`tests/test_charge_rhythm.gd:46` |
| 精准后再蓄 | 180 步内下一次蓄力消耗奖励，文字只显示前 30 步。只加速计数段，普通、快、慢三种配置的满蓄计数步数分别 80→56、64→45、96→68，不缩短整段动作 30%。 | `charge_rhythm.gd:11,31,42,61`；`tests/test_charge_rhythm.gd:59` |
| 满蓄前按住 `J / Y` 再点 `空格 / A` | 每次蓄力最多顶肩一次。基础消耗 75 体力，12 步前进 55 cm；按接触时状态减伤 60% 并防打断，不能免死。结束后提升本次蓄力一档，不跳到另一招。中途松手会缓冲出刀，但不算精准。 | `hunter_controller.gd:128,142,154,821`；`charge_rhythm.gd:76`；`tests/test_charge_rhythm.gd:76` |
| 狩猎中 `J+K / Y+B` 上捞，看到相杀提示后重新按 `J / Y` | 上捞记录 1 的前六个有效步，与冲撞、转身攻击记录 2/4/5 的**攻击体**相交才成立。取消该次来袭，怪物下一步硬直，玩家在上捞期间最多 30 步可接满蓄纵斩（记录 93，倍率 130）。身体碰到、横扫、训练靶、特殊攻击均不能触发。 | `attack_events.gd:131,198`；`hunt_session.gd:123,146,172`；`bulldrome_controller.gd:105`；`hunter_controller.gd:815,850` |

窗口以模拟步计：默认 30 Hz 下 6/12/30/180 步名义为 0.2/0.4/1/6 秒，调速、命中阻力会改变实际墙钟时长（`main.gd:978`）。未加入强制过蓄降档、三招统一蓄力或强制三连；上捞为独立时机技，不要求先打两刀。

### 同一档位如何驱动多通道

- `charge_meter.gd:36-81` 从按住状态的实时有效计数取 30/60/80 三档，按一次蓄力去重；`main.gd:141,427-450` 分发 `tier_up`，用剩余计数和模拟步余量预测收环。松手停止循环底音，允许单次顿音收尾；切模式主动静音。
- `charge_pose.gd:3-83` 仅对 CPU 蒙皮显示副本锁姿 60 ms；40 ms 耸起，随后 80 ms 下压，分档压低 1.6/3.2/4.8 cm，二、三档叠加 11 Hz、振幅 0.16/0.32 cm 的横向微颤。两段腿保持脚底位置；双掌和剑共用显示姿态。`hunter_view.gd:259,306,438`、`main.gd:1046` 将显示与模拟挂点分开。`tests/test_charge_pose.gd:86,108,177,202,235` 检查脚底、两把剑、重绘、源姿态、松手、顶肩和受击优先。
- `charge_aura.gd:35-91,112,135-165` 用一张 `ArrayMesh` 和 `ShaderMaterial` 做约 150 ms 内收环、十字闪与 6/9/12 束射线。`impact_feedback.gd:64-89,155,175` 同步 80 ms 手柄脉冲和镜头压缩；相杀用 0.25 秒局部阻力，渲染仍继续，同步伤害不重复触发普通重击（`main.gd:418`）。
- `charge_audio.gd:3-20,36` 预生成 48 kHz PCM16，三级顿音 440/660/880 Hz，四档底音 56/68/84/108 Hz。`impact_audio.gd:81,129` 为相杀单独缓存带非谐金属余音的重击音。未用外部音效包。

### 复现与回归

从仓库根运行。所有 Godot 进程均通过锁包装，以下 GPU 命令直接从引擎视口取图；去掉 `--capture`、将 `--fixed-fps 60` 换为 `--headless` 可运行无窗口版。结果必须检查 JSON 和脚本日志，不只看退出码。

```sh
python3 /Users/jiaqi.liu/.hermes/cache/scratch/gs-audit/run_godot.py --fixed-fps 60 -s res://tests/test_charge_lab.gd -- --results-path /tmp/mhframes/ratchetGpuLayout --capture
jq -e 'select(.failures == [] and (.pixels | length == 4))' /tmp/mhframes/ratchetGpuLayout/charge_lab_results.json
```

`tests/test_charge_lab.gd::counter` 的自然 AI 用例：从狩猎出生点，先把镜头水平角设为 `orbit = 1.15` 弧度（斜向接近，不是默认背后视角），模拟步 1–3 持 J，29 和 108 按 J+K，88–91 持 W。第 153 步相杀，第 154 步新按 J 出满威力追击。另有同帧命中和相杀只反馈一次的用例。反例见 `tests/test_charge_offset.gd:121-144,191-228`：双方命中身体不等于两攻击体相交，第六步相交可相杀，第七步不行。

本机证据目录 `/tmp/mhframes/`，临时输出不入库：

| 失败样本 | 修复与验证 |
|---|---|
| `ratchetWindowRed`：等 29 步后第 30 步按键丢失 | 改在输入消费后递减，`tests/test_charge_rhythm.gd:118` 覆盖第 1、30、31、33 步。 |
| `ratchetLabB`：顶肩期间仍能切规则 | 键盘、手柄、菜单同步限制，`tests/test_charge_lab.gd:127-146`。 |
| `ratchetClashRed`：精准提示占满奖励期、相杀无独立音色 | 提示与奖励计时分离，测试音频缓存、差异和 GPU 实际选用的流，`tests/test_charge_lab.gd:106-110,166-172`。 |
| `ratchetFinal/hunt_lab`、`ratchetLayoutRed`：面板底边 817，超过 800 | `main.gd:599` 缩短可滚动列表 40 px。保留原 `tests/test_hunt_lab.gd:290`，新增 `tests/test_charge_lab.gd:39` 覆盖四种模式组合。 |

GPU：Godot 4.8 stable，Apple M3 Pro，Compatibility。`ratchetGpuLayout/charge_lab_results.json` 148 项，`failures=[]`。在同姿态下只切换光环，按 x/y 每隔两像素比较 R/G 差值 >0.10 的采样点（`tests/test_charge_lab.gd:56`）：收环 770，三档 457/844/1393；触发时 FOV 46.943°/45.284°/43.776°。`ratchetGpuImpact/impact_feedback_results.json` 69 项，`failures=[]`，经典横扫 36、满蓄 143。采样点仅证效果在该机位确实可见，不等于主观手感。

`charge-rhythm-preview.mp4` 是 1280×800、60 fps、13.2 秒的内部视口预览，前半段精准松手，后半段相杀追击；音频由运行时所选 PCM 按事件帧离线混合，并非系统录音。`ratchetFilm1/preview_results.json` 记录 792 帧，三次升档位于 117/177/217 帧，相杀在 651 帧。未验证实体手柄马达、真人听感或输入设备延迟。

### 全量结果

本机从仓库根运行 `python3 /tmp/mhframes/regress.py ratchetVerified`。下次复跑换一个未使用的目录名。`/tmp/mhframes/ratchetVerified/suites.json` 中 28 套全部 `failures=[]`、退出码 0，日志无脚本报错；27 套合计 471851 项，另 1 套 `hunt_full_round` 以 `success=true` 而非检查数验收。下表为各套 checks，全部 0 失败。

| 套件 | checks | 套件 | checks |
|---|---:|---|---:|
| charge_audio | 90 | charge_aura | 44 |
| charge_lab | 136 | charge_offset | 41 |
| charge_pose | 121 | charge_rhythm | 58 |
| gs_frame_parity | 84038 | animator | 10895 |
| controller | 478 | greatsword_all_moves | 117 |
| lab | 2213 | attack_events | 159 |
| bulldrome_assets | 354253 | bulldrome_controller | 95 |
| combat | 308 | draw_handoff | 1422 |
| gs_direction_truth | 21 | hunt_full_round | success |
| hunt_lab | 11802 | hunt_session | 64 |
| hunter_recovery | 1530 | impact_audio | 58 |
| impact_feedback | 62 | latency | 1 |
| sandbox_specials | 1737 | soft_sword | 935 |
| training | 31 | weapon_grip | 1142 |

`ratchetVerified/gs_frame_parity/diff.json`：沿用 `/tmp/mhframes/oracle.json` 与仓库比对器，27 组、8355 条采样均为 exact，tight/visual/fail 各 0，最大绝对误差 0，无时钟差异。此项仅验证底层动画器对既有标量参考没有回退，不验证新增显示姿态等于 PSP 输出，也不推定原机 Hz。
