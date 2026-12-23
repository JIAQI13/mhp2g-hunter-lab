#!/usr/bin/env python3
"""Offline conversion of Wen Eriksen's Desert Mercenary Woman (CC BY 4.0)."""

import argparse
import hashlib
import json
import math
import struct
import zipfile
from pathlib import Path

from mercenary_cut import cut


def source(archive):
    """This is a fit to one specific sculpture, not a general glTF importer."""
    doc = json.loads(archive.read("scene.gltf"))
    data = archive.read("scene.bin")
    if hashlib.sha256(data).hexdigest() != "e59122344f6457204f2850993d4dcbb58a0f54b1e6603fb43203a4f7f0e018f3":
        raise ValueError("Unexpected mesh: landmarks only match the documented Sketchfab download")

    def block(index):
        a = doc["accessors"][index]
        v = doc["bufferViews"][a["bufferView"]]
        offset = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        return memoryview(data)[offset:offset + a["count"] * v.get("byteStride", 4)]

    vertices, faces = [], []
    for mesh in doc["meshes"]:
        part, = mesh["primitives"]
        attr = part["attributes"]
        uv = block(attr["TEXCOORD_0"])
        if any(uv != block(attr[f"TEXCOORD_{i}"]) for i in (1, 2, 3)):
            raise ValueError("Cannot merge distinct texture coordinates")
        start = len(vertices)
        points = struct.iter_unpack("<3f", block(attr["POSITION"]))
        normals = struct.iter_unpack("<3f", block(attr["NORMAL"]))
        vertices.extend(p + n + t for p, n, t in zip(points, normals, struct.iter_unpack("<2f", uv)))
        faces.extend((a + start, b + start, c + start)
                     for a, b, c in struct.iter_unpack("<3I", block(part["indices"])))
    return doc, vertices, faces


def simplify(vertices, faces):
    """Collapse connected edges within a cell. Never bridge the skirt/legs or hair/arms.

    One topology for geometry, another for per-chart UVs. All UV copies of a
    point share the same final position, normal and skin weights.
    """
    parent = list(range(len(vertices)))
    charts = parent.copy()

    def root(table, i):
        while table[i] != i:
            table[i] = table[table[i]]
            i = table[i]
        return i

    coords, cells = {}, []
    for i, v in enumerate(vertices):
        parent[i] = coords.setdefault(v[:3], i)
        # Rotate source +X to hunter +Z. Retain more detail on hands and face.
        x, y, z = -v[2]*1000, v[1]*1000, v[0]*1000
        fine = y > 345 or (y > -45 and y < 110 and abs(x) > 153)
        size = 3.8 if fine else 6.8
        cells.append((size, round(x / size), round(y / size), round(z / size)))
    del coords
    for a, b, c in faces:
        for i, j in ((a, b), (b, c), (c, a)):
            if cells[i] == cells[j]:
                parent[root(parent, i)] = root(parent, j)
                charts[root(charts, i)] = root(charts, j)
    del cells
    # Accumulate only vertices referenced by surviving body parts.
    sums, tex = {}, {}
    for i in sorted({i for face in faces for i in face}):
        p, t = root(parent, i), root(charts, i)
        parent[i], charts[i] = p, t
        v = vertices[i]
        row = sums.setdefault(p, [0.0] * 7)
        for k in range(6):
            row[k] += v[k]
        row[6] += 1
        uv = tex.setdefault(t, [0.0, 0.0, 0])
        uv[0] += v[6]
        uv[1] += v[7]
        uv[2] += 1

    points, normals, pixels, indices = [], [], [], []
    welded, split, seen = {}, {}, set()
    for face in faces:
        a, b, c = (parent[i] for i in face)
        if a == b or b == c or a == c:
            continue
        key = tuple(sorted((a, b, c)))
        if key in seen:
            continue
        seen.add(key)
        for i in face:
            p, t = parent[i], charts[i]
            if p not in welded:
                welded[p] = len(points)
                x, y, z, nx, ny, nz, count = sums[p]
                points.append((-z * 1000 / count, y * 1000 / count, x * 1000 / count))
                normals.append((-nz, ny, nx))
            if t not in split:
                split[t] = len(pixels)
                u, v, count = tex[t]
                pixels.append((welded[p], u / count, v / count))
            indices.append(split[t])
    return points, normals, pixels, indices


