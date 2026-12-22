#!/usr/bin/env python3
"""Compare two v1 greatsword frame dumps. See analysis/frame_parity_plan.md."""

import argparse
import json
import math
import sys
from array import array
from collections import Counter
from pathlib import Path


ASSET = Path(__file__).resolve().parents[1] / "godot-hunter-lab/assets/hunter_data.json"
STEPS = {"integer": 1, "half": 0.5, "phase": 2}
KEY = ("mode", "sub", "phase", "clip", "secondary", "index")
CLOCK = ("step", "frame", "sample", "currentframe", "events", "active")
LIMITS = {"exact": 1e-7, "tight": 1e-5, "visual": 1e-3}
GRADES = (*LIMITS, "fail")
SIZES = {"channels": 189, "scale": 63, "local": 252, "world": 252, "root": 3, "root_delta": 3}
AXES = "xyz"
BASIS = [f"basis.{col}.{row}" for col in AXES for row in AXES]
F32_MAX = float.fromhex("0x1.fffffep+127")


def layout():
    """Map flat v1 offsets to diagnostics and to overlapping, frame-level reductions."""
    columns, groups = [], {}
    for field, size in SIZES.items():
        for i in range(size):
            if field == "channels":
                bone, k = divmod(i, 9)
                kind = ("scale", "euler", "translation")[k // 3]
                name = "SRT"[k // 3] + AXES[k % 3]
                detail = f"channels.{kind}"
            elif field in ("local", "world"):
                bone, k = divmod(i, 12)
                kind = "translation" if k < 3 else "rotation_matrix"
                name = "origin." + AXES[k] if k < 3 else BASIS[k - 3]
                detail = f"{field}.{kind}"
            elif field == "scale":
                bone, k = divmod(i, 3)
                kind, name, detail = "scale", "S" + AXES[k], "scale.blended"
            else:
                bone, kind, name, detail = 1, field, AXES[i], field
            unit = {"scale": "1", "rotation_matrix": "1", "euler": "rad"}.get(kind, "m")
            groups.setdefault(kind, []).append(len(columns))
            if detail != kind:
                groups.setdefault(detail, []).append(len(columns))
            columns.append((field, i, bone, name, unit))
    return columns, groups


COLUMNS, GROUPS = layout()
FACTORS = [0.01 if c[-1] == "m" else 1.0 for c in COLUMNS]


def expected_segments(selection=None):
    """An independent inventory catches segments omitted by *both* dumps."""
    with ASSET.open(encoding="utf-8") as stream:
        data = json.load(stream)
    segments = {}
    for primary in range(1400, 1500):
        pair = f"{primary}:0", f"{primary + 100}:1"
        if (pair[0] in data["clips"]) != (pair[1] in data["clips"]):
            raise ValueError(f"资产双轨不成对: {pair}")
        if pair[0] in data["clips"]:
            for mode in ("integer", "half"):
                last = data["clips"][pair[0]]["end"]
                segments[(mode, -1, -1, *pair)] = (0, int(last / STEPS[mode]) + 1)
    variants = data["gs_variants"]
    if len(segments) != 54 or len(variants) != 28 or {v["sub"] for v in variants} != set(range(30)) - {13, 23}:
        raise ValueError("hunter_data.json 缺少 27 扫描对或 28 组 gs_variants")
    if selection is not None:
        pairs = {k[3:] for k in segments}
        names = {int(s.split(":")[0]): pair for pair in pairs for s in pair}
        selected = {names[int(token)] for token in selection.split(",")}
        return {k: v for k, v in segments.items() if k[3:] in selected}
    for variant in variants:
        if not variant["phases"]:
            raise ValueError(f"gs_variants 缺少 phase: sub={variant['sub']}")
        for phase, item in enumerate(variant["phases"]):
            pair = tuple(item["clips"])
            if ("integer", -1, -1, *pair) not in segments:
                raise ValueError(f"phase 引用了扫描集外的双轨: {pair}")
            duration = data["clips"][pair[0]]["end"] - item["start"]
            extra = abs(int(item["blend_argument"] / 2))
            segments[("phase", variant["sub"], phase, *pair)] = (item["start"], int(duration / 2) + 1 + extra)
    if len(segments) != 106:
        raise ValueError("需要 52 个 phase 段")
    return segments


def order(key):
    return (tuple(STEPS).index(key[0]), *key[1:])


def check_numbers(values, where):
    for i, value in enumerate(values):
        if type(value) not in (int, float) or not -F32_MAX <= value <= F32_MAX:
            raise ValueError(f"{where}[{i}] 非有限、非数值或超出 f32 范围: {value!r}")


def decode_object(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError(f"重复 JSON 字段: {[k for k, n in Counter(k for k, _ in pairs).items() if n > 1]}")
    if "mode" not in obj or "index" not in obj:
        return obj

    # Compact each row during decoding, before json.load retains millions of
    # boxed numbers. Do not round to f32 a second time just to compare dumps.
    key = tuple(obj.get(k) for k in KEY)
    packed = array("d")
    for field, size in SIZES.items():
        values = obj.pop(field, None)
        if not isinstance(values, list) or len(values) != size:
            got = len(values) if isinstance(values, list) else "缺失或非数组"
            raise ValueError(f"{key} {field}: 需要 {size} 个分量，实际 {got}")
        check_numbers(values, f"{key} {field}")
        packed.extend(values)
    obj["values"] = packed
    return obj


def row_key(row, number):
    if not isinstance(row, dict):
        raise ValueError(f"frames[{number}] 不是帧对象")
    missing = [k for k in (*KEY, *CLOCK) if k not in row]
    if missing:
        raise ValueError(f"frames[{number}] 缺少字段: {', '.join(missing)}")
    key = tuple(row[k] for k in KEY)
    mode, sub, phase, clip, secondary, index = key
    if (not isinstance(mode, str) or mode not in STEPS or
            any(type(i) is not int for i in (sub, phase, index)) or index < 0 or
            not isinstance(clip, str) or not isinstance(secondary, str)):
        raise ValueError(f"frames[{number}] 帧键无效: {key}")
    for field in CLOCK[:3]:
        value = row[field]
        if type(value) not in (int, float) or not -F32_MAX <= value <= F32_MAX:
            raise ValueError(f"{key} {field} 需要有限数值，实际 {value!r}")
    for field in CLOCK[3:]:
        values = row[field]
        if not isinstance(values, list) or len(values) != 2:
            raise ValueError(f"{key} {field} 需要两轨数组")
        if field == "currentframe":
            check_numbers(values, f"{key} {field}")
        elif field == "active" and not all(type(x) is bool for x in values):
            raise ValueError(f"{key} active 需要布尔值")
        elif field == "events" and not all(isinstance(x, str) and x for x in values):
            raise ValueError(f"{key} events 需要非空字符串")
    return key


def load_dump(path):
    with path.open(encoding="utf-8") as stream:
        obj = json.load(stream, object_pairs_hook=decode_object)
    if not isinstance(obj, dict) or type(obj.get("version")) is not int or obj["version"] != 1:
        raise ValueError("需要 version=1 的 JSON 对象")
    if type(obj.get("checks")) is not int or obj["checks"] < 0:
        raise ValueError("checks 必须是非负整数")
    if obj.get("failures") != []:
        raise ValueError(f"failures 必须是 []，实际 {str(obj.get('failures'))[:500]}")
    if not isinstance(obj.get("frames"), list) or not obj["frames"]:
        raise ValueError("frames 必须是非空数组")
    rows = {}
    for number, row in enumerate(obj["frames"]):
        key = row_key(row, number)
        if key in rows:
            raise ValueError(f"frames[{number}] 重复帧键: {key}")
        rows[key] = row
    return rows, {"checks": obj["checks"], "frames": len(rows), "failures": []}


def inventory(rows, expected):
    counts = Counter(key[:-1] for key in rows)
    segments = counts.keys()
    problems = []
    for name, diff in (("缺段", expected.keys() - segments), ("多段或键错误", segments - expected.keys())):
        if diff:
            problems.append(f"{name} {len(diff)}，首段 {min(diff, key=order)}")
    previous = None
    for key in sorted(rows, key=order):
        segment, index = key[:-1], key[-1]
        row = rows[key]
        if segment not in expected:
            continue
        if row["step"] != STEPS[key[0]]:
            problems.append(f"{key} step 应为 {STEPS[key[0]]}，实际 {row['step']}")
        if index == 0:
            start, length = expected[segment]
            if counts[segment] != length:
                problems.append(f"{segment} 需要 {length} 帧，实际 {counts[segment]}")
        elif previous != (*segment, index - 1):
            problems.append(f"{key} 之前缺行，index 必须从 0 连续递增")
            break
        else:
            start = rows[previous]["currentframe"][0]
            if not rows[previous]["active"][0]:
                problems.append(f"{key} 主轨已结束却有后续帧")
        if row["frame"] != start:
            problems.append(f"{key} frame 不连续，应为 {start}，实际 {row['frame']}")
        if row["active"][0] and (*segment, index + 1) not in rows:
            problems.append(f"{key} 缺少主轨 inactive 结束帧")
        previous = key
        if len(problems) >= 5:
            break
    return problems


def location(a):
    return {k: a[k] for k in (*KEY, "frame", "sample")}


def numeric_diff(a, b, i, error):
    field, offset, bone, name, unit = COLUMNS[i]
    return {**location(a), "field": field, "offset": offset, "bone": bone, "component": name,
            "oracle": a["values"][i], "godot": b["values"][i], "abs_error": error, "unit": unit}


def clock_diffs(a, b):
    for field in CLOCK:
        if a[field] == b[field]:
            continue
        x, y = a[field], b[field]
        if isinstance(x, list):
            for track in (0, 1):
                if x[track] != y[track]:
                    yield {**location(a), "field": field, "track": track,
                           "oracle": x[track], "godot": y[track]}
        else:
            yield {**location(a), "field": field, "oracle": x, "godot": y}


class Metric:
    """Reduce one set of components once per frame, not once per bone."""

    def __init__(self, indices):
        self.indices = indices
        self.count = 0
        self.total = 0.0
        self.maximum = 0.0
        self.peak = None
        self.first = None
        self.over = dict.fromkeys(LIMITS, 0)
        self.first_over = dict.fromkeys(LIMITS)

    def add(self, a, b, errors):
        values = [errors[i] for i in self.indices]
        self.count += len(values)
        self.total += math.fsum(values)
        peak = max(values)
        if not peak:
            return
        if peak > self.maximum:
            self.maximum = peak
            self.peak = numeric_diff(a, b, self.indices[values.index(peak)], peak)
        if self.first is None:
            i = next(i for i in self.indices if errors[i])
            self.first = numeric_diff(a, b, i, errors[i])
        for name, limit in LIMITS.items():
            if peak > limit:
                self.over[name] += 1
                if self.first_over[name] is None:
                    i = next(i for i in self.indices if errors[i] > limit)
                    self.first_over[name] = numeric_diff(a, b, i, errors[i])

    def summary(self):
        return {"unit": COLUMNS[self.indices[0]][-1], "components": self.count,
                "max_abs_error": self.maximum, "mean_abs_error": self.total / self.count,
                "peak": self.peak, "first_difference": self.first,
                "frames_over": self.over, "first_over": self.first_over}


def empty_bins():
    return dict.fromkeys(GRADES, 0)


def measure(keys, oracle, godot, result):
    metrics = {name: Metric(indices) for name, indices in GROUPS.items()}
    frames = empty_bins()
    by_mode = {mode: empty_bins() for mode in STEPS}
    clips = {}
    clock = {"frames": 0, "mismatches": 0, "by_field": dict.fromkeys(CLOCK, 0), "first": None}
    first = first_over_exact = first_over_tight = peak = None
    for key in keys:
        a, b = oracle[key], godot[key]
        diffs = list(clock_diffs(a, b))
        if diffs:
            clock["frames"] += 1
            clock["mismatches"] += len(diffs)
            for diff in diffs:
                clock["by_field"][diff["field"]] += 1
            clock["first"] = clock["first"] or diffs[0]
            first = first or diffs[0]

        errors = [abs(x - y) * factor for x, y, factor in zip(a["values"], b["values"], FACTORS)]
        for metric in metrics.values():
            metric.add(a, b, errors)
        worst = max(errors)
        if worst and first is None:
            i = next(i for i, e in enumerate(errors) if e)
            first = numeric_diff(a, b, i, errors[i])
        if worst > LIMITS["exact"] and first_over_exact is None:
            i = next(i for i, e in enumerate(errors) if e > LIMITS["exact"])
            first_over_exact = numeric_diff(a, b, i, errors[i])
        if worst > LIMITS["tight"] and first_over_tight is None:
            i = next(i for i, e in enumerate(errors) if e > LIMITS["tight"])
            first_over_tight = numeric_diff(a, b, i, errors[i])
        if worst and (peak is None or worst > peak["abs_error"]):
            peak = numeric_diff(a, b, errors.index(worst), worst)

        grade = "fail" if diffs else next((g for g, limit in LIMITS.items() if worst <= limit), "fail")
        frames[grade] += 1
        by_mode[a["mode"]][grade] += 1
        pair = a["clip"], a["secondary"]
        if pair not in clips:
            clips[pair] = {"clip": pair[0], "secondary": pair[1], "grade": grade, "frames": empty_bins()}
        entry = clips[pair]
        entry["frames"][grade] += 1
        if GRADES.index(grade) > GRADES.index(entry["grade"]):
            entry["grade"] = grade

    clip_bins = empty_bins()
    for entry in clips.values():
        clip_bins[entry["grade"]] += 1
    result.update(frames=frames, by_mode=by_mode, clips=clip_bins, by_clip=[clips[k] for k in sorted(clips)],
                  clock=clock, first_difference=first, first_over_exact=first_over_exact,
                  first_over_tight=first_over_tight,
                  max_abs_error=peak["abs_error"] if peak else 0.0, peak=peak,
                  metrics={k: m.summary() for k, m in metrics.items()})
    if clock["frames"]:
        result["failures"].append(f"时钟/事件/激活状态不一致: {clock['frames']} 帧")
    if frames["visual"] or frames["fail"]:
        result["failures"].append(f"未达到 tight: visual={frames['visual']}，fail={frames['fail']}")


def compare(oracle_path, godot_path, selection=None):
    failures, inputs, dumps = [], {}, {}
    result = {"version": 1, "thresholds": LIMITS, "inputs": inputs, "failures": failures,
              "scope": "all-gs" if selection is None else f"clips:{selection}"}
    try:
        expected = expected_segments(selection)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        failures.append(f"资产清单或 clip 选择错误: {exc}")
        return result
    for side, path in (("oracle", oracle_path), ("godot", godot_path)):
        inputs[side] = {"path": str(path)}
        try:
            rows, meta = load_dump(path)
        except (OSError, ValueError, RecursionError) as exc:
            failures.append(f"{side}: {exc}")
            continue
        inputs[side].update(meta)
        if selection is not None:
            rows = {k: row for k, row in rows.items() if k[:-1] in expected}
        dumps[side] = rows
        failures.extend(f"{side}: {message}" for message in inventory(rows, expected))
    if len(dumps) != 2:
        return result

    a, b = dumps["oracle"], dumps["godot"]
    keys = sorted(a.keys() & b.keys(), key=order)
    segments = expected.keys() & {k[:-1] for k in keys}
    coverage = {"expected_segments": len(expected), "matched": len(keys),
                "matched_segments": len(segments),
                "phase_subs": len({k[1] for k in segments if k[0] == "phase"})}
    for side, missing in (("oracle", b.keys() - a.keys()), ("godot", a.keys() - b.keys())):
        coverage[f"missing_{side}"] = len(missing)
        if missing:
            first = min(missing, key=order)
            coverage[f"first_missing_{side}"] = dict(zip(KEY, first))
            failures.append(f"{side} 缺行 {len(missing)}，首个缺键: {first}")
    result["coverage"] = coverage
    if keys:
        measure(keys, a, b, result)
    else:
        failures.append("没有可对齐的帧")
    return result


def describe(diff):
    if diff is None:
        return "无"
    where = (f"{diff['mode']} {diff['clip']} + {diff['secondary']} "
             f"sub={diff['sub']} phase={diff['phase']} index={diff['index']} "
             f"frame={diff['frame']} sample={diff['sample']}")
    field = diff["field"]
    if "track" in diff:
        field += f"[{diff['track']}]"
    if "bone" in diff:
        field += f"[{diff['offset']}] 骨 {diff['bone']} {diff['component']}"
    text = f"{where}，{field}：{diff['oracle']!r} → {diff['godot']!r}"
    if "abs_error" in diff:
        text += f"，绝对误差 {diff['abs_error']:.9g} ({diff['unit']})"
    return text


def bins_row(name, bins):
    return f"|{name}|{sum(bins.values())}|" + "|".join(str(bins[g]) for g in GRADES) + "|"


def markdown(result):
    status = "失败" if result["failures"] else "通过"
    lines = ["# 大剑逐帧对比（v1）", "", f"**验收：{status}**，范围：`{result['scope']}`", ""]
    if result["scope"] != "all-gs":
        lines.append("- 局部诊断：仅比较选中双轨的 integer 和 half，不是全量验收。")
    for side, meta in result["inputs"].items():
        lines.append(f"- {side}：`{meta['path']}`，帧数 {meta.get('frames', '?')}，checks {meta.get('checks', '?')}")
    lines.extend(f"- {message}" for message in result["failures"])
    if "frames" not in result:
        return "\n".join(lines) + "\n"
    cov, clock = result["coverage"], result["clock"]
    lines += [
        "", f"对齐 {cov['matched']} 帧，覆盖段 {cov['matched_segments']}/{cov['expected_segments']}，"
        f"phase 子状态 {cov['phase_subs']}。Oracle 缺 {cov['missing_oracle']} 行，Godot 缺 {cov['missing_godot']} 行。",
        "", "## 分档", "",
        "只统计对齐行。每帧按最差分量互斥分档，clip 对跨模式取最差帧。"
        "exact ≤ 1e-7，tight ≤ 1e-5，visual ≤ 1e-3，其余 fail；超过 tight 即不通过。"
        "时钟、事件、激活状态必须严格相同，否则该帧直接 fail。",
        "", "|范围|总数|exact|tight|visual|fail|", "|---|---:|---:|---:|---:|---:|",
        *(bins_row(mode, bins) for mode, bins in result["by_mode"].items()),
        bins_row("全部帧", result["frames"]), bins_row("clip 对", result["clips"]),
        "", "## 首差与峰值", "",
        "顺序为 integer、half（各按主 ID）、phase（按 sub、phase），再按段内 index 从 0 起。"
        "frame 是 tick 前主轨时间，sample 是实际姿势取样时间，currentframe 为 tick 后两轨时间。"
        "两侧值按 Oracle → Godot 显示原始单位，索引从 0 起。",
        "", f"- 对齐行首个不一致（含档内差异）：{describe(result['first_difference'])}",
        f"- 首个数值超 exact：{describe(result['first_over_exact'])}",
        f"- 首个数值超 tight：{describe(result['first_over_tight'])}",
        f"- 最大绝对误差：{result['max_abs_error']:.9g}；{describe(result['peak'])}",
        f"- 时钟/事件/激活状态：{clock['frames']} 帧，{clock['mismatches']} 处；首差：{describe(clock['first'])}",
        "", "## 分量误差", "",
        "平移及根位移误差乘 0.01 转米，欧拉角为弧度，缩放和矩阵元素无量纲 (1)。"
        "rotation_matrix 为实际 basis 元素（含缩放），不换算角差。"
        "均值按全部标量计；每个阈值下每帧只计一次。汇总行与明细行重叠，不可相加。",
        "", "|类别|单位|标量数|最大绝对误差|平均绝对误差|超 exact 帧|超 tight 帧|超 visual 帧|",
        "|---|---|---:|---:|---:|---:|---:|---:|",
    ]
    for name, m in result["metrics"].items():
        counts = "|".join(str(m["frames_over"][g]) for g in LIMITS)
        lines.append(f"|{name}|{m['unit']}|{m['components']}|{m['max_abs_error']:.9g}|"
                     f"{m['mean_abs_error']:.9g}|{counts}|")
    lines += ["", "### 各类首差与峰值", ""]
    for name, m in result["metrics"].items():
        lines.append(f"- **{name}** 首差：{describe(m['first_difference'])}")
        for grade, diff in m["first_over"].items():
            if diff:
                lines.append(f"- **{name}** 首次超 {grade}：{describe(diff)}")
        if m["peak"]:
            lines.append(f"- **{name}** 峰值：{describe(m['peak'])}")
    lines += ["", "## 各 clip 对", "", "|双轨 / 最差档|总帧|exact|tight|visual|fail|",
              "|---|---:|---:|---:|---:|---:|"]
    for pair in result["by_clip"]:
        lines.append(bins_row(f"{pair['clip']} + {pair['secondary']} / {pair['grade']}", pair["frames"]))
    lines += ["", "## 边界", "",
              "这里只比较两份动画器输出，不验证自然 FSM 切点或实机精度。"
              "exact 是误差档，不保证位级相同。运算顺序、舍入或 VFPU 近似是否导致差异，"
              "需结合首差、反编译和运行时采样另行验证。"]
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("oracle", "godot", "out", "report"):
        parser.add_argument("--" + arg, type=Path, metavar="PATH", required=True)
    parser.add_argument("--clips", help="限制到指定的 GS 双轨（逗号分隔 ID），不含 phase")
    args = parser.parse_args()
    outputs = (args.out, args.report)
    for i, path in enumerate(outputs):
        for other in (args.oracle, args.godot, ASSET, Path(__file__), *outputs[:i]):
            if path.resolve() == other.resolve() or path.exists() and other.exists() and path.samefile(other):
                parser.error(f"输出路径冲突: {path} 与 {other}")
    result = compare(args.oracle, args.godot, args.clips)
    result["ok"] = not result["failures"]
    try:
        for path in outputs:
            path.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(result, ensure_ascii=False, allow_nan=False, indent=2) + "\n",
                            encoding="utf-8")
        args.report.write_text(markdown(result), encoding="utf-8")
    except OSError as exc:
        parser.exit(2, f"无法写入报告: {exc}\n")
    if result["failures"]:
        print("\n".join(result["failures"]), file=sys.stderr)
        return 1
    print(f"通过: {result['frames']}，最大绝对误差 {result['max_abs_error']:.9g}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
