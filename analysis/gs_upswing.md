# 可蓄力重击上撩：接入与调参

在平地训练场按 `Q` 拔刀，**同时按 J+K（手柄 Y+B）**。点按仍是普通上撩；保持双键，剑尖压低之后才开始蓄力。松开任一键即挥出。三档红闪后还能等 0.5 秒，再等自动出刀，不降档。默认模式显示「上撩已满 · 松开任一键」，节奏模式保留隐藏量表和上撩相杀。

以下文件路径相对 `godot-hunter-lab/`。这是在现有游戏里新增的玩法，不是原 PSP 的机制或时钟结论。无需插件、外部特效贴图或新动画。

## 1. 场景树

`main.tscn` 的根是 `HunterLab (Node3D)`，玩家由 `HunterController` 推进。`scripts/main.gd:143` 在运行时添加以下分支，无需再在场景编辑器里挂一遍：

```text
HunterLab
└── UpswingFX (Node3D, scripts/upswing_fx.gd)
    ├── Motes (GPUParticles3D)
    ├── Sparks (GPUParticles3D)
    └── TierChime (AudioStreamPlayer3D)
```

沿用 `HunterView`、原武器或软剑、`ChargeMeter`、`ChargeAura`、`ImpactFeedback` 和主相机。上撩逻辑是控制器持有的 `RefCounted`，不额外挂 `AnimationPlayer`、`Skeleton3D` 或 `Area3D`。只保留一套动作时间和一套命中判定。

## 2. 核心 GDScript

完整状态模块见 `scripts/upswing_charge.gd`。在 Godot 文件系统选中 `res://assets/upswing_tuning.tres`，在 Inspector 改参数；`scripts/upswing_tuning.gd:3` 起定义各组默认值。改完时间参数后重新起手。以下为项目默认步频 30 步/秒、正常速度下的数值，实验室调速会改变实际耗时。

| 档位 | 从开始停剑累计 | 模拟步 | 伤害倍率 | 中性伤害 | 削韧倍率 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 不足 0.4 s | 0–11 | 1.00 | 46 | 1.0 |
| 1 | 0.4 s | 12 | 1.45 | 66 | 1.1 |
| 2 | 0.9 s | 27 | 2.00 | 92 | 1.3 |
| 3 | 1.5 s | 45 | 2.80 | 128 | 1.6 |

- **入势**：`scripts/hunter_controller.gd:22,35,39,788,870`。子状态 1、9、10、11、12 都进入 1407/1507。按住双键时推迟创建攻击；若在低点前松手，按剩余混合和片段时间恢复原判定，重新按住不会二次蓄力。
- **滞留**：`scripts/upswing_charge.gd:26,64`。`tier_seconds` 的 X/Y/Z 为累计时间，最少相隔一个模拟步。`full_grace` 为满档宽限，默认第 60 步仍可持剑，下一步强制释放。停剑时双轨步长为零，不产生攻击、相杀或持续位移。
- **姿态**：`scripts/charge_pose.gd:19,50,63`。现有 CPU 蒙皮在显示副本上叠加正弦呼吸、40 ms 耸肩、80 ms 下沉及高档微颤，不反复 seek 碰撞姿态。默认 `breath_cm=0.55`、`breath_hz=1.25`、`drop_per_tier=1.6` cm、`shrug_scale=1`、`tremor_cm=0.32`、`tremor_hz=11`。膝盖弯曲补偿下压，足端不动，武器随显示握点。
- **释放**：`scripts/upswing_charge.gd:53,79,86`。仅释放一次，将 `damage`、`stagger` 和档位写入本次攻击。设 `continuous_power=true` 可在相邻伤害倍率间线性插值，削韧仍分档。`swing_speed=1.4` 为爆发段目标速度，靠近开判点和峰值时缩短步长以精确采样，过峰回到 1 倍。`scripts/hunter_animator.gd:209` 按上次至本次采样计算变速位移；直接从 66 起手的入口仍计算一次 64→66。
- **反馈**：`scripts/main.gd:407,435,444`、`scripts/impact_feedback.gd:90,126,163,203`。每次升档只触发一次音、光、耸肩和手柄脉冲。`fov_pull` 控制阶梯收窄，`fov_kick`、`release_kick` 控制松手弹扩及向上冲击，`hit_kick_scale`、`extra_hit_slow` 控制命中震动和额外卡肉。沿用战斗模拟时钟，绝不写 `Engine.time_scale`，颗粒和相机继续按渲染时间演出。关闭镜头动效可禁用镜头冲击。