def adjacency(points, pixels, indices):
    links = [set() for _ in points]
    for i in range(0, len(indices), 3):
        a, b, c = (pixels[k][0] for k in indices[i:i+3])
        links[a].update((b, c))
        links[b].update((a, c))
        links[c].update((a, b))
    return links


# Same +Z-facing, metre A-pose as AnimeAvatar. The sculpt itself has a
# rotated waist, bent elbows, staggered feet and a fist around the old prop.
TRUNK = [
    ("Hips", "", (0, .947, 0)),
    ("Spine", "Hips", (0, 1.080, 0)),
    ("Chest", "Spine", (0, 1.232, 0)),
    ("UpperChest", "Chest", (0, 1.343, -.010)),
    ("Neck", "UpperChest", (0, 1.430, -.020)),
    ("Head", "Neck", (0, 1.545, 0)),
]
LIMBS = [
    ("Shoulder", "UpperChest", (.040, 1.399, -.020)),
    ("UpperArm", "Shoulder", (.180, 1.419, -.020)),
    ("LowerArm", "UpperArm", (.400, 1.254, -.020)),
    ("Hand", "LowerArm", (.608, 1.098, -.020)),
    ("UpperLeg", "Hips", (.098, .914, 0)),
    ("LowerLeg", "UpperLeg", (.098, .490, .015)),
    ("Foot", "LowerLeg", (.098, .092, 0)),
    ("Toes", "Foot", (.098, .030, .145)),
]
SIDES = {"Left": 1, "Right": -1}
RIG = TRUNK + [
    (side + name, parent if parent in ("UpperChest", "Hips") else side + parent, (sign*x, y, z))
    for side, sign in SIDES.items() for name, parent, (x, y, z) in LIMBS
]
REST = {name: pos for name, _, pos in RIG}
ARMS = {
    "Left": [(110, 292, 20), (158, 167, 0), (207, 64, 3), (225, 26, 10)],
    "Right": [(-35, 279, 57), (-97, 173, 70), (-169, 100, 120), (-208, 67, 142)],
}
LEGS = {
    "Left": [(82, 30, 25), (68, -156, 16), (64, -415, -39)],
    "Right": [(-29, 38, 90), (-50, -157, 107), (-96, -415, 91)],
}


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    i, j, k = b
    return y*k - z*j, z*i - x*k, x*j - y*i


def unit(v):
    length = math.hypot(*v)
    return tuple(x / length for x in v) if length else (0, 1, 0)


def segment(a, b, start, end):
    """Untwist the limb with the shortest rotation and fit its length only."""
    u, v = unit(sub(b, a)), unit(sub(end, start))
    axis = cross(u, v)
    divisor = 1 + sum(x*y for x, y in zip(u, v))
    stretch = math.dist(start, end) / math.dist(a, b) - .0017

    def fit(point):
        p = sub(point, a)
        d = sum(x*y for x, y in zip(p, u)) * stretch
        r = cross(axis, p)
        t = cross(axis, r)
        return tuple(start[i] + (p[i] + r[i] + t[i]/divisor)*.0017 + d*v[i] for i in range(3))
    return fit


def smooth(start, end, x):
    t = max(0, min(1, (x-start) / (end-start)))
    return t*t*(3-2*t)


def yaw(x, z, angle):
    c, s = math.cos(angle), math.sin(angle)
    return c*x - s*z, s*x + c*z


