#!/usr/bin/env python3
"""Offline seven-pack HunterView export. Adapted from 240f604:tools/export_hunter_appearance.py."""

import argparse
import hashlib
import io
import json
from pathlib import Path
import struct
import sys

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
ANIM = ROOT / "godot-hunter-lab/assets/hunter_data.json"
for site in (ROOT / "runtime/bulldrome-offline-venv/lib").glob("python*/site-packages"):
    sys.path.append(str(site))
import bulldrome_assets_probe as assets
import hunter_mesh_probe as mesh
import hunter_skin_probe as skin

world = assets.world
clip = assets.clip_parser
check = clip.require
identity = assets.identity
DEFAULT = (1920, 2027, 2282, 2636, 2971, 3288, 3408)
MAPS = {1: (1773460, [-1, 20]), 2: (1773468, [-1, 10, 19, 20, 64, 65, 66]),
        3: (1773492, [-1, 2, 9, 10, 11, 12, 15, 16, 19, 20]),
        4: (1773516, [-1, 10, 11, 12, 13, 14, 15, 16, 17, 18]),
        5: (1773536, [-1, 2, 9, 3, 4, 6, 7])}
POSES = ((1001, 0), (1, 0), (8, 10), (28, 12), (47, 8), (1401, 56),
         (1431, 24), (1420, 50), (1428, 24), (1404, 16), (1405, 22), (1406, 30))


def read_pack(eboot, pack):
    path = ROOT / f"databin/{pack:04d}.bin"
    raw = path.read_bytes()
    off = identity.eoff(0x08976D00) + pack * 20
    sha1 = hashlib.sha1(raw)
    check(sha1.digest() == eboot[off:off + 20], f"pack {pack}: EBOOT SHA1 mismatch")
    return raw, dict(path=str(path), sha256=assets.digest(raw), sha1=sha1.hexdigest(),
                     sha1_table=identity.span(identity.EBOOT, eboot, off, 20))


def mapping_sources(eboot):
    table = 1773556
    evidence = [identity.span(identity.EBOOT, eboot, table, 24)]
    for slot, (offset, mapping) in MAPS.items():
        ptr = struct.unpack_from("<I", eboot, table + slot * 4)[0]
        check(identity.eoff(ptr) == offset, "mapping pointer mismatch")
        check(list(struct.unpack_from(f"<{len(mapping)}h", eboot, offset)) == mapping,
              "bone mapping mismatch")
        evidence.append(identity.span(identity.EBOOT, eboot, offset, len(mapping) * 2))
    return evidence


def decode_tmh(raw):
    bank = assets.Tmh.from_bytes(raw)
    check(len(bank.images) == 1, "expected one image per TMH")
    image = bank.images[0]
    pixels = assets.Image.frombytes("RGBA", (image.width, image.height), image.decode(palette=0))
    return pixels, dict(width=image.width, height=image.height, mode=image.mode,
                        clut_mode=image.clut.mode if image.clut else None,
                        palette=0, swizzled=image.swizzled)


def texture(pack, slot, raw, materials, surfaces, external, files):
    pixels, meta = decode_tmh(raw)
    indices = [materials[s["material"]]["texture"] for s in surfaces]
    check(set(indices) <= ({0} if slot == 6 else {0, 1}), f"unsupported material textures {set(indices)}")
    if 1 in indices:
        check(external is not None, "material uses texture 1; supply the matching --tmh PACK")
        ext_id, other, other_meta = external
        check(other.size == pixels.size, "different atlas tile dimensions")
        # HunterView binds a single PNG per part. Split only along a non-wrapping axis.
        axis = next((i for i in (0, 1) if all(0 <= uv[i] < 1 for s in surfaces for uv in s["uvs"])), None)
        check(axis is not None, "both UV axes wrap; needs a per-material texture consumer")
        w, h = pixels.size
        atlas = assets.Image.new("RGBA", (2 * w, h) if axis == 0 else (w, 2 * h))
        atlas.paste(pixels, (0, 0))
        atlas.paste(other, (w, 0) if axis == 0 else (0, h))
        for surface, index in zip(surfaces, indices, strict=True):
            for uv in surface["uvs"]:
                uv[axis] = (uv[axis] + index) * 0.5
        meta["atlas"] = dict(axis=axis, external_pack=ext_id, external_image=other_meta,
                             embedded_image=meta.copy())
        pixels = atlas
    name = f"hunter_{pack}.png"
    buffer = io.BytesIO()
    pixels.save(buffer, format="PNG")
    files[name] = buffer.getvalue()
    return dict(meta, path="res://assets/" + name, width=pixels.width, height=pixels.height,
                sha256=assets.digest(files[name]), rgba_sha256=assets.digest(pixels.tobytes()))