## 3. 原生发光 Shader

可直接用的 spatial Shader：`scripts/upswing_glow.gdshader:1`。挂在原材质 `next_pass` 上，设置 `glow_color` 和 `glow_energy`，有透明裁切的表面将原贴图传给 `cutout`，否则默认用白色。用双面视线夹角的边缘项做加法发光，不依赖环境辉光。

`scripts/hunter_view.gd:271` 用 `Tween.interpolate_value` 在显示时钟上把亮度从 `glow_flash=3` 衰减到 `glow_energy=1`，默认 `flash_seconds=0.22`。`warm`、`orange`、`red` 同时控制粒子和脉冲。`scripts/soft_sword.gd:107` 让本体和发光层共用弯曲参数，避免发光轮廓与弯曲剑身错位。松手、重置均撤掉上撩发光，受击闪光优先。

## 4. 粒子、声音与手柄

`scripts/upswing_fx.gd:32,59,73` 自动生成两个 `QuadMesh`，用 UV 和粒子年龄生成亮芯、光晕和衰减。两组预算均可设为 0 单独关闭。

| 节点 | `ParticleProcessMaterial` 默认设置 |
| --- | --- |
| Motes | `mote_count=64`，半径 1.2 m 的球面发射，零重力，径向加速度 `-pull_acceleration=-8` m/s²；生命周期 `sqrt(2 × 半径 / 加速度绝对值)`。 |
| Sparks | `spark_count=48`，方向向上，散角 68°，初速 1.6–3.1 m/s，向下加速度 13 m/s²，寿命 0.31 s。`amount_ratio` 从 25% 逐档到 100%。 |

`scripts/main.gd:469` 读取当前显示剑尖（软剑含弯曲），将火星投到平地 `y=0.04 m`，不是任意坡面的碰撞检测。升档前 150 ms 内收光环，升档时十字闪光并外扩，见 `scripts/charge_aura.gd:136,149`。

`scripts/upswing_fx.gd:106` 默认使用已有合成音，`tier_sound` 可指定 `AudioStream`；`tier_volume_db` 控制音量，`pitch_step=0.15` 对应 1.00 / 1.15 / 1.30。`scripts/impact_feedback.gd:73` 对首个已连接手柄调用 `Input.start_joy_vibration`，`rumble_scale=0` 关闭本招的专属脉冲。

## 5. 定格点与命中对接

用 `tests/test_upswing.gd:49` 采样一次未加速点按，查看 `upswing_results.json` 的 `tip_samples`。代理剑尖为 `world_pose[14] * Vector3(0,0,220)`，单位为角色空间厘米，不是渲染网格的绝对离地高度。`tick` 先采样再推进，因此读取 `_previous_frames[0]`，不能用已推进的 `state.frame`。

| 普通起手第几步 | 已采样动画单位 | 剑尖 Y / Z（cm） | 选择依据 |
| ---: | ---: | ---: | --- |
| 37 | 66 | 12.08 / -180.85 | 后摆局部低点，左右相邻样本更高。 |
| 44 | 80 | 13.45 / 2.71 | 记录 1 首次有效，不能在此停剑蓄力。 |
| 51 | 94 | 342.41 / 44.01 | 上挑局部最高点，结束加速。 |

`hold_frame_time` 是片段时间而非按键持续时间。按默认每步 2 单位，填 `66 / (30 × 2) = 1.10 s`；`peak_frame_time` 填 `94 / 60 s`。定格点取整到可达的偶数样本 66–78，峰值为 84–102。默认释放后再走 5 步采到 80；若换动作，要同步复核起始帧、攻击记录和 `ACTIVE`，不能只换片段名。