def torso(point):
    x, y, z = point
    # Recenter each cross-section without twisting the face with the chest.
    waist = smooth(30, 170, y)
    head = smooth(255, 370, y)
    dx = 25 + 10*waist - 3*head
    dz = 55 + 12*waist - 25*smooth(175, 315, y)
    x, z = yaw(x - dx, z - dz, .48 - .19*waist - .19*head)
    z = z*.0017 - .01*head
    # The back mount is at -19 cm from the chest. Comb long locks down
    # against the back instead of moving the shared weapon mount.
    if z < -.086:
        z = -.086 + .052*math.tanh((z + .086)/.075)
    return x*.0017, .867 + y*.00167, z


def curl(point):
    # Wrap the open left hand around the shaft. The source has no separate
    # digits to rig. Preserve thickness on both sides of the bend.
    x, y, z = point
    if y >= 26:
        return point
    angle = (26 - y) / 25
    radius = x - 195
    return 195 + radius*math.cos(angle), 26 - radius*math.sin(angle), z


def shoe(side):
    ankle = LEGS[side][-1]
    origin = REST[side + "Foot"]
    angle, height = (.45, 84) if side == "Left" else (.07, 80)

    def fit(point):
        x, y, z = sub(point, ankle)
        x, z = yaw(x, z, angle)
        return origin[0] + .0017*x, origin[1] + .119*y/height, .0018*z
    return fit


def fitting():
    fits = {name: torso for name, _, _ in TRUNK}
    for side, sign in SIDES.items():
        fits[side + "Shoulder"] = torso
        fits[side + "Foot"] = fits[side + "Toes"] = shoe(side)
        for chain, names in [(ARMS[side], ["UpperArm", "LowerArm", "Hand"]),
                             (LEGS[side], ["UpperLeg", "LowerLeg", "Foot"])]:
            keys = [side + name for name in names]
            targets = [REST[key] for key in keys]
            if names[-1] == "Hand":
                # AnimeAvatar's palm lies 9 cm beyond the wrist along the forearm.
                targets.append((sign*.680, 1.044, -.020))
            for key, a, b, start, end in zip(keys, chain, chain[1:], targets, targets[1:]):
                fits[key] = segment(a, b, start, end)
    hand = fits["LeftHand"]
    fits["LeftHand"] = lambda p: hand(curl(p))
    return fits


def region(points, links, seed, ceiling):
    """Flood fill below a horizontal cut, independent of UV seams."""
    first = min(range(len(points)), key=lambda i: math.dist(points[i], seed))
    seen, todo = {first}, [first]
    while todo:
        for j in links[todo.pop()]:
            if j not in seen and points[j][1] < ceiling:
                seen.add(j)
                todo.append(j)
    return seen


def blend(a, b, t):
    if t <= 0:
        return a
    if t >= 1:
        return b
    return {k: a.get(k, 0)*(1-t) + b.get(k, 0)*t for k in dict.fromkeys((*a, *b))}


def chain_weights(names, transitions, y):
    weights = {names[0]: 1}
    for name, (a, b) in zip(names[1:], transitions):
        weights = blend(weights, {name: 1}, smooth(a, b, y))
    return weights