def fold_head(programs, bones, mapping):
    # 088d17b0 case 2: 088d6704 inherits the parent matrix for special nodes.
    # Only bind locals are available here, not live head-node transforms.
    check(mapping == MAPS[2][1] and [b["parent"] for b in bones] == [-1, 0, 1, 2, 3, 4, 5],
          "unexpected special head chain")
    for i, bone in enumerate(bones):
        if mapping[i] < 64:
            continue
        parent = bone["parent"]
        anchor = bones[parent].get("static_anchor_source_bone", parent)
        prior = bones[parent].get("static_parent_bind_rows", world.identity_matrix())
        local = world.bind_word(programs, bone["defaults"])
        fold = world.multiply(prior, local)
        world.close(world.multiply(bones[anchor]["rest_rows"], fold), bone["rest_rows"], 1e-8)
        bone.update(static_parent_bind_rows=fold, static_anchor_source_bone=anchor)
        mapping[i] = mapping[anchor]
    return dict(mode="static_parent_bind", dynamic_input=False,
                rule="For each special node b: body[20] * bind[4] * ... * bind[b] * inverse_bind[b] * p.",
                evidence=[
                    "0x089b2a40[2] -> 0x089b29e8; sources.bone_mapping[2] contains seven signed shorts.",
                    "decomp/088d64dc.c:51-52,73-123: same node+0x116 lookup, different special 3x3 branch; not slot 2.",
                    "decomp/088d17b0.c:67-78: slot 2, count>4 passes node 4 (+0x940) body 20 (+0x2f10/+0x2ed0), calls 088d6704.",
                    "decomp/088d6704.c:26-27,47-67,101-102: direct body or inherited matrix with node+0x150, then node+0x10.",
                    "tools/hunter_skin_probe.py:139-155: bind locals from 08860054; source rest already includes inverse PMO scale."])


