#!/usr/bin/env python3
"""Export the verified stage008 static draw subset and bounded HITS floor."""
import hashlib
import json
import math
import resource
import struct
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'vendor/mhfu-modkit/packages/mhp-formats/src'))
from mhp_formats import Pmo, Tmh
from mhp_formats.fu.stage import Stage
from PIL import Image

PROJECT = ROOT / 'godot-hunter-lab'
CENTER = (12500, 0, 12500)
BOUNDS = (11500, 13500)
EXPECTED_STAGE = 'ca74dcce1de4e1a22bbe431fce61dbbfe4d94742f7ad8d441d3e636a8672193d'
EXPECTED_OVERLAY = 'b10050d088725ca9d6af692ca09145b5c437984428a9b186e563c22ba7e7db25'


def require(condition, reason):
    if not condition:
        raise ValueError('unsupported: ' + reason)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def display(point):
    return [(point[k] - CENTER[k]) * 0.01 for k in range(3)]


def area(triangle):
    a, b, c = triangle
    return abs((b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])) / 2


def clip(triangle):
    """Sutherland-Hodgman clipping, then fan triangulation; omit zero-area seams."""
    polygon = list(triangle)
    for axis, bound, sign in ((0, BOUNDS[0], 1), (0, BOUNDS[1], -1),
                              (2, BOUNDS[0], 1), (2, BOUNDS[1], -1)):
        output = []
        for a, b in zip(polygon, polygon[1:] + polygon[:1]):
            inside_a = sign * (a[axis] - bound) >= 0
            inside_b = sign * (b[axis] - bound) >= 0
            if inside_a:
                output.append(a)
            if inside_a != inside_b:
                t = (bound - a[axis]) / (b[axis] - a[axis])
                output.append(tuple(a[k] + t * (b[k] - a[k]) for k in range(3)))
        polygon = output
        if not polygon:
            return []
    return [t for i in range(1, len(polygon) - 1)
            if area(t := (polygon[0], polygon[i], polygon[i + 1])) > 1e-6]


def floor_subset(triangles):
    selected, output = [], []
    for index, triangle in enumerate(triangles):
        pieces = clip(triangle)
        if pieces:
            require(all(abs(p[1]) < 1e-6 for t in pieces for p in t), 'nonflat triangle in battle region')
            selected.append(index)
            output.extend(pieces)
    require(math.isclose(sum(area(t) for t in output), 4000000, abs_tol=0.1), 'floor area coverage')
    return selected, output


def contains(triangle, x, z):
    signs = [(b[0] - a[0]) * (z - a[2]) - (b[2] - a[2]) * (x - a[0])
             for a, b in zip(triangle, triangle[1:] + triangle[:1])]
    return min(signs) >= -1e-5 or max(signs) <= 1e-5


