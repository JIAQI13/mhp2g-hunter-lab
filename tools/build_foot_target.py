# /// script
# requires-python = ">=3.12,<3.14"
# dependencies = ["numpy", "scipy", "scikit-image", "trimesh>=4.5", "fast-simplification"]
# ///
"""Build a stylized left foot for the training arena, not an editor character export."""
import argparse
import json
import os
from pathlib import Path
import subprocess

import numpy as np
from scipy.ndimage import map_coordinates
from skimage.measure import marching_cubes
import trimesh


CREDIT = (
    "BodyParts3D, © The Database Center for Life Science licensed under CC Attribution "
    "4.0 International. https://creativecommons.org/licenses/by/4.0/ "
    "https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html "
    "https://dbarchive.biosciencedbc.jp/en/bodyparts3d/lic.html "
    "Humanoit Footsie 2 fitted/simplified anatomical atlas; bone bounds used as "
    "landmarks for new stylized geometry, nail plates, colors and jewelry."
)


def landmarks(root):
    # Use Humanoit's verified local package reader; no character, pose or skin files.
    script = """
        import {footsieData} from './src/platform/footsie.js'
        const atlas = await footsieData('anatomy')
        const bounds = {}
        for (const part of atlas.parts.filter(p => p.kind === 'bone')) {
            bounds[part.id] = [0,1,2].map(axis => {
                const v = part.pts.filter((_, i) => i % 3 === axis)
                return [Math.min(...v), Math.max(...v)]
            })
        }
        console.log(JSON.stringify(bounds))
    """
    env = os.environ.copy()
    env.setdefault("HUMANOIT_PACKAGES_ROOT", str(Path.home() / "Library/Application Support/Humanoit/PrivateAssets/Packages"))
    out = subprocess.check_output(["node", "--input-type=module", "-e", script],
                                  text=True, cwd=root, env=env)
    return {int(k): np.array(v) for k, v in json.loads(out).items()}


def join(a, b, width):
    return np.minimum(a, b) - np.maximum(width - np.abs(a - b), 0)**2 / (4 * width)


def sculpt(bones):
    # Millimetres in the atlas frame: +Y up, +Z towards toes, +X lateral.
    # Offset the lattice so the flat sole and cap don't coincide with a voxel layer.
    origin = np.array([-58.25, -12.25, -62.25])
    pitch = 1.0
    axes = [np.arange(a, b, pitch, dtype=np.float32) for a, b in zip(origin, [70, 156, 198])]
    x, y, z = np.meshgrid(*axes, indexing="ij", sparse=True)

    def oval(center, radii, slope=0, skew=0):
        dx, dy, dz = x - center[0], y - center[1], z - center[2]
        u, v, w = radii
        return (np.sqrt((dx/u)**2 + ((dy + slope*dz)/v)**2 + ((dz + skew*dx)/w)**2) - 1) * min(radii)

    heel = bones[8533]
    ankle = bones[9187].mean(axis=1)
    field = oval((2, 24, heel[2, 0]+26), (28, 28, 34))
    field = join(field, oval((1, 52, -3), (26, 45, 34)), 12)
    field = join(field, oval((1, 42, ankle[2]+29), (29, 30, 61), 0.32), 15)
    field = join(field, oval((19, 20, 62), (22, 20, 66), 0.08), 12)
    field = join(field, oval((7, 18, 106), (44, 22, 34), 0.08, 0.18), 12)
    field = join(field, oval((-16, 20, 103), (20, 22, 39), 0.18), 10)
    # The calf terminates inside the ornamental cap.
    shaft = np.sqrt(((x-1)/24)**2 + ((z+2)/28)**2) * 24 - (24 + 0.00125*(y-99)**2)
    field = join(field, np.maximum.reduce([shaft, np.broadcast_to(57-y, shaft.shape),
                                           np.broadcast_to(y-132, shaft.shape)]), 9)
    for cx, cy, cz in [(-21, 73, 5), (24, 61, -3)]:
        field = join(field, oval((cx, cy, cz), (7, 11, 9)), 7)

    nails = []
    toes = np.full_like(field, np.inf)
    proximal = [8653, 9088, 8837, 8594, 9035]
    distal = [9247, 8108, 7955, 8789, 8818]
    for i, (base, tip, r) in enumerate(zip(proximal, distal, [11.8, 8.35, 7.15, 6.75, 6.1])):
        start, end = bones[base], bones[tip]
        x0, z0 = start[0].mean(), start[2, 0]-8
        x1, z1 = end[0].mean(), end[2, 1] + 5 - r
        f = np.clip((z - z0)/(z1 - z0), 0, 1)
        dx = x - (x0 + (x1-x0)*f)
        dz = z - (z0 + (z1-z0)*f)
        y1 = r * 0.92
        dy = y - (y1 + (start[1].mean() - y1)*(1-f) + (2 if i else 0)*np.sin(f*np.pi))
        dist = np.sqrt(dx*dx + (dy/1.08)**2 + dz*dz) - r*(1 + 0.15*(1-f) - 0.09*np.sin(f*np.pi))
        toes = np.minimum(toes, dist)
        nails.append((x1, z1+0.15*r, r))
    field = join(field, toes, 7)
    field = -join(-field, y, 4)
    verts, faces, _, _ = marching_cubes(field, 0, allow_degenerate=False)
    shell = trimesh.Trimesh(verts * pitch + origin, faces)
    shell.fix_normals()
    trimesh.smoothing.filter_taubin(shell, iterations=5)
    shell = shell.simplify_quadric_decimation(face_count=24000)
    shell.vertices[:, 1] = np.maximum(shell.vertices[:, 1], 0)
    if not shell.is_volume or shell.body_count != 1:
        raise ValueError("Expected one closed foot shell")

    # Conform the rounded enamel plates to the dorsum of each distal pad.
    top = axes[1][-1] - np.argmax(field[:, ::-1, :] < 0, axis=1)*pitch
    plates = []
    for cx, cz, r in nails:
        patch = trimesh.creation.icosphere(subdivisions=3)
        u, v, w = patch.vertices.T.copy()
        px = cx + np.sign(u)*np.abs(u)**0.72 * 0.64*r
        pz = cz + np.sign(w)*np.abs(w)**0.72 * 0.55*r
        h = map_coordinates(top, [(px-origin[0])/pitch, (pz-origin[2])/pitch], order=1)
        patch.vertices = np.column_stack([px, h + 0.55 + 1.25*v, pz])
        plates.append(patch)
    return shell, trimesh.util.concatenate(plates)