def part_data(slot, pack, eboot, programs, hunter, external, files):
    raw, source = read_pack(eboot, pack)
    pac = assets.Pac.from_bytes(raw)
    check(len(pac.entries) >= 3, "missing PMO/skeleton/TMH")
    source["members"] = [assets.source(pack, raw, off, size) for off, size in pac.table()]
    start = pac.table()[1][0]
    skeleton = clip.decode_skeleton(pac.entries[1], start)
    nodes = skeleton["nodes"]
    special_head = slot == 2 and len(nodes) == 7
    check(special_head or len(nodes) == (21, 2, 4, 10, 10, 7, 4)[slot], f"unexpected bone count {len(nodes)}")
    if slot == 0:
        for group in (0, 1):
            check(clip.binding_order(skeleton, group) == hunter["clips"][f"{1001+100*group}:{group}"]["bindings"],
                  "incompatible animation track order")
    resource = mesh.parse_pack(pack, eboot)
    rests, inverses, _ = skin.rest_hierarchy(programs, resource)
    bones, fields, mapping = [], [], []
    for i, node in enumerate(nodes):
        field = struct.unpack_from("<I", pac.entries[1], node["byte_range"][0] - start + 12)[0]
        check(field <= 65535 and -1 <= node["parent"] < i, "invalid runtime116 or parent")
        fields.append(field)
        if slot in MAPS:
            check(field < len(MAPS[slot][1]), "runtime116 outside slot map")
            mapping.append(MAPS[slot][1][field])
        else:
            mapping.append(i)
        bind = node["bind_components_S_R_T"]
        bone = dict(parent=node["parent"], defaults=bind, inverse_bind_rows=inverses[i], rest_rows=rests[i])
        if slot == 0:
            target = hunter["bones"][i]
            defaults = target["defaults"]
            check(target["parent"] == node["parent"] and bind[:6] == defaults[:6],
                  f"bone {i}: parent, scale or rotation differs from animator")
            if bind != defaults:
                # Retain actual source inverse/rest. Only the pose defaults target the animator.
                delta = max(abs(x - y) for x, y in zip(bind[6:], defaults[6:], strict=True))
                check(delta <= 1e-3, f"bone {i}: bind translation delta {delta} exceeds 0.001")
                bone.update(source_defaults=bind, defaults=defaults)
        bones.append(bone)
    source_map = mapping.copy()
    if special_head:
        check(pack == 2282 and len(pac.entries) == 3, "unverified seven-bone head or extra members")
        fold_info = fold_head(programs, bones, mapping)
    else:
        check(all(i < 64 for i in mapping), "unexpected special bone")
    model = assets.model_data(assets.Pmo.from_bytes(pac.entries[0]))
    materials = assets.plain(model["materials"])
    surfaces = []
    for g in model["groups"]:
        material = g["material_index"]
        check(isinstance(material, int) and 0 <= material < len(materials), "invalid material")
        positions = g["positions_ge_normalized"]
        check(g["morph_count"] == 1 and positions and g["triangles"], "morph or empty geometry")
        check(g["uvs"] and len(g["uvs"]) == len(positions), "missing UVs")
        vertices = []
        for pos, influences in zip(positions, g["influences"], strict=True):
            row = []
            for b, weight in influences:
                if weight == 0:
                    continue
                check(0 < weight <= 1 and 0 <= b < len(mapping) and 0 <= mapping[b] < (4 if slot == 6 else 21),
                      "invalid weight or unmapped weighted bone")
                point = world.transform(inverses[b], pos)
                if source_map[b] >= 64:
                    point = world.transform(bones[b]["static_parent_bind_rows"], point)
                row.append(dict(bone=mapping[b], source_bone=b, weight=weight, local_bind=point))
            check(sum(v["weight"] for v in row) == 1, "non-unit GE weights")
            vertices.append(row)
        surfaces.append(dict(material=material, vertices=vertices, uvs=[list(uv) for uv in g["uvs"]],
                             indices=[i for tri in g["triangles"] for i in tri]))
    check(surfaces, "empty PMO")
    tex = texture(pack, slot, pac.entries[2], materials, surfaces, external, files)
    part = dict(pack_id=pack, slot=slot, source=source, source_runtime116_fields=fields,
                mapped_bones=mapping, bones=bones, materials=materials, surfaces=surfaces, texture=tex)
    if special_head:
        counts = [0] * len(bones)
        for surface in surfaces:
            for row in surface["vertices"]:
                for v in row:
                    counts[v["source_bone"]] += 1
        fold_info.update(nonzero_by_source_bone=counts, folded_influences=sum(counts[4:]))
        part.update(source_mapped_bones=source_map, static_fold=fold_info)
    return part, (resource["bind_nodes"], model["groups"], inverses)


