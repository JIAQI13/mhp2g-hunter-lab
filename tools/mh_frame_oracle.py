#!/usr/bin/env python3
"""Offline paired GS pose oracle. See analysis/frame_exact_spec.md for the ABI."""
import argparse
import json
import math
import struct
from bisect import bisect_left
from functools import lru_cache
from pathlib import Path

DATA = Path(__file__).resolve().parents[1] / "godot-hunter-lab/assets/hunter_data.json"
FLOAT = struct.Struct("<f")
WORD = struct.Struct("<I")
ROT = FLOAT.unpack(WORD.pack(0x39C90FDB))[0]
ZERO = (0., 0., 0.)


def f(x):
    return FLOAT.unpack(FLOAT.pack(x))[0]


def mul(x, y):
    return f(x * y)


def dot(a, b):
    return f(f(mul(a[0], b[0]) + mul(a[1], b[1])) + mul(a[2], b[2]))


def cross(a, b):
    return tuple(f(mul(a[i], b[j]) - mul(b[i], a[j]))
                 for i, j in ((1, 2), (2, 0), (0, 1)))


def unit(v):
    d = dot(v, v)
    inv = f(1 / math.sqrt(d)) if d else 0.
    # vpfxd 0xde0000ff before vscl.t at 0885fe60/8c/cc.
    return tuple(max(-1., min(1., mul(x, inv))) for x in v)


def mix(target, old, w):
    return tuple(f(mul(a, w) + mul(b, f(1 - w))) for a, b in zip(target, old))


def reciprocal(dt):
    return f(1. / dt)