def influences(points, links):
    arms = {s: region(points, links, ARMS[s][2], 240) for s in SIDES}
    heels = {s: region(points, links, LEGS[s][2], -300) for s in SIDES}
    hair = region(points, links, (36, 195, -130), 280)
    if (arms["Left"] & arms["Right"] or hair & (arms["Left"] | arms["Right"])
            or heels["Left"] & heels["Right"] or len(hair) < 7000):
        raise ValueError("Limb or hair segmentation failed")
    for i, (x, y, z) in enumerate(points):
        if y < 80 and i not in arms["Left"] and i not in arms["Right"]:
            legs = []
            # The skirt is fused to the thighs but free below the knees.
            # Soften the rear panel's left/right division over its full width.
            cloth = y < -300 and i not in heels["Left"] and i not in heels["Right"]
            rear = smooth(50, -35, z + .42*(x-20)) * smooth(0, -190, y)
            for side in SIDES:
                knee = LEGS[side][1][1]
                lower = chain_weights([side + k for k in ("UpperLeg", "LowerLeg", "Foot", "Toes")],
                                      [(knee+42, knee-42), (-365, -436), (-465, -492)], y)
                if cloth:
                    lower = {side + "UpperLeg": .48, side + "LowerLeg": .52}
                legs.append(lower)
            split = x - .55*(z-40) - 12
            width = 45 + 100*rear
            left = smooth(-width, width, split)
            if i in heels["Left"] or i in heels["Right"]:
                left = float(i in heels["Left"])
                rear = 0
            leg = blend(legs[1], legs[0], left)
            yield blend({"Hips": 1}, leg, smooth(62, -70, y) * (1 - .18*rear))
            continue
        trunk = chain_weights([n for n, _, _ in TRUNK],
                              [(80, 153), (151, 222), (222, 284), (302, 345), (324, 367)], y)
        if i in hair or (y > 205 and z < -10 and x < -48) or (y >= 280 and z < -5):
            yield chain_weights(["UpperChest", "Neck", "Head"], [(285, 352), (320, 381)], y)
            continue
        side = "Left" if x > 35 else "Right"
        shoulder, elbow, wrist, _ = ARMS[side]
        if i in arms[side]:
            yield chain_weights([side + k for k in ("UpperArm", "LowerArm", "Hand")],
                                [(elbow[1]+36, elbow[1]-36), (wrist[1]+19, wrist[1]-19)], y)
            continue
        if 239 < y < 365:
            outward = (x - shoulder[0]) * SIDES[side]
            w = smooth(-33, 5, outward) * smooth(78, 35, abs(z-shoulder[2]))
            w *= smooth(365 if side == "Left" else 334, 302, y)
            arm = blend({side + "Shoulder": 1}, {side + "UpperArm": 1},
                        smooth(320, 248, y))
            trunk = blend(trunk, arm, w)
        yield trunk


def bind(points, normals, pixels, indices):
    links = adjacency(points, pixels, indices)
    weights = list(influences(points, links))
    for _ in range(6):
        updated = []
        for i, neighbors in enumerate(links):
            row = weights[i]
            if all(weights[j] == row for j in neighbors):
                updated.append(row)
                continue
            total = {k: w*.5 for k, w in row.items()}
            for j in sorted(neighbors):
                for key, w in weights[j].items():
                    total[key] = total.get(key, 0) + w*.5/len(neighbors)
            strongest = sorted(total, key=total.get, reverse=True)[:4]
            size = sum(total[key] for key in strongest)
            updated.append({k: total[k]/size for k in strongest})
        weights = updated
    fits = fitting()
    result = []
    for p, row in zip(points, weights):
        mapped = [(fits[k](p), w) for k, w in row.items()]
        result.append(tuple(sum(q[j]*w for q, w in mapped) for j in range(3)))
    # Accumulate the same normal on both sides of each texture seam.
    sums = [[0., 0., 0.] for _ in points]
    for i in range(0, len(indices), 3):
        a, b, c = (pixels[k][0] for k in indices[i:i+3])
        n = cross(sub(result[b], result[a]), sub(result[c], result[a]))
        for j in (a, b, c):
            for k in range(3):
                sums[j][k] += n[k]
    return result, [unit(n if any(n) else fallback) for n, fallback in zip(sums, normals)], weights


