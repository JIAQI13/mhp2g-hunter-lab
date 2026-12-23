# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["numpy", "pillow", "scipy", "trimesh==5.2.6"]
# ///
"""Make a private static training pair from a posed Humanoit Footsie 2 rig export."""
import argparse
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.spatial import cKDTree
import trimesh as tm


HOME = Path.home() / "Documents/games/character"
TOES = ("bigtoe", "indextoe", "middletoe", "ringtoe", "littletoe")
CUT = 0.237


def read_rig(path):
    """trimesh handles the scene graph, but does not retain skin attributes."""
    data = path.read_bytes()
    magic, version, _, length = struct.unpack_from("<4sIII", data)
    if magic != b"glTF" or version != 2:
        raise ValueError("Expected a binary glTF 2.0 rig")
    doc = json.loads(data[20:20 + length])
    if any("uri" in item for item in doc["buffers"] + doc["images"]):
        raise ValueError("Use a self-contained rigged GLB")
    node = next((n for n in doc["nodes"] if n.get("name") == "Fitted body"), None)
    if not node or "skin" not in node:
        raise ValueError("Missing rigged Fitted body; use Rigged model on a kept frame")
    attrs = doc["meshes"][node["mesh"]]["primitives"][0]["attributes"]

    def attr(name):
        a = doc["accessors"][attrs[name]]
        view = doc["bufferViews"][a["bufferView"]]
        dtype = np.dtype({5121: "u1", 5123: "<u2", 5126: "<f4"}[a["componentType"]])
        start = length + 28 + view.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.ndarray((a["count"], 4), dtype, data, start,
                          (view.get("byteStride", 4 * dtype.itemsize), dtype.itemsize))

    names = np.array([doc["nodes"][i]["name"] for i in doc["skins"][node["skin"]]["joints"]])
    joints = attr("JOINTS_0")
    bone = names[joints[np.arange(len(joints)), attr("WEIGHTS_0").argmax(axis=1)]]
    return tm.load_scene(path, process=False), bone, doc["asset"].get("copyright", "")


def posed(scene, name):
    # Nails are rigid children of distal bones. Use the entire parent chain.
    world, key = scene.graph[name]
    mesh = scene.geometry[key].copy(include_cache=True)
    mesh.apply_transform(world)
    return mesh


def cut_leg(body, mask):
    faces = body.faces[mask[body.faces].all(axis=1)]
    ids, indices = np.unique(faces.flatten(), return_inverse=True)
    points = body.vertices[ids]
    verts, triangles, uv = tm.intersections.slice_faces_plane(
        points, indices.reshape(-1, 3), [0, -1, 0], [0, CUT, 0], uv=body.visual.uv[ids])
    skin = tm.Trimesh(verts, triangles, process=False,
                      visual=tm.visual.TextureVisuals(uv=uv, material=body.visual.material))
    # Preserve split normals across UV seams; only the rim has new vertices.
    _, nearest = cKDTree(points).query(skin.vertices)
    skin.vertex_normals = body.vertex_normals[ids[nearest]]
    ring = skin.vertices[np.isclose(skin.vertices[:, 1], CUT)]
    if len(ring) < 10 or abs(skin.bounds[0, 1]) > 0.001:
        raise ValueError("Expected the standing study, with toes resting on the floor")
    center = ring.mean(axis=0)
    dx, _, dz = (ring - center).T
    ring = ring[np.argsort(np.arctan2(dx, dz))]
    idx = np.arange(len(ring))
    cap = tm.Trimesh(np.vstack([ring, center]),
                     np.column_stack([np.full(len(ring), len(ring)), idx, np.roll(idx, -1)]))
    return skin, cap


def mask_atlas(skins):
    # Keep only texels near the two UV islands, plus a mip/filter margin.
    mat = skins[0].visual.material
    w, h = mat.baseColorTexture.size
    mask = Image.new("L", (w, h))
    draw = ImageDraw.Draw(mask)
    for skin in skins:
        pixels = (skin.visual.uv * [w, -h] + [0, h]).astype(int)
        for tri in pixels[skin.faces]:
            draw.polygon(tri.flatten().tolist(), fill=255)
    mask = mask.filter(ImageFilter.MaxFilter(13))
    x, y, right, bottom = mask.getbbox()
    size = right - x, bottom - y
    for field, fill in (("baseColorTexture", (180, 145, 135)),
                        ("normalTexture", (128, 128, 255)),
                        ("metallicRoughnessTexture", (0, 160, 0))):
        image = getattr(mat, field)
        if image.size != (w, h):
            raise ValueError("Expected registered skin maps")
        out = Image.new("RGB", size, fill)
        out.paste(image.convert("RGB"), (-x, -y), mask)
        setattr(mat, field, out)
    for skin in skins:
        skin.visual.uv = (skin.visual.uv * [w, h] - [x, h - bottom]) / size
        skin.visual.material = mat


def zones(scene, side, nails, skin):
    def joint(name):
        return scene.graph[name + "_" + side][0][:3, 3]

    bases = np.array([joint(t + "_01") for t in TOES])
    for base, plate, radius in zip(bases, nails, (0.013, 0.010, 0.009, 0.0085, 0.0075)):
        tip = plate.bounds.mean(axis=0)
        tip[1] *= 0.62
        yield base * [1, 0.65, 1], tip, radius
    ankle = joint("foot")
    ball = bases.mean(axis=0)
    yield bases[0], bases[-1], 0.021
    yield ball, ball * 0.56 + ankle * 0.44, 0.026
    yield ball * 0.56 + ankle * 0.44, ankle, 0.033
    back = skin.vertices[skin.vertices[:, 2] < skin.bounds[0, 2] + 0.018]
    heel = back.mean(axis=0) + [0, 0, 0.017]
    yield heel, ankle, 0.030
    top = skin.vertices[np.isclose(skin.vertices[:, 1], CUT)].mean(axis=0)
    yield ankle, top - [0, 0.034, 0], 0.034