def export():
    started, cpu = time.perf_counter(), time.process_time()
    stage_path = ROOT / 'databin/5764.bin'
    overlay_path = ROOT / 'databin/5498.bin'
    eboot_path = ROOT / 'sysdir/PSP_GAME/SYSDIR/ULJM05500_EBOOT.BIN'
    raw, overlay, eboot = [p.read_bytes() for p in (stage_path, overlay_path, eboot_path)]
    require(len(raw) == 364544 and sha(raw) == EXPECTED_STAGE, 'original stage identity')
    require(sha(overlay) == EXPECTED_OVERLAY, 'original stage overlay identity')
    stage_sha1 = hashlib.sha1(raw).digest()
    require(stage_sha1.hex() == '79cb365dc5282b41295dcf3d19c521cd594dae9c', 'stage SHA1')
    table_offset = 1643780
    require(eboot[table_offset:table_offset + 20] == stage_sha1, 'original EBOOT SHA1 table entry')
    getter_offset = 0x25b4 + 0x088e19d4 - 0x08804000
    require(eboot[getter_offset + 28:getter_offset + 32] == bytes.fromhex('7c160226'), 'stage getter +0x167c')
    require(8 + 0x167c == 5764 and 8 + 0x1572 == 5498, 'stage resource mapping')
    require(overlay[0x198:0x1a4].hex() == 'd609023c0800e00318e34224', 'overlay getter returns 09d5e318')
    require(overlay[0x388:0x398].hex() == '01008003000000000100800400000000', 'static mesh draw commands')
    require(struct.unpack_from('<4I', overlay, 0x398) == (5, 0x09d5e2f0, 0, 0), 'overlay draw table')
    require([(overlay[k], overlay[k + 3]) for k in range(0x370, 0x388, 8)] == [(2, 0), (6, 1), (6, 2)], 'omitted dynamic draw commands')
    stage = Stage.from_bytes(raw)
    expected_table = [(64, 202512), (202576, 58768), (0, 0), (261344, 170), (261520, 4096), (265616, 96936)]
    require(stage.table() == expected_table, 'stage owner member ranges')
    pmo, tmh = Pmo.from_bytes(stage.terrain), Tmh.from_bytes(stage.textures)
    surfaces, goldens = [], []
    for gid, mesh_id, material_id, image_id, nv, nt in ((6, 3, 4, 0, 477, 304), (7, 3, 5, 2, 9581, 11363), (8, 4, 6, 1, 1738, 2162)):
        mesh = pmo.meshes[mesh_id]
        require(pmo.mesh_of(gid) is mesh, 'group mesh owner')
        group = pmo.groups()[gid]
        material = pmo.material(gid)
        require(mesh.materials[group.material] == material_id and material.texture == image_id, 'material/texture owner')
        positions, triangles = pmo.positions(gid), pmo.triangles(gid)
        colors, raw_uvs = group.block.vertices.colors(), group.block.vertices.uvs()
        require(len(positions) == nv and len(triangles) == nt and len(colors) == nv and len(raw_uvs) == nv, 'geometry/UV/color coverage')
        uvs = [[uv[k] * mesh.uv_scale[k] for k in range(2)] for uv in raw_uvs]
        surfaces.append({'group_id': gid, 'mesh_id': mesh_id, 'material_id': material_id, 'texture': image_id,
                         'vertices': [display(p) for p in positions], 'uvs': uvs, 'colors_rgba8': colors,
                         'indices': [i for t in triangles for i in t], 'uv_scale_source': mesh.uv_scale,
                         'material_color_rgba8': [(material.color >> (8 * k)) & 255 for k in range(4)],
                         'material_shadow_word': material.shadow, 'draw_alpha_raw': 128})
        for index in (0, nv // 2, nv - 1):
            goldens.append({'group_id': gid, 'index': index, 'position_source': positions[index],
                            'uv_source': raw_uvs[index], 'color_source': colors[index]})
    visual_positions = pmo.positions(8)
    visual_ids, visual_floor = floor_subset([tuple(visual_positions[i] for i in t) for t in pmo.triangles(8)])
    floor = stage.collision.chunks[1]
    floor_tris = [(t.v0, t.v1, t.v2) for t in floor.tris]
    hits_ids, hits_floor = floor_subset(floor_tris)
    require(len(visual_ids) == 309 and len(hits_ids) == 50, 'source region triangle coverage')
    walls = stage.collision.chunks[0]
    require(not any(max(p[0] for p in (t.v0, t.v1, t.v2)) >= BOUNDS[0]
                    and min(p[0] for p in (t.v0, t.v1, t.v2)) <= BOUNDS[1]
                    and max(p[2] for p in (t.v0, t.v1, t.v2)) >= BOUNDS[0]
                    and min(p[2] for p in (t.v0, t.v1, t.v2)) <= BOUNDS[1] for t in walls.tris), 'wall bbox in battle square')
    grid_samples = []
    for ix in range(11):
        for iz in range(11):
            x, z = 11500 + ix * 200, 11500 + iz * 200
            cell = floor.cell_of(x, z)
            covering = [i for i in floor.cells[cell] if contains(floor_tris[i], x, z)]
            require(covering and all(abs(p[1]) < 1e-6 for i in covering for p in floor_tris[i]), 'original HITS lattice floor')
            grid_samples.append({'source_xz': [x, z], 'height': 0, 'source_triangles': covering})
    textures = []
    for index in range(3):
        image = tmh.images[index]
        require((image.width, image.height, image.mode) == ((64, 64, 4) if index == 0 else (128, 128, 4)), 'texture CLUT4 identity')
        rgba = image.decode(palette=0)
        path = PROJECT / f'assets/stage008_texture{index}.png'
        Image.frombytes('RGBA', (image.width, image.height), rgba).save(path)
        textures.append({'path': f'res://assets/{path.name}', 'image_index': index, 'width': image.width,
                         'height': image.height, 'mode': image.mode, 'palette': 0,
                         'rgba_sha256': sha(rgba), 'png_sha256': sha(path.read_bytes())})
    sources = []
    for path in (stage_path, overlay_path, eboot_path, Path(__file__), ROOT / 'decomp/088e19d4.c', ROOT / 'decomp/088cd348.c', ROOT / 'decomp/088ca25c.c',
                 ROOT / 'vendor/mhfu-modkit/packages/mhp-formats/src/mhp_formats/fu/stage.py',
                 ROOT / 'vendor/mhfu-modkit/packages/mhp-formats/src/mhp_formats/pmo.py',
                 ROOT / 'vendor/mhfu-modkit/packages/mhp-formats/src/mhp_formats/tmh.py'):
        sources.append({'path': str(path), 'sha256': sha(path.read_bytes())})
    data = {'schema_version': 1, 'stage_id': 8, 'resource_id': 5764, 'overlay_resource_id': 5498,
            'name_verified': None, 'source_center': CENTER, 'display_scale': 0.01, 'axis_conversion': 'none',
            'placement': 'identity static stage; display=0.01*(Pmo.positions-source_center); PMO scale already applied',
            'pmo_scale_source': pmo.scale, 'surfaces': surfaces, 'textures': textures,
            'floor': {'scope': 'controlled flat subset only; not full-map physics', 'source_bounds_xz': [11500, 13500, 11500, 13500],
                      'display_bounds_xz': [-10, 10, -10, 10], 'height': 0, 'source_chunk': 1,
                      'source_triangle_ids': hits_ids, 'source_flags': [vars(floor.tris[i].flags) for i in hits_ids],
                      'triangles': [[display(p) for p in t] for t in hits_floor], 'area_display': 400,
                      'visual_source_triangle_ids': visual_ids, 'visual_area_source': sum(area(t) for t in visual_floor),
                      'hits_area_source': sum(area(t) for t in hits_floor), 'grid_samples': grid_samples},
            'provenance': {'sources': sources, 'member_table': expected_table,
                           'collision_chunk_table': stage.collision.table(), 'hits_floor_triangle_offset': floor.tri_offset,
                           'all_draw_commands_raw_hex': overlay[0x370:0x398].hex(), 'stage_sha1': stage_sha1.hex(),
                           'eboot_sha1_table_offset': table_offset, 'stage_getter_va': '0x088e19d4',
                           'stage_getter_raw_hex': eboot[getter_offset:getter_offset + 64].hex(),
                           'overlay_getter_va': '0x09d5e118', 'overlay_getter_offset': 0x198,
                           'overlay_table_offset': 0x398, 'static_commands_offset': 0x388,
                           'static_commands_raw_hex': overlay[0x388:0x398].hex(),
                           'identity_transform_owner': ['original 088cd348 vmidt.q', 'original 088ca25c opcode1 -> 08861714']},
            'goldens': goldens,
            'limits': ['Only opcode1 meshes3/4; opcode2 mesh0 and opcode6 meshes1/2 omitted.',
                       'All three static groups retained as background; no default surrounding walls/collision.',
                       'Source vertex colours and palette0 textures retained; unshaded nearest Godot rendering is not PSP GE state equivalence.',
                       'Raw draw alpha128 retained as source state, not interpreted as Godot 50% transparency.',
                       'Environment fog/lighting and dynamic overlay behaviours not reconstructed; original place name unknown.']}
    output = PROJECT / 'assets/stage008_data.json'
    output.write_text(json.dumps(data, separators=(',', ':'), allow_nan=False) + '\n')
    print(json.dumps({'output': str(output), 'sha256': sha(output.read_bytes()), 'vertices': 11796, 'triangles': 13829,
                      'floor_source_triangles': len(hits_ids), 'floor_clipped_triangles': len(hits_floor),
                      'elapsed_seconds': time.perf_counter() - started, 'cpu_seconds': time.process_time() - cpu,
                      'peak_rss_bytes': resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
                      'measurement_scope': 'offline exporter only; cold/warm, baseline and agent token costs unmeasured'}))


if __name__ == '__main__':
    export()