def pack_glb(archive, doc, points, normals, weights, pixels, indices):
    data = bytearray()
    views, accessors = [], []

    def view(raw):
        views.append(dict(buffer=0, byteOffset=len(data), byteLength=len(raw)))
        data.extend(raw)
        data.extend(b"\0" * (-len(data) % 4))
        return len(views) - 1

    def accessor(rows, fmt, component, shape, **extra):
        codec = struct.Struct("<" + fmt)
        raw = b"".join(codec.pack(*row) for row in rows)
        accessors.append(dict(bufferView=view(raw), componentType=component, type=shape,
                              count=len(raw)//codec.size, **extra))
        return len(accessors) - 1

    nodes, inverses = [], []
    ids = {name: i for i, (name, _, _) in enumerate(RIG)}
    for name, parent, p in RIG:
        if parent:
            nodes[ids[parent]].setdefault("children", []).append(ids[name])
        nodes.append(dict(name=name, translation=sub(p, REST[parent]) if parent else p))
        inverses.append((1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -p[0], -p[1], -p[2], 1))
    nodes.append(dict(name="Mercenary", mesh=0, skin=0))
    joints = [tuple(ids[k] for k in row) + (0,)*(4-len(row)) for row in weights]
    values = [tuple(row.values()) + (0.,)*(4-len(row)) for row in weights]
    attributes = {
        "POSITION": accessor((points[i] for i, _, _ in pixels), "3f", 5126, "VEC3",
                             min=list(map(min, zip(*points))), max=list(map(max, zip(*points)))),
        "NORMAL": accessor((normals[i] for i, _, _ in pixels), "3f", 5126, "VEC3"),
        "TEXCOORD_0": accessor(((u, v) for _, u, v in pixels), "2f", 5126, "VEC2"),
        "JOINTS_0": accessor((joints[i] for i, _, _ in pixels), "4B", 5121, "VEC4"),
        "WEIGHTS_0": accessor((values[i] for i, _, _ in pixels), "4f", 5126, "VEC4"),
    }
    primitive = dict(attributes=attributes, indices=accessor(((i,) for i in indices), "I", 5125, "SCALAR"),
                     material=0)
    skin = dict(skeleton=0, joints=list(ids.values()),
                inverseBindMatrices=accessor(inverses, "16f", 5126, "MAT4"))
    images = [dict(mimeType="image/png", bufferView=view(archive.read(im["uri"]))) for im in doc["images"]]
    material, = doc["materials"]
    material["normalTexture"].pop("texCoord", None)
    material["pbrMetallicRoughness"]["metallicRoughnessTexture"].pop("texCoord", None)
    extras = dict(doc["asset"]["extras"], changes="Removed sword, simplified, reposed and rigged for Godot")
    model = dict(asset=dict(version="2.0", generator="build_mercenary.py", extras=extras),
                 scene=0, scenes=[dict(nodes=[0, len(RIG)])], nodes=nodes, skins=[skin],
                 meshes=[dict(primitives=[primitive])], materials=[material], images=images,
                 textures=doc["textures"], samplers=doc["samplers"], bufferViews=views,
                 accessors=accessors, buffers=[dict(byteLength=len(data))])
    text = json.dumps(model, separators=(",", ":"), allow_nan=False).encode()
    text += b" " * (-len(text) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(data), len(text), b"JSON")
    return header + text + struct.pack("<I4s", len(data), b"BIN\0") + data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="Original Sketchfab glTF ZIP")
    parser.add_argument("--out", required=True, type=Path, help="Destination GLB")
    args = parser.parse_args()
    if args.out.suffix.lower() != ".glb" or args.out.resolve() == args.archive.resolve():
        parser.error("Expected a separate .glb output")
    with zipfile.ZipFile(args.archive) as archive:
        doc, vertices, faces = source(archive)
        stats = cut(vertices, faces)
        points, normals, pixels, indices = simplify(vertices, faces)
        del vertices, faces
        bound = bind(points, normals, pixels, indices)
        glb = pack_glb(archive, doc, *bound, pixels, indices)
    args.out.write_bytes(glb)
    print(json.dumps(dict(cut=stats, vertices=len(pixels), triangles=len(indices)//3, bones=len(RIG),
                          bytes=len(glb), sha256=hashlib.sha256(glb).hexdigest()), indent=2))


if __name__ == "__main__":
    main()