def band(profile):
    ring = trimesh.creation.revolve(np.array(profile), sections=64)
    ring.apply_transform(trimesh.transformations.rotation_matrix(-np.pi/2, [1, 0, 0]))
    ring.apply_scale([1, 1, 1.14])
    ring.apply_translation([1, 0, -2])
    return ring


def build(bones):
    scene = trimesh.Scene()
    shell, plates = sculpt(bones)

    def add(name, mesh, color, roughness, metal=0.0):
        mesh.apply_scale(0.001)
        mat = trimesh.visual.material.PBRMaterial(name=name, baseColorFactor=color,
                                                 roughnessFactor=roughness, metallicFactor=metal)
        mesh.visual = trimesh.visual.TextureVisuals(material=mat)
        scene.add_geometry(mesh, node_name=name, geom_name=name)

    add("FootShell", shell, [255, 185, 146, 255], 0.75)
    add("Enamel", plates, [186, 31, 47, 255], 0.26)
    add("Jade", band([(0, 106), (26, 106), (29, 110), (29, 132), (27, 135), (0, 135)]),
        [8, 75, 83, 255], 0.38, 0.2)
    gold = []
    for height in [108, 131]:
        gold.append(band([(26, height-2), (30, height-2), (31, height),
                          (30, height+2), (26, height+2), (26, height-2)]))
    for angle in np.arange(12)*np.pi/6:
        stone = trimesh.creation.icosphere(subdivisions=0)
        stone.apply_scale([3.8, 7, 3])
        stone.apply_transform(trimesh.transformations.rotation_matrix(angle, [0, 1, 0]))
        stone.apply_translation([1+29*np.sin(angle), 119.5, -2+33*np.cos(angle)])
        gold.append(stone)
    add("Gilt", trimesh.util.concatenate(gold), [255, 164, 49, 255], 0.32, 0.42)

    def credit(tree):
        tree["asset"]["copyright"] = CREDIT

    return trimesh.exchange.gltf.export_glb(scene, include_normals=True, tree_postprocessor=credit)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--humanoit", type=Path, default=Path.home() / "humanoit")
    parser.add_argument("--out", type=Path, default=Path.home() / "Documents/games/character/foot-target.glb")
    args = parser.parse_args()
    glb = build(landmarks(args.humanoit))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("xb") as output:
        output.write(glb)
    print(f"{args.out}: {len(glb):,} bytes")
