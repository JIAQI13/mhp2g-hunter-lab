#!/usr/bin/env python3
"""Read-only comparison of exported packs with the local formats checkout."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import sys

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
from PIL import Image


def check(ok, message):
    if not ok:
        raise ValueError(message)


def tile_diff(png, raw, offset, meta):
    image, = tmh.decode_tmh(raw)
    x, y = offset
    w, h = image["width"], image["height"]
    check((w, h) == (meta["width"], meta["height"]), "tile dimensions")
    rgba = png.crop((x, y, x + w, y + h)).tobytes()
    ref = image["rgba"]
    check(rgba[3::4] == ref[3::4], "alpha mismatch")
    diff = max(abs(a - b) for a, b in zip(rgba, ref, strict=True))
    check(diff <= int(meta["clut_mode"] == 1), f"RGB mismatch {diff}")
    return diff


def check_texture(folder, part, raw):
    meta = part["texture"]
    name = f"hunter_{part['pack_id']}.png"
    check(meta["path"] == "res://assets/" + name, "resource path")
    image = folder / name
    check(hashlib.sha256(image.read_bytes()).hexdigest() == meta["sha256"], "PNG digest")
    with Image.open(image) as png:
        check(png.mode == "RGBA" and png.size == (meta["width"], meta["height"]), "PNG size/format")
        check(hashlib.sha256(png.tobytes()).hexdigest() == meta["rgba_sha256"], "RGBA digest")
        if "atlas" not in meta:
            return tile_diff(png, raw, (0, 0), meta)
        atlas = meta["atlas"]
        other = (ROOT / f"databin/{atlas['external_pack']:04d}.bin").read_bytes()
        offset = [0, 0]
        axis = atlas["axis"]
        offset[axis] = png.size[axis] // 2
        return max(tile_diff(png, raw, (0, 0), atlas["embedded_image"]),
                   tile_diff(png, other, offset, atlas["external_image"]))


def apply_chain(bones, index, stop, point, w=1):
    """Apply source SRTs from leaf to (but not including) the anchor."""
    while index != stop:
        check(0 <= index < len(bones), "missing chain anchor")
        b = bones[index]
        x, y, z = (v * s for v, s in zip(point, b.bind_scale, strict=True))
        sx, sy, sz = map(math.sin, b.bind_rot)
        cx, cy, cz = map(math.cos, b.bind_rot)
        y, z = cx*y - sx*z, sx*y + cx*z
        x, z = cy*x + sy*z, cy*z - sy*x
        x, y = cz*x - sz*y, sz*x + cz*y
        point = [u + w*v for u, v in zip((x, y, z), b.bind_pos)]
        index = b.parent
    return point


def check_head(part, bones, scale, data):
    check(part["slot"] == 2 and [b.index for b in bones] == list(range(7))
          and [b.parent for b in bones] == [-1, 0, 1, 2, 3, 4, 5], "2282 parent chain")
    pointers, _, span = data["sources"]["bone_mapping"][:3]
    check(struct.unpack_from("<I", bytes.fromhex(pointers["raw_hex"]), 8)[0] == 0x089B29E8
          and span["start"] == 1773468, "head table address")
    table = struct.unpack("<7h", bytes.fromhex(span["raw_hex"]))
    check(list(table) == part["source_mapped_bones"] == [-1, 10, 19, 20, 64, 65, 66], "head source map")
    check(part["mapped_bones"] == [-1, 10, 19, 20, 20, 20, 20], "head effective map")
    check(part["static_fold"]["mode"] == "static_parent_bind" and
          part["static_fold"]["dynamic_input"] is False, "head fold mode")
    inverses = []
    for i, bone in enumerate(part["bones"]):
        # Transform basis directions and origin separately. PSP's inverse uses
        # the transposed columns divided by their squared lengths.
        columns = []
        for j in range(4):
            basis = [float(j == k) for k in range(3)]
            full = apply_chain(bones, i, -1, basis, int(j == 3))
            columns.append([u / s for u, s in zip(full, scale, strict=True)])
            if table[i] >= 64:
                check(bone["static_anchor_source_bone"] == 3, "fold anchor")
                folded = apply_chain(bones, i, 3, basis, int(j == 3))
                rows = bone["static_parent_bind_rows"]
                check(max(abs(rows[k][j] - folded[k]) for k in range(3)) < 1e-8, "fold matrix")
        inv = []
        for column in columns[:3]:
            norm2 = sum(u*u for u in column)
            row = [u / norm2 for u in column]
            inv.append(row + [-sum(u*v for u, v in zip(row, columns[3]))])
        check(max(abs(inv[k][j] - bone["inverse_bind_rows"][k][j])
                  for k in range(3) for j in range(4)) < 1e-7, "source head inverse")
        inverses.append(inv)
    return inverses


def check_part(folder, part, data):
    raw = (ROOT / f"databin/{part['pack_id']:04d}.bin").read_bytes()
    pack = pac.MonsterPac.from_bytes(raw)
    check([pack.role(s) for s in pack.subs[:3]] == ["model", "skeleton", "texture"], "PAC roles")
    pm, sk, tx = (s.data for s in pack.subs[:3])
    ref = skeleton.parse(sk)
    for i, (b, bone) in enumerate(zip(ref.bones, part["bones"], strict=True)):
        check(b.index == part["source_runtime116_fields"][i] and b.parent == bone["parent"], "bone link")
        check(list(b.bind_scale + b.bind_rot + b.bind_pos) == bone.get("source_defaults", bone["defaults"]),
              "source bind")
    model = pmo_skin.read(pm)
    textures = {g.vg_rec: g.material for g in pmo.parse(pm).mesh_groups}
    head = part["pack_id"] == 2282
    if head:
        inverses = check_head(part, ref.bones, model.scale, data)
        counts = [0] * 7
        affected = set()
    triangles = vertices = 0
    for sid, (group, surface) in enumerate(zip(model.vgroups, part["surfaces"], strict=True)):
        tile = part["materials"][surface["material"]]["texture"]
        check(textures[sid] == tile, "material texture")
        indices = [face[k] for face in group.faces for k in ("v1", "v2", "v3")]
        check(indices == surface["indices"], "triangle order")
        triangles += len(group.faces)
        # formats uses /127 or /32767 on signed positions; undo that before
        # checking the original pipeline's /128 or /32768 and inverse bind.
        base = model.header[12]
        commands = pm[base + group.mesh_offset:base + group.vertex_offset]
        word = next(w for (w,) in struct.iter_unpack("<I", commands) if w >> 24 == 0x12)
        unit = (None, 127 / 128, 32767 / 32768, 1)[(word >> 7) & 3]
        for vid, (v, src, uv, row) in enumerate(zip(group.vertices, group.influences, surface["uvs"],
                                                   surface["vertices"], strict=True)):
            vertices += 1
            check([(b, w) for b, w in src if w] == [(a["source_bone"], a["weight"]) for a in row],
                  "source weights")
            xy = [v["u"], v["v"]]
            if "atlas" in part["texture"]:
                axis = part["texture"]["atlas"]["axis"]
                xy[axis] = (xy[axis] + tile) / 2
            check(xy == uv, "UV")
            pos = [v[k] / scale * unit for k, scale in zip("xyz", model.scale)] + [1.0]
            for a in row:
                b = a["source_bone"]
                check(a["bone"] == part["mapped_bones"][b], "bone map")
                inv = inverses[b] if head else part["bones"][b]["inverse_bind_rows"]
                point = [sum(x * y for x, y in zip(r, pos)) for r in inv[:3]]
                if head:
                    counts[b] += 1
                    if b >= 4:
                        point = apply_chain(ref.bones, b, 3, point)
                        affected.add((sid, vid))
                check(max(abs(x - y) for x, y in zip(point, a["local_bind"], strict=True)) < 1e-7,
                      "local bind")
    if head:
        info = part["static_fold"]
        check(counts == info["nonzero_by_source_bone"] == [0, 0, 35, 335, 11, 11, 6], "head weights")
        check(sum(counts[4:]) == info["folded_influences"] == data["validation"]["folded_head_influences"]
              and len(affected) == 11, "head coverage")
        check(len(data["producer_goldens"]) == 12, "pose count")
        for pose in data["producer_goldens"]:
            observed = {(s["surface"], s["vertex"]) for s in pose["samples"] if s["part"] == 2}
            check(affected <= observed, "missing special vertex sample")
    return vertices, triangles, check_texture(folder, part, tx)


def verify(folder):
    data = json.loads((folder / "hunter_appearance.json").read_bytes())
    check(len(data["parts"]) == 7 and [p["pack_id"] for p in data["parts"]] == data["selection"]["pack_ids"],
          "part selection")
    check(data["selection"]["pack_ids"] == [1920, 2027, 2282, 2636, 2971, 3288, 3408]
          and data["parts"][3]["texture"]["atlas"]["external_pack"] == 3945, "snow packs")
    rows = []
    for part in data["parts"]:
        try:
            rows.append(check_part(folder, part, data))
        except Exception as exc:
            raise ValueError(f"{folder.name} pack {part['pack_id']}: {exc}") from exc
    v, t, diff = zip(*rows)
    check((sum(v), sum(t)) == (data["validation"]["vertices"], data["validation"]["triangles"]), "counts")
    folds = data["validation"].get("folded_head_influences", 0)
    print(f"{folder.name}: OK, {sum(v)} vertices, {sum(t)} triangles, max RGB delta {max(diff)}, "
          f"alpha exact, {folds} folded head influences")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--formats", type=Path, required=True, help="MHFU-ModKit/formats checkout (ded92d8)")
    parser.add_argument("folder", type=Path, nargs="?", default=ROOT / "godot-hunter-lab/assets")
    args = parser.parse_args()
    decoder = args.formats.resolve() / "tools"
    check((decoder / "mhfu_model/pmo_skin.py").is_file(), "expected formats/tools/mhfu_model")
    sys.path.insert(0, str(decoder))
    from mhfu_model import pac, pmo, pmo_skin, skeleton, tmh
    verify(args.folder)
