"""Remove the fused sword from the desert mercenary in source glTF space."""

from collections import defaultdict
from math import hypot


# Through the waist of the grip, below the first finger lobe (Y = 0.04744).
# No source vertex on the grip lies on this plane.
_CUT_Y = 0.0471


def _sword_mask(vertices, faces):
    # This broad phase also contains parts of the shoe and skirt. Only follow
    # edges reachable from the tip, welding exact POSITIONs across UV/mesh seams.
    positions = [
        v[:3] if v[1] < _CUT_Y and v[0] > 0.09 and v[2] > 0.11 else None
        for v in vertices
    ]
    tip = min((p for p in positions if p), key=lambda p: p[1], default=None)
    if not tip or tip[1] > -0.4999 or not (0.125 < tip[0] < 0.135 and 0.13 < tip[2] < 0.145):
        raise ValueError("Missing mercenary sword tip; cut before decimation or axis conversion")

    neighbors = defaultdict(list)
    for i, j, k in faces:
        a, b, c = positions[i], positions[j], positions[k]
        if a:
            neighbors[a].extend((b, c))
        if b:
            neighbors[b].extend((c, a))
        if c:
            neighbors[c].extend((a, b))

    sword = {tip}
    pending = [tip]
    while pending:
        for p in neighbors[pending.pop()]:
            if p and p not in sword:
                sword.add(p)
                pending.append(p)
    return bytearray(p in sword for p in positions)


def _intersection(low, high):
    # Always interpolate low -> high, even across oppositely indexed UV seams.
    if not low[1] < _CUT_Y < high[1]:
        raise ValueError("Sword component escaped the search region")
    t = (_CUT_Y - low[1]) / (high[1] - low[1])
    x, _, z, nx, ny, nz, u, v = (a + t * (b - a) for a, b in zip(low, high))
    if not (0.13 < x < 0.16 and 0.195 < z < 0.225):
        raise ValueError("Unexpected cut outside the grip")
    length = hypot(nx, ny, nz)
    return (x, _CUT_Y, z, nx / length, ny / length, nz / length, u, v)


def _cap(vertices, faces, boundary):
    # Trace the reverse of the retained side's rim by position, not UV index.
    if len(boundary) < 3:
        raise ValueError("Missing grip boundary")
    start = p = min(boundary)
    ring = []
    while p in boundary:
        ring.append(p)
        p = boundary.pop(p)
    if p != start or boundary:
        raise ValueError("Expected a single closed grip boundary")

    cx = sum(p[0] for p in ring) / len(ring)
    cz = sum(p[2] for p in ring) / len(ring)

    def cap_vertex(x, z):
        # Separate, flat-shaded UV island on a shaded fingertip in the 2048 atlas.
        # Interpolating the side UVs here would span four unrelated charts.
        u = (110.0 + 500.0 * (z - cz)) / 2048.0
        v = (653.0 - 500.0 * (x - cx)) / 2048.0
        return (x, _CUT_Y, z, 0.0, -1.0, 0.0, u, v)

    center = len(vertices)
    vertices.append(cap_vertex(cx, cz))
    vertices.extend(cap_vertex(x, z) for x, _, z in ring)
    for i, (x, _, z) in enumerate(ring):
        j = (i + 1) % len(ring)
        qx, _, qz = ring[j]
        # Positive XZ area gives -Y normals and verifies the fan stays inside.
        if (x - cx) * (qz - cz) <= (z - cz) * (qx - cx):
            raise ValueError("Invalid grip cap winding or non-star-shaped rim")
        faces.append((center, center + 1 + i, center + 1 + j))
    return len(ring)


def cut(vertices, faces):
    """Cut before decimation, replacing both lists in place and returning counts.

    Input: concatenated (x, y, z, nx, ny, nz, u, v) tuples and globally indexed
    triangles. Retained vertices keep their order and attributes; indices compact.
    A mismatched tip or cut contour raises ValueError before either list changes.
    """
    sword = _sword_mask(vertices, faces)
    remap = [-1] * len(vertices)
    kept = []
    for i, vertex in enumerate(vertices):
        if not sword[i]:
            remap[i] = len(kept)
            kept.append(vertex)

    intersections = {}

    def split(low, high):
        # Share cuts along indexed edges but preserve distinct seam attributes.
        edge = (low, high)
        if edge not in intersections:
            intersections[edge] = len(kept)
            kept.append(_intersection(vertices[low], vertices[high]))
        return intersections[edge]

    result = []
    boundary = {}
    removed = clipped = side_faces = 0
    for i, j, k in faces:
        count = sword[i] + sword[j] + sword[k]
        if count == 0:
            result.append((remap[i], remap[j], remap[k]))
        elif count == 3:
            removed += 1
        else:
            # Rotate the triangle so i -> j crosses from sword to hand.
            while not sword[i] or sword[j]:
                i, j, k = j, k, i
            a = split(i, j)
            if sword[k]:
                b = split(k, j)
                result.append((a, remap[j], b))
            else:
                b = split(i, k)
                result.append((a, remap[j], remap[k]))
                result.append((a, remap[k], b))
                side_faces += 1
            side_faces += 1
            clipped += 1
            start = kept[a][:3]
            if start in boundary:
                raise ValueError("Branched grip boundary")
            boundary[start] = kept[b][:3]

    cap_faces = _cap(kept, result, boundary)
    stats = dict(
        cut_y=_CUT_Y,
        vertices_before=len(vertices), vertices_after=len(kept),
        faces_before=len(faces), faces_after=len(result),
        removed_vertices=sum(sword), removed_faces=removed,
        clipped_faces=clipped, side_faces=side_faces,
        intersection_vertices=len(intersections),
        cap_vertices=cap_faces + 1, cap_faces=cap_faces,
    )
    vertices[:] = kept
    faces[:] = result
    return stats