def lut_reciprocal(path):
    """Optional PPSSPP interpreter sensitivity test, not a hardware capture.

    Positive s16 intervals have exactly zero interpolation fraction in the
    17-bit index of MIPSVFPUUtils.cpp:1512-1544; only the left entry matters.
    """
    table = path.read_bytes()
    if len(table) != 262144:
        raise ValueError("expected vfpu_rcp_lut.dat (262144 bytes)")

    @lru_cache(None)
    def lookup(dt):
        if not 0 < dt <= 32767 or dt != int(dt):
            raise ValueError("LUT mode requires positive integral s16 intervals")
        bits = WORD.unpack(FLOAT.pack(dt))[0]
        mant = bits & 0x7fffff
        correction = struct.unpack_from("b", table, (mant >> 6) * 2)[0]
        base = 0x3e800000 + (((1 << 47) // (0x800000 + mant)) & ~3)
        value = (base + correction // 16) & ~3
        return FLOAT.unpack(WORD.pack(value + 0x3f800000 - (bits - mant)))[0]
    return lookup


def polynomial(x, r, v0, v1, out0, in1):
    # 08862fd8:17-47. Don't reassociate into powers of normalized time.
    r2, x2 = mul(r, r), mul(x, x)
    a = mul(x2, r)
    b = mul(mul(x2, x), r2)
    c = mul(mul(2., b), r)
    d = mul(mul(3., x2), r2)
    terms = (mul(v0, f(f(1. + c) - d)), mul(v1, f(d - c)),
             mul(out0, f(f(f(b - a) - a) + x)), mul(in1, f(b - a)))
    return f(f(f(terms[0] + terms[1]) + terms[2]) + terms[3])


class Channel:
    def __init__(self, channel, rcp):
        self.slot = channel["component"]
        self.factor = ROT if 3 <= self.slot <= 5 else 1/16

        def raw(value):
            n = round(value / self.factor)
            if not -32768 <= n <= 32767 or n * self.factor != value:
                raise ValueError(f"not a reversible s16 value: {value}")
            return n

        # Invert export_hunter_godot.py normalization before rounding to f32.
        self.keys = [(raw(v), t, raw(i), raw(o)) for v, t, i, o in channel["keys"]]
        self.times = [k[1] for k in self.keys]
        if not self.times or any(not 0 <= t <= 32767 or t != int(t) for t in self.times):
            raise ValueError("expected nonempty s16 timeline")
        if any(a >= b for a, b in zip(self.times, self.times[1:])):
            raise ValueError("non-increasing key time")
        self.inverses = [rcp(b - a) for a, b in zip(self.times, self.times[1:])]

    def at(self, t):
        # 08863660:13-55 / 088630c8:13-22 / 08863190:18-28
        j = bisect_left(self.times, t)
        if j == len(self.keys):
            v = self.keys[-1][0]
        elif j == 0 or self.times[j] == t:
            v = self.keys[j][0]
        else:
            v0, t0, _, out0 = self.keys[j-1]
            v1, _, in1, _ = self.keys[j]
            v = polynomial(f(t - t0), self.inverses[j-1], v0, v1, out0, in1)
        return mul(v, self.factor)


def rotation(angles):
    # 088632d0:39-81. VFPU takes quarter turns. libm is a scalar approximation.
    turns = [mul(a, f(2 / math.pi)) for a in angles]
    sx, sy, sz = [f(math.sin(t * (math.pi / 2))) for t in turns]
    cx, cy, cz = [f(math.cos(t * (math.pi / 2))) for t in turns]
    a, b = mul(sy, cz), mul(sy, sz)
    return ((mul(cz, cy), mul(sz, cy), -sy),
            (f(mul(a, sx) - mul(sz, cx)), f(mul(cz, cx) + mul(b, sx)), mul(sx, cy)),
            (f(mul(sx, sz) + mul(a, cx)), f(mul(b, cx) - mul(sx, cz)), mul(cy, cx)))


def blend(new, old, w):
    # 0885fc94 + 0885fe3c: two weighted columns, not quaternion slerp.
    x, y = [unit(mix(new[i], old[i], w)) for i in (1, 2)]
    z = unit(cross(x, y))
    return (mix(new[0], old[0], w), x, cross(z, x), z)


def compose(parent, local):
    rows = tuple(zip(*parent[1:]))
    t = tuple(f(dot(row, local[0]) + p) for row, p in zip(rows, parent[0]))
    return (t, *(tuple(dot(row, col) for row in rows) for col in local[1:]))


def flat(rows):
    return [x for row in rows for x in row]


class Pair:
    """Single schedule only after proving both bindings have the same clock."""
    def __init__(self, data, primary, rcp):
        self.names = (f"{primary}:0", f"{primary+100}:1")
        self.parents = [b["parent"] for b in data["bones"]]
        self.defaults = [tuple(map(f, b["defaults"])) for b in data["bones"]]
        if len(self.parents) != 21 or any(not -1 <= p < i for i, p in enumerate(self.parents)):
            raise ValueError("expected 21 parent-first bones")
        self.nodes = {}
        clocks = set()
        for name in self.names:
            clip = data["clips"][name]
            if len(clip["bindings"]) != len(clip["nodes"]):
                raise ValueError(f"{name}: inconsistent node count")
            last = 0
            for bone, node in zip(clip["bindings"], clip["nodes"]):
                if bone in self.nodes:
                    raise ValueError(f"{name}: overlapping binding {bone}")
                channels = [Channel(c, rcp) for c in node["channels"]]
                self.nodes[bone] = channels
                for ch in channels:
                    last = max(last, ch.times[-1])
            if last != clip["end"]:
                raise ValueError(f"{name}: bad end metadata")
            clocks.add((last, clip["loop"], f(clip["loop_start"])))
        if len(clocks) != 1 or set(self.nodes) != set(range(21)):
            raise ValueError(f"{primary}: unsupported split clock or incomplete pair")
        self.end, self.loop, self.restart = clocks.pop()

    def components(self, bone, t):
        v = list(self.defaults[bone])
        for ch in self.nodes[bone]:
            v[ch.slot] = ch.at(t)
        if v[:3] != [1., 1., 1.]:
            raise ValueError("non-unit scale outside hunter oracle scope")
        return v

    def pose(self, t):
        v = [self.components(i, int(t)) for i in range(21)]
        return v, [(c[6:9], *rotation(c[3:6])) for c in v]

    def delta(self, t0, t1):
        # 0885f8e0, 0885ffb4: continuous, not the truncated pose consumer.
        if t0 < 0:
            t0, t1 = 0., f(t1 - t0)
        a, b = self.components(1, t0), self.components(1, t1)
        return [f(b[i] - a[i]) for i in (6, 7, 8)]

    def segment(self, mode, step, sub=-1, phase=-1, start=0, argument=0, prior=None):
        """Bounded 088637bc schedule: emit the first inactive tick as well."""
        n = abs(int(argument / 2))
        count = n + 1 if n else 0
        inc = u = f(1 / count) if count else 0.
        if count:
            old, old_t = prior
            _, snapshot = old.pose(old_t)
            old_delta = old.delta(old_t, f(old_t + step))
        t = f(start)
        for index in range(count + int(self.end / step) + 2):
            nxt = f(t + step)
            done = index >= count and nxt > self.end
            sample = int(self.end if done else t)
            values, matrices = self.pose(sample)
            if index < count:
                w = polynomial(u, 1., 0., 1., 0., 0.)
                matrices = [blend(a, b, w) for a, b in zip(matrices, snapshot)]
                delta = mix(self.delta(t, nxt), old_delta, w) if argument > 0 else ZERO
                u = f(u + inc)
                after = nxt if index + 1 == count else t
                event = "blend"
            else:
                delta = self.delta(f(t - step), t)
                if done:
                    after = self.restart if self.loop else self.end
                    event = "loop_reset_no_overshoot" if self.loop else "end"
                else:
                    after, event = nxt, "sample_then_advance"
            matrices[1] = (ZERO, *matrices[1][1:])
            world = []
            for parent, local in zip(self.parents, matrices):
                world.append(compose(world[parent], local) if parent >= 0 else local)
            yield dict(mode=mode, sub=sub, phase=phase, index=index,
                       clip=self.names[0], secondary=self.names[1], step=step,
                       frame=t, sample=sample, currentframe=[after]*2,
                       events=[event]*2, active=[not done]*2, channels=flat(values),
                       root=values[1][6:], root_delta=delta, scale=flat(v[:3] for v in values),
                       local=flat(flat(m) for m in matrices), world=flat(flat(m) for m in world))
            t = after
            if done:
                return t
        raise RuntimeError(f"no end for {self.names}")


def frames(data, ids, all_gs, rcp):
    @lru_cache(None)
    def pair(primary):
        return Pair(data, primary, rcp)

    for mode, step in (("integer", 1.), ("half", .5)):
        for primary in sorted(ids):
            yield from pair(primary).segment(mode, step)
    if all_gs:
        variants = sorted(data["gs_variants"], key=lambda v: v["sub"])
        if ([v["sub"] for v in variants] != [i for i in range(30) if i not in (13, 23)]
                or sum(len(v["phases"]) for v in variants) != 52):
            raise ValueError("unexpected GS phase coverage")
        for v in variants:
            prior = (pair(1001), 0.)
            for i, p in enumerate(v["phases"]):
                clip = pair(p["primary"])
                if p["primary"] not in ids or list(clip.names) != p["clips"]:
                    raise ValueError(f"bad phase pairing: {p}")
                end = yield from clip.segment("phase", 2., v["sub"], i, p["start"],
                                              p["blend_argument"], prior)
                prior = (clip, end)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    selection = ap.add_mutually_exclusive_group(required=True)
    selection.add_argument("--all-gs", action="store_true", help="all pairs and phase sequences")
    selection.add_argument("--clips", help="comma-separated IDs (either member selects a pair)")
    ap.add_argument("--data", type=Path, default=DATA)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--rcp-lut", type=Path, help="optional PPSSPP vfpu_rcp_lut.dat")
    args = ap.parse_args()
    if args.out.resolve() in {path.resolve() for path in (DATA, args.data, args.rcp_lut, Path(__file__)) if path}:
        ap.error("output must not overwrite the source or input data")
    data = json.loads(args.data.read_text())
    clips = data["clips"]
    if args.all_gs:
        ids = {i for i in range(1400, 1500) if f"{i}:0" in clips}
        if len(ids) != 27 or ids != {i-100 for i in range(1500, 1600) if f"{i}:1" in clips}:
            ap.error("unexpected GS set")
    else:
        ids = set()
        for token in args.clips.split(","):
            try:
                num = int(token)
            except ValueError:
                ap.error(f"invalid ID: {token}")
            if f"{num}:0" in clips:
                ids.add(num)
            elif f"{num}:1" in clips:
                ids.add(num-100)
            else:
                ap.error(f"unknown ID: {num}")
    rcp = lut_reciprocal(args.rcp_lut) if args.rcp_lut else reciprocal
    args.out.parent.mkdir(parents=True, exist_ok=True)
    counts = {}
    with args.out.open("w") as out:
        out.write('{"version":1,"frames":[\n')
        for i, row in enumerate(frames(data, ids, args.all_gs, rcp)):
            counts[row["mode"]] = counts.get(row["mode"], 0) + 1
            if i:
                out.write(",\n")
            out.write(json.dumps(row, separators=(",", ":"), allow_nan=False))
        out.write('],"checks":%d,"failures":[],"reciprocal":"%s"}\n' %
                  (sum(counts.values()), "ppsspp-lut" if args.rcp_lut else "f32"))
    print(f"{len(ids)} pairs, {counts} -> {args.out}")


if __name__ == "__main__":
    main()
