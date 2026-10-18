#!/usr/bin/env python3
"""Offline original seven-pack appearance export; no execution or animation edits."""
import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import bulldrome_assets_probe as assets
import hunter_mesh_probe as mesh
import hunter_skin_probe as skin

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / 'godot-hunter-lab'
PACKS = (1877, 2027, 2059, 2589, 2927, 3086, 3389)
MAPS = {1: (1773460, [-1, 20]), 2: (1773468, [-1, 10, 19, 20]),
        3: (1773492, [-1, 2, 9, 10, 11, 12, 15, 16, 19, 20]),
        4: (1773516, [-1, 10, 11, 12, 13, 14, 15, 16, 17, 18]),
        5: (1773536, [-1, 2, 9, 3, 4, 6, 7])}


def require(condition, reason):
    assets.clip_parser.require(condition, reason)


def export():
    eboot = (ROOT / assets.identity.EBOOT).read_bytes()
    _, programs, semantics = assets.runtime_semantics(eboot)
    hunter = json.loads((PROJECT / 'assets/hunter_data.json').read_text())
    sources = [assets.identity.span(assets.identity.EBOOT, eboot, 1773556, 24)]
    for slot, (offset, expected) in MAPS.items():
        pointer = struct.unpack_from('<I', eboot, 1773556 + slot * 4)[0]
        require(assets.identity.eoff(pointer) == offset, 'mapping pointer mismatch')
        require(list(struct.unpack_from('<' + 'h' * len(expected), eboot, offset)) == expected,
                'mapping signed-short contents mismatch')
        sources.append(assets.identity.span(assets.identity.EBOOT, eboot, offset, len(expected) * 2))
    parts, originals = [], []
    for slot, pack in enumerate(PACKS):
        raw = (ROOT / f'databin/{pack:04d}.bin').read_bytes()
        shaoff = assets.identity.eoff(0x08976d00) + pack * 20
        require(hashlib.sha1(raw).digest() == eboot[shaoff:shaoff + 20], 'pack SHA1 table mismatch')
        pac = assets.Pac.from_bytes(raw)
        pmo = assets.Pmo.from_bytes(pac.entries[0])
        parsed = assets.clip_parser.decode_skeleton(pac.entries[1], pac.table()[1][0])
        nodes = parsed['nodes']
        resource = mesh.parse_pack(pack, eboot)
        rests, inverses, _ = skin.rest_hierarchy(programs, resource)
        mapping, fields = [], []
        for node in nodes:
            local_offset = node['byte_range'][0] - pac.table()[1][0]
            field = struct.unpack_from('<I', pac.entries[1], local_offset + 12)[0]
            fields.append(field)
            require(field <= 65535, 'source field truncates runtime116')
            if slot == 0:
                mapping.append(node['index'])
                require(hunter['bones'][node['index']] == {'parent': node['parent'],
                        'defaults': node['bind_components_S_R_T']}, 'main skeleton changed')
            elif slot < 6:
                require(field < len(MAPS[slot][1]), 'runtime116 outside original mapping')
                mapping.append(MAPS[slot][1][field])
            else:
                mapping.append(node['index'])
        tmh = assets.Tmh.from_bytes(pac.entries[2])
        require(len(tmh.images) == 1, 'selected pack needs one texture')
        image = tmh.images[0]
        require((image.width, image.height, image.mode, image.clut.mode) == (64, 64, 5, 1),
                'selected texture format changed')
        rgba = image.decode(palette=0)
        texture_path = PROJECT / f'assets/hunter_{pack}.png'
        assets.Image.frombytes('RGBA', (64, 64), rgba).save(texture_path)
        model = assets.model_data(pmo)
        surfaces = []
        for group in model['groups']:
            require(group['morph_count'] == 1, 'unsupported morph group')
            vertices, ge = [], group['positions_ge_normalized']
            require(group['uvs'] and len(group['uvs']) == len(ge), 'missing UVs')
            for position, influences in zip(ge, group['influences'], strict=True):
                row = []
                for bone, weight in influences:
                    if weight == 0:
                        continue
                    require(0 <= bone < len(nodes) and 0 <= mapping[bone] < (4 if slot == 6 else 21),
                            'nonzero influence lacks original mapped bone')
                    row.append({'bone': mapping[bone], 'source_bone': bone, 'weight': weight,
                                'local_bind': assets.world.transform(inverses[bone], position)})
                require(row and sum(i['weight'] for i in row) == 1, 'nonunit GE weights')
                vertices.append(row)
            surfaces.append({'material': group['material_index'], 'vertices': vertices,
                             'uvs': group['uvs'], 'indices': [i for tri in group['triangles'] for i in tri]})
        parts.append({'pack_id': pack, 'slot': slot, 'source': {
            'path': str(ROOT / f'databin/{pack:04d}.bin'), 'sha256': assets.digest(raw),
            'sha1': hashlib.sha1(raw).hexdigest(), 'sha1_table': assets.identity.span(
                assets.identity.EBOOT, eboot, shaoff, 20),
            'members': [assets.source(pack, raw, off, length) for off, length in pac.table()]},
            'source_runtime116_fields': fields, 'mapped_bones': mapping,
            'bones': [{'parent': n['parent'], 'defaults': n['bind_components_S_R_T'],
                       'inverse_bind_rows': inverses[i], 'rest_rows': rests[i]} for i, n in enumerate(nodes)],
            'materials': assets.plain(model['materials']), 'surfaces': surfaces,
            'texture': {'path': f'res://assets/hunter_{pack}.png', 'sha256': assets.digest(texture_path.read_bytes()),
                        'rgba_sha256': assets.digest(rgba), 'width': 64, 'height': 64,
                        'mode': image.mode, 'clut_mode': image.clut.mode, 'palette': 0,
                        'swizzled': image.swizzled}})
        originals.append((resource, model, inverses))
    require(sum(len(s['vertices']) for p in parts for s in p['surfaces']) == 3416, 'vertex count changed')
    require(sum(len(s['indices']) // 3 for p in parts for s in p['surfaces']) == 3032, 'triangle count changed')
    attachment = hunter['weapon_attach']
    weapon_nodes = parts[-1]['bones']
    weapon_local = [assets.world.pose_word(programs, n['defaults']) for n in weapon_nodes]
    weapon_local[0] = assets.world.rotation(attachment['Euler'])
    for i in range(3):
        for j in range(3):
            weapon_local[0][i][j] *= attachment['display_scale']
    for index, scale in ((2, [1, 1, attachment['weapon_node2_z_scale']]), (3, [1, 1, 1])):
        weapon_local[index] = skin.diagonal(scale)
        for i in range(3):
            weapon_local[index][i][3] = weapon_nodes[index]['defaults'][6 + i]
    for i, node in enumerate(weapon_nodes):
        node['drawn_local_rows'] = weapon_local[i]
    golden = []
    visual_binding = None
    # Actual shipped animation curves, sampled independently through original word producers.
    for primary, time in ((1001, 0), (1, 0), (8, 10), (28, 12), (47, 8), (1401, 56), (1431, 24), (1420, 50), (1428, 24), (1404, 16), (1405, 22), (1406, 30)):
        if f'{primary}:0' not in hunter['clips'] or f'{primary + 100}:1' not in hunter['clips']:
            continue
        values = [b['defaults'][:] for b in hunter['bones']]
        for group in range(2):
            clip = hunter['clips'][f'{primary + 100 * group}:{group}']
            for bone, node in zip(clip['bindings'], clip['nodes'], strict=True):
                for channel in node['channels']:
                    values[bone][channel['component']] = assets.clip_parser.sample(channel['keys'], time)
        values[1][6:9] = [0.0] * 3
        matrices = [assets.world.pose_word(programs, v) for v in values]
        currents, _ = skin.hierarchy(programs, originals[0][0]['bind_nodes'], matrices,
            [v[:3] for v in values], [1] * 3, assets.world.identity_matrix(), assets.world.identity_matrix())
        attach = [row[:] for row in currents[attachment['bone']]]
        origin = assets.world.transform(attach, attachment['translation'])
        for i in range(3):
            attach[i][3] = origin[i]
        weapon_currents, _ = skin.hierarchy(programs, originals[-1][0]['bind_nodes'], weapon_local,
            [n['defaults'][:3] for n in weapon_nodes], [1] * 3, assets.world.identity_matrix(), attach)
        if primary == 1001:
            _, hand_inverse = skin.inverse_producer(programs, currents[14], assets.world.identity_matrix())
            mount = assets.world.multiply(hand_inverse, weapon_currents[0])
            for i in range(3):
                mount[i][3] = 0.0
            visual_binding = {'kind': 'display_only_hand_rigid_binding', 'reference_primary': 1001,
                              'reference_time': 0, 'hand_bone': 14, 'hand_mount_rows': mount,
                              'rule': 'reference conditional node0 orientation relative to right hand; subsequent hand rotation and translation drive the whole original four-bone hierarchy'}
        samples = []
        for part_id, (part, (_, model, inverses)) in enumerate(zip(parts, originals, strict=True)):
            for surface_id, group in enumerate(model['groups']):
                for vertex_id in sorted({0, len(group['positions_ge_normalized']) // 2, len(group['positions_ge_normalized']) - 1}):
                    position = group['positions_ge_normalized'][vertex_id]
                    expected = [0.0] * 3
                    for bone, weight in group['influences'][vertex_id]:
                        if weight == 0:
                            continue
                        current = weapon_currents[bone] if part_id == 6 else currents[part['mapped_bones'][bone]]
                        render = skin.render_producer(programs, inverses[bone], current)
                        point = assets.world.transform(render, position)
                        expected = [x + weight * y for x, y in zip(expected, point)]
                    samples.append({'part': part_id, 'surface': surface_id, 'vertex': vertex_id, 'position': expected})
        golden.append({'primary': primary, 'time': time, 'samples': samples})
    require(golden, 'no original pose goldens')
    data = {'schema_version': 1, 'display_scale': 0.01, 'axis_conversion': 'none',
            'selection': {'pack_ids': list(PACKS), 'equipment_id': 1, 'weapon_type': 0,
                          'label': '1877/2027/2059/2589/2927/3086 + 3389', 'live_equipment_identity': None},
            'sources': {'eboot': {'path': str(ROOT / assets.identity.EBOOT), 'sha256': assets.digest(eboot)},
                        'hunter_data': {'path': str(PROJECT / 'assets/hunter_data.json'), 'sha256': assets.digest((PROJECT / 'assets/hunter_data.json').read_bytes())},
                        'weapon_producer': assets.identity.span(assets.identity.EBOOT, eboot, assets.identity.eoff(0x088d68b0), 7148),
                        'format_decoder': {'path': str(assets.VENDOR), 'pinned_commit': assets.COMMIT},
                        'bone_mapping': sources, 'runtime': semantics,
                        'consumers': [{'path': str(ROOT / f'decomp/{name}.c'), 'sha256': assets.digest((ROOT / f'decomp/{name}.c').read_bytes())}
                                      for name in ('08860054', '088d17b0', '088d64dc', '088d6704')],
                        'exporter': {'path': str(Path(__file__).resolve()), 'sha256': assets.digest(Path(__file__).read_bytes())}},
            'parts': parts, 'weapon_attachment': attachment, 'visual_binding': visual_binding, 'producer_goldens': golden,
            'validation': {'vertices': 3416, 'triangles': 3032, 'sha1_identities': 7, 'textures': 7},
            'limits': ['Chosen pack numbers only; no invented armor-set name or current-player identity.',
                       'Inverse binds use original 08860534 normalized-column producer, not generic inverse; nonorthogonal exact inverse remains unknown.',
                       'GE weights /128; inverse * GE normalized position, current * local bind; PMO and scene scales applied once.',
                       'Float64 producer model vs Godot float32 vectors; not PSP intermediate rounding or GE float24 conformance.',
                       'Drawn type0 is conditional node10+90 attachment; runtime effect mutations and full sheath switching unresolved.',
                       'Hand-grip rigid correction and back-mount sheath are display-only adaptations owned by HunterView, never original collision/damage.',
                       'Original GE lighting/blend/visibility flags are not fully reconstructed; display uses textured two-sided alpha-scissor materials.']}
    output = PROJECT / 'assets/hunter_appearance.json'
    output.write_text(json.dumps(data, ensure_ascii=False, separators=(',', ':'), allow_nan=False) + '\n')
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    data = export()
    print(json.dumps({'status': 'exported', **data['validation'],
                      'goldens': len(data['producer_goldens']),
                      'parts': [{'pack': p['pack_id'], 'bones': len(p['bones']), 'mapped': p['mapped_bones']}
                                for p in data['parts']]}, ensure_ascii=False))


if __name__ == '__main__':
    main()