def reference_poses(programs, hunter, parts, originals):
    attach = hunter["weapon_attach"]
    nodes = parts[6]["bones"]
    local = [world.pose_word(programs, n["defaults"]) for n in nodes]
    local[0] = world.rotation(attach["Euler"])
    for i in range(3):
        for j in range(3):
            local[0][i][j] *= attach["display_scale"]
    for b, z in ((2, attach["weapon_node2_z_scale"]), (3, 1)):
        local[b] = skin.diagonal([1, 1, z])
        for i in range(3):
            local[b][i][3] = nodes[b]["defaults"][6 + i]
    for n, rows in zip(nodes, local, strict=True):
        n["drawn_local_rows"] = rows
    golden = []
    for primary, time in POSES:
        values = [b["defaults"][:] for b in hunter["bones"]]
        for group in (0, 1):
            track = hunter["clips"][f"{primary + 100 * group}:{group}"]
            for b, node in zip(track["bindings"], track["nodes"], strict=True):
                for channel in node["channels"]:
                    values[b][channel["component"]] = clip.sample(channel["keys"], time)
        values[1][6:9] = [0.0] * 3
        body, _ = skin.hierarchy(programs, originals[0][0], [world.pose_word(programs, v) for v in values],
                                 [v[:3] for v in values], [1] * 3, world.identity_matrix(), world.identity_matrix())
        parent = [row[:] for row in body[attach["bone"]]]
        origin = world.transform(parent, attach["translation"])
        for i in range(3):
            parent[i][3] = origin[i]
        weapon, _ = skin.hierarchy(programs, originals[6][0], local, [n["defaults"][:3] for n in nodes],
                                   [1] * 3, world.identity_matrix(), parent)
        if primary == 1001:
            _, inverse = skin.inverse_producer(programs, body[14], world.identity_matrix())
            mount = world.multiply(inverse, weapon[0])
            for i in range(3):
                mount[i][3] = 0.0
            visual = dict(kind="display_only_glove_binding", reference_primary=1001, reference_time=0,
                          hand_bone=14, hand_mount_rows=mount,
                          rule="hand_mount_rows is a raw reference only. HunterView derives grip and roll from gloves 14/18 and weapon geometry; back uses weapon_attachment.")
        samples = []
        for slot, (_, groups, inverses) in enumerate(originals):
            current = weapon if slot == 6 else body
            part = parts[slot]
            poses = {b: current[m] for b, m in enumerate(part["mapped_bones"]) if m >= 0}
            special = set()
            for b, bone in enumerate(part["bones"]):
                if "static_parent_bind_rows" in bone:
                    special.add(b)
                    poses[b] = world.multiply(poses[bone["parent"]], world.bind_word(programs, bone["defaults"]))
            for sid, group in enumerate(groups):
                ge = group["positions_ge_normalized"]
                vids = {0, len(ge) // 2, len(ge) - 1}
                if special:
                    vids.update(i for i, row in enumerate(group["influences"])
                                if any(w and b in special for b, w in row))
                for vid in sorted(vids):
                    expected = [0.0] * 3
                    for b, w in group["influences"][vid]:
                        if w:
                            transform = skin.render_producer(programs, inverses[b], poses[b])
                            point = world.transform(transform, ge[vid])
                            expected = [x + w * y for x, y in zip(expected, point)]
                    row = part["surfaces"][sid]["vertices"][vid]
                    points = [world.transform(current[v["bone"]], v["local_bind"]) for v in row]
                    actual = [sum(v["weight"] * p[k] for v, p in zip(row, points)) for k in range(3)]
                    check(max(abs(x - y) for x, y in zip(expected, actual)) < 1e-7, "skin sample mismatch")
                    samples.append(dict(part=slot, surface=sid, vertex=vid, position=expected))
        golden.append(dict(primary=primary, time=time, samples=samples))
    return visual, golden


def export(packs, tmh):
    eboot = (ROOT / identity.EBOOT).read_bytes()
    _, programs, semantics = assets.runtime_semantics(eboot)
    hunter_bytes = ANIM.read_bytes()
    hunter = json.loads(hunter_bytes)
    check(hunter["body_pack"] == 1877 and len(hunter["bones"]) == 21, "unexpected animator")
    eid = packs[6] - 3388
    check(3388 <= packs[6] < 3941, "slot 6 needs a weapon model pack, not an animation pack")
    type_off = identity.eoff(0x08975984) + eid
    check(eboot[type_off] == 0, f"pack {packs[6]}: weapon type {eboot[type_off]} is not type 0")
    sources = dict(eboot=dict(path=str(ROOT / identity.EBOOT), sha256=assets.digest(eboot)),
                   hunter_data=dict(path=str(ANIM), sha256=assets.digest(hunter_bytes)),
                   weapon_producer=identity.span(identity.EBOOT, eboot, identity.eoff(0x088D68B0), 7148),
                   weapon_type=identity.span(identity.EBOOT, eboot, type_off, 1),
                   format_decoder=dict(path=str(assets.VENDOR), pinned_commit=assets.COMMIT),
                   bone_mapping=mapping_sources(eboot), runtime=semantics,
                   consumers=[dict(path=str(p), sha256=assets.digest(p.read_bytes()))
                              for p in (ROOT / f"decomp/{n}.c" for n in ("08860054", "088d17b0", "088d64dc", "088d6704"))],
                   exporter=dict(path=str(Path(__file__).resolve()), sha256=assets.digest(Path(__file__).read_bytes())))
    external = None
    if tmh is not None:
        check(3941 <= tmh <= 3948, "expected an external appearance TMH (3941..3948)")
        raw, sources["external_tmh"] = read_pack(eboot, tmh)
        external = (tmh, *decode_tmh(raw))
    parts, originals, files = [], [], {}
    for slot, pack in enumerate(packs):
        try:
            part, original = part_data(slot, pack, eboot, programs, hunter, external, files)
        except Exception as exc:
            raise ValueError(f"slot {slot}, pack {pack}: {exc}") from exc
        parts.append(part)
        originals.append(original)
    visual, golden = reference_poses(programs, hunter, parts, originals)
    surfaces = [s for part in parts for s in part["surfaces"]]
    stats = dict(vertices=sum(len(s["vertices"]) for s in surfaces),
                 triangles=sum(len(s["indices"]) // 3 for s in surfaces),
                 sha1_identities=7 + int(external is not None), textures=len(files))
    if tuple(packs) == DEFAULT:
        check((stats["vertices"], stats["triangles"]) == (3830, 3316), "training geometry changed")
        check(tmh == 3945, "training set requires appearance texture 3945")
    selection = dict(pack_ids=packs, equipment_id=eid, weapon_type=0,
                     label="/".join(map(str, packs[:6])) + f" + {packs[6]}", live_equipment_identity=None)
    data = dict(schema_version=1, display_scale=0.01, axis_conversion="none", selection=selection,
                sources=sources, parts=parts, weapon_attachment=hunter["weapon_attach"], visual_binding=visual,
                producer_goldens=golden, validation=stats,
                limits=["Explicit packs, not a live save identity. Type 0 display only; no gameplay edits.",
                        "Pose defaults target animator 1877. Any small slot0 translation differences are preserved in source_defaults; inverse binds use the source.",
                        "Palette 0. Optional atlas remaps UVs for the single-PNG view. No GE lighting/visibility emulation.",
                        "Float64 offline pose samples before hand/back display adjustments, not PSP frame captures."])
    if "static_fold" in parts[2]:
        stats["folded_head_influences"] = parts[2]["static_fold"]["folded_influences"]
        data["limits"].append("2282 nodes 4..6 use static bind locals under body bone 20. No live secondary motion is supplied or reproduced.")
    files["hunter_appearance.json"] = (json.dumps(data, allow_nan=False, separators=(",", ":")) + "\n").encode()
    return data, files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="new staging directory; never overwrites assets")
    parser.add_argument("--packs", type=int, nargs=7, default=DEFAULT, metavar="ID", help="slots 0..6 in order")
    parser.add_argument("--tmh", type=int, default=3945, help="external appearance texture pack for material texture 1")
    args = parser.parse_args()
    try:
        target = args.out
        check(not target.exists() and not target.is_symlink(), "output exists; choose a new --out")
        packs = list(args.packs)
        check(len(set(packs)) == 7 and all(0 <= p <= 9999 for p in packs), "invalid/duplicate model IDs")
        data, files = export(packs, args.tmh)
        target.mkdir(parents=True)
        for name, raw in files.items():
            with (target / name).open("xb") as f:
                f.write(raw)
    except (OSError, ValueError, KeyError, IndexError) as exc:
        parser.error(str(exc))
    print(json.dumps(dict(output=str(target), packs=packs, **data["validation"],
                          poses=len(data["producer_goldens"]),
                          checked_samples=sum(len(g["samples"]) for g in data["producer_goldens"]),
                          aligned_slot0_bones=sum("source_defaults" in b for b in data["parts"][0]["bones"]),
                          atlas_slots=[p["slot"] for p in data["parts"] if "atlas" in p["texture"]],
                          training_set=tuple(packs) == DEFAULT)))


if __name__ == "__main__":
    main()