def anklet(skin, ankle, side):
    # Fit a sloped string to each posed ankle, not an ellipse in bind space.
    y = ankle[1] + 0.027
    slope = np.array([0.0, 1.0, 0.24])
    section = tm.intersections.mesh_plane(skin, slope, [0, y, ankle[2]]).reshape(-1, 3)
    center = (section.min(axis=0) + section.max(axis=0)) / 2
    dx, _, dz = (section - center).T
    angle = np.arctan2(dz, dx)
    theta = np.arange(96) * np.pi / 48
    radius = np.interp(theta, angle, np.hypot(dx, dz), period=2 * np.pi) + 0.0043
    path = center + np.column_stack([np.cos(theta), -0.24 * np.sin(theta), np.sin(theta)]) * radius[:, None]
    path[:, 1] = y - (path[:, 2] - ankle[2]) * slope[2]
    outward = 1 if side == "l" else -1
    drop = path[0 if outward > 0 else 48]
    # The raised heel angles the ankle out under the hanging bead.
    clearance = 0.020 if ankle[1] > 0.10 else 0.009
    pendant = drop + [outward * clearance, -0.042, -0.003]
    wire = [tm.creation.cylinder(radius=0.00085, sections=8, segment=[a, b])
            for a, b in zip(path, np.roll(path, 1, axis=0))]
    wire.append(tm.creation.cylinder(radius=0.0008, sections=8, segment=[drop, pendant]))
    pearls = [tm.creation.icosphere(subdivisions=2, radius=0.0044).apply_translation(p)
              for p in [*path[::6], pendant]]

    def metal(parts, color, metallic, roughness):
        mesh = tm.util.concatenate(parts)
        mesh.visual = tm.visual.TextureVisuals(material=tm.visual.material.PBRMaterial(
            baseColorFactor=color, metallicFactor=metallic, roughnessFactor=roughness))
        return mesh

    return {"Pearls": metal(pearls, [255, 242, 241, 255], 0.12, 0.21),
            "Chain": metal(wire, [253, 199, 127, 255], 0.40, 0.29)}


def build(path):
    rig, bone, copyright_text = read_rig(path)
    body = posed(rig, "Fitted body")
    pair = tm.Scene()
    skins = []
    # Anatomical left and right are retained. Face down the arena's -Z axis.
    toes = [posed(rig, side + " bigtoe nail_1").bounds.mean(axis=0) for side in ("left", "right")]
    transform = tm.transformations.rotation_matrix(np.pi + 0.20, [0, 1, 0])
    center = np.mean(toes, axis=0) * [1, 0, 1]
    transform[:3, 3] = [0, 0, -0.142] - transform[:3, :3] @ center
    for prefix in ("Left", "Right"):
        side = prefix[0].lower()
        mask = np.char.endswith(bone, "_" + side) & (body.vertices[:, 1] < CUT + 0.06)
        skin, cap = cut_leg(body, mask)
        skins.append(skin)
        cap.visual = tm.visual.TextureVisuals(material=tm.visual.material.PBRMaterial(
            name="Porcelain", baseColorFactor=[86, 64, 50, 255], metallicFactor=0.28, roughnessFactor=0.42))
        parts = {"Skin": skin, "Cap": cap}
        parts.update(anklet(skin, rig.graph["foot_" + side][0][:3, 3], side))
        nails = []
        for i, toe in enumerate(TOES):
            name = f"{prefix.lower()} {toe} nail"
            for index, label in enumerate(("Nail", "Fold"), 1):
                plate = posed(rig, f"{name}_{index}")
                plate.vertex_attributes.clear()
                parts[label + str(i)] = plate
            nails.append(parts[f"Nail{i}"])
        for i, (a, b, r) in enumerate(zones(rig, side, nails, skin)):
            # Marker +Y encodes the full capsule axis, X/Z encode the radius.
            marker = tm.geometry.align_vectors([0, 1, 0], b - a)
            marker[:3, :3] *= [r, np.linalg.norm(b - a), r]
            marker[:3, 3] = (a + b) * 0.5
            pair.graph.update(frame_to=f"{prefix}Zone{i}", matrix=transform @ marker)
        for name, mesh in parts.items():
            mesh.apply_transform(transform)
            pair.add_geometry(mesh, node_name=prefix + name, geom_name=prefix + name)
    mask_atlas(skins)

    def credit(tree):
        tree["asset"]["copyright"] = copyright_text
        tree["asset"]["generator"] = "Local Footsie 2 training pair"

    return tm.exchange.gltf.export_glb(pair, include_normals=True, tree_postprocessor=credit)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", nargs="?", type=Path, default=HOME / "Footsie-2.glb")
    parser.add_argument("--out", type=Path, default=HOME / "foot-study.glb")
    args = parser.parse_args()
    if args.out.suffix.lower() != ".glb" or args.out.exists():
        parser.error("Choose a new .glb output; existing files will not be overwritten")
    data = build(args.source)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("xb") as dest:
        args.out.chmod(0o600)
        dest.write(data)
    print(f"{args.out}: {len(data):,} bytes")


if __name__ == "__main__":
    main()