这里的 Hitbox 是 `AttackEvents` 的骨骼胶囊。`scripts/attack_events.gd:107,194,273` 只接受猎人记录 1 的完整修饰数据，`upswing_delay` 对齐开判，其余字段随接触事件传递。沿用已有命中去重，保留原字节 `attack_scale=100`，不用 280 塞进字节。训练场与狩猎分别在 `scripts/hunter_combat.gd:98` 和 `scripts/hunt_session.gd:137` 调用相同的计算：

```gdscript
var damage := combat.damage_for(contact.record, contact.attack_scale, contact.get("upswing_power", 1.0))
```

在最终截断前乘一次倍率；不要在目标上再次乘。`scripts/bulldrome_controller.gd:88` 只给轻硬直、倒地累计乘 `upswing_stagger`，HP 和怒气仍按实际伤害计。原相杀与追击分开处理，未给追击叠乘上撩倍率。

### 复测

```sh
runner=/Users/jiaqi.liu/.hermes/cache/scratch/gs-audit/run_godot.py
out=$(mktemp -d)
for name in upswing upswing_damage upswing_fx upswing_glow upswing_lab
do
  python3 "$runner" --headless -s "res://tests/test_${name}.gd" -- --results-path "$out" || exit 1
  jq -e '.failures == [] and .checks > 0' "$out/${name}_results.json" || exit 1
done
python3 "$runner" --fixed-fps 60 -s res://tests/test_upswing_lab.gd -- --results-path "$out/render" --capture
jq -e '.failures == []' "$out/render/upswing_lab_results.json"
```

先失败再修复：旧版长按 55 步已出刀；初次接入缺少升档、松手镜头和正确伤害；边界测试又发现 10/11/12 入口丢约 1.21 cm 位移、调速没有立即生效及软剑泛金覆盖档位色。对应断言见 `tests/test_upswing.gd:99,126,136` 和 `tests/test_upswing_lab.gd:44`。测试通过既不等于原 PSP 的硬件验证，也不替代实际手柄震感和扬声器听感验收。

### 本轮结果（Godot 4.8.stable）

串行执行全部 33 套 headless，逐份解析 `failures == []`，32 套合计 473,537 项检查，完整狩猎回合另验 `success=true`。本机临时汇总 `/tmp/mhframes/upswingFinal/suites.json`；下列各行失败数均为 0。

| 范围 | 套件及检查数 |
| --- | --- |
| 上撩 | upswing 1367、upswing_damage 51、upswing_fx 35、upswing_glow 28、upswing_lab 205 |
| 动作 | gs_frame_parity 84038、animator 10895、controller 478、greatsword_all_moves 117、gs_direction_truth 21、lab 2213 |
| 既有蓄力 | charge_audio 90、charge_aura 44、charge_lab 136、charge_offset 41、charge_pose 121、charge_rhythm 58 |
| 外观和反馈 | draw_handoff 1422、weapon_grip 1142、soft_sword 935、impact_audio 58、impact_feedback 62 |
| 判定和训练 | attack_events 159、combat 308、hunter_recovery 1530、sandbox_specials 1737、training 31、latency 1 |
| 狩猎 | bulldrome_assets 354253、bulldrome_controller 95、hunt_lab 11802、hunt_session 64、hunt_full_round 成功 |

`gs_frame_parity/diff.json`：既有标量预言机的 27 组片段、28 个状态、106 段共 8,355 个采样全部 exact，最大绝对误差 0。该对照仅覆盖既有动画求值，不包含这次新增的显示形变或玩法时间线。

额外在 Apple M3 Pro、Compatibility 渲染器跑 GPU 测试，分别解析 `/tmp/mhframes/upswingGPUB/` 下的 `upswing_fx` 37、`upswing_glow` 31、`upswing_lab` 212 项，均无失败。Godot 内部帧缓冲验证了分档光效与命中画面。主场景输入测试中，开启镜头动效的三次升档瞬间 FOV 为 46.82°、44.80°、42.98°，关掉后保持 48°。键盘满档命中 128，虚拟手柄一档命中 66，命中时记录的局部减速剩余时间分别约 0.219 和 0.124 秒。
