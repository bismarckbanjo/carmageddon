#!/usr/bin/env python3
"""Close the cracks between UV islands in decimated pedestrian GLBs.

Decimation shrank every UV island away from its neighbours. For each vertex on an open
border, find the facing border and move the vertex just past the middle of the gap, so
both sides overlap slightly. The strip lost in the gap still exists in the texture, so UVs
slide outwards by the same amount and reveal it instead of stretching. Materials become double-sided, so a leftover pinhole shows
the inside of the clothing instead of the sky. Triangles and textures are unchanged.

Run once on each original model (needs numpy):  python3 close_mesh_cracks.py IN.glb OUT.glb
"""
import json
import struct
import sys
from collections import defaultdict

import numpy as np

MAX_GAP = 0.045     # metres; wider openings are treated as intentional
OVERLAP = 0.004     # how far each side continues past the middle
MAX_MOVE = 0.03     # total per vertex, so nothing gets dragged across the body
MAX_UV_SLIDE = 0.007  # metres; further out the texture belongs to another island
PASSES = 3
DTYPES = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}


def view(gltf, blob, index, width):
    acc = gltf["accessors"][index]
    bv = gltf["bufferViews"][acc["bufferView"]]
    dtype = np.dtype(DTYPES[acc["componentType"]])
    if bv.get("byteStride", width * dtype.itemsize) != width * dtype.itemsize:
        raise SystemExit("interleaved buffers are not supported")
    start = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return np.frombuffer(blob, dtype, acc["count"] * width, start).reshape(-1, width)


def closest_on_segments(p, a, b):
    d = b - a
    t = np.clip(((p - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-12), 0.0, 1.0)
    q = a + d * t[:, None]
    return q, np.linalg.norm(q - p, axis=1)


def close_gaps(pos, tris):
    """One pass over welded positions. Returns moved positions and the number moved."""
    edges = defaultdict(list)
    winding = {}
    for t in tris:
        for k in range(3):
            a, b, c = t[k], t[(k + 1) % 3], t[(k + 2) % 3]
            if a != b:
                edges[(min(a, b), max(a, b))].append(c)
                winding[(min(a, b), max(a, b), c)] = 1.0 if a < b else -1.0
    border = [(a, b, cs[0]) for (a, b), cs in edges.items() if len(cs) == 1]
    seg = np.array([(a, b) for a, b, _ in border])
    pa, pb = pos[seg[:, 0]], pos[seg[:, 1]]

    corner = pos[np.array([c for _, _, c in border])]
    facing = np.cross(pb - pa, corner - pa)
    # Border edges are stored in arbitrary order; use the triangle winding for the sign.
    facing *= np.array([winding[(a, b, c)] for a, b, c in border])[:, None]
    facing /= np.maximum(np.linalg.norm(facing, axis=1), 1e-12)[:, None]

    outward = defaultdict(lambda: np.zeros(3))
    normal = defaultdict(lambda: np.zeros(3))
    near = defaultdict(set)
    for i, (a, b, c) in enumerate(border):
        normal[a] += facing[i]
        normal[b] += facing[i]
        along = pos[b] - pos[a]
        length = np.linalg.norm(along)
        if length < 1e-9:
            continue
        along /= length
        out = pos[a] - pos[c]
        out -= along * out.dot(along)
        size = np.linalg.norm(out)
        if size > 1e-9:
            for v in (a, b):
                outward[v] += out / size
        near[a].add(b)
        near[b].add(a)

    moved = pos.copy()
    count = 0
    for v, out in outward.items():
        size = np.linalg.norm(out)
        if size < 0.1:
            continue
        out = out / size
        # Skip the border edges this vertex belongs to and their direct neighbours.
        own = near[v] | {v}
        ok = ~np.isin(seg, list(own)).any(1)
        # Only join sheets facing the same way, so a leg never snaps onto a skirt.
        up = normal[v] / max(np.linalg.norm(normal[v]), 1e-9)
        ok &= facing @ up > 0.3
        q, dist = closest_on_segments(pos[v], pa, pb)
        ok &= np.abs((q - pos[v]) @ up) < 0.6 * dist
        dist[~ok] = np.inf
        i = int(dist.argmin())
        if not 1e-6 < dist[i] < MAX_GAP:
            continue
        step = q[i] - pos[v]
        if step.dot(out) < 0.25 * dist[i]:
            continue  # facing border is not ahead: already overlapping
        moved[v] = pos[v] + step * 0.5 + step / dist[i] * OVERLAP
        count += 1
    return moved, count


def limit(vectors, longest):
    size = np.linalg.norm(vectors, axis=1, keepdims=True)
    return vectors * np.minimum(1.0, longest / np.maximum(size, 1e-12))


def slide_uvs(verts, uvs, tris, weld, shift):
    """Extend each triangle's texture mapping out to the moved vertices."""
    p, t = verts[tris], uvs[tris]
    e = np.stack([p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]], 1)
    d = np.stack([t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]], 1)
    area = np.linalg.norm(np.cross(e[:, 0], e[:, 1]), axis=1)
    # Ignore slivers, whose mapping is unreliable.
    longest = np.maximum((e ** 2).sum(2).max(1), 1e-12)
    use = area > 0.08 * longest
    grad = np.einsum("nij,njk->nik", np.linalg.pinv(e[use]), d[use])

    # Vertices duplicated along the slice seams share one result.
    key = np.column_stack([weld, np.round(uvs * 1e5).astype(np.int64)])
    _, group = np.unique(key, axis=0, return_inverse=True)
    group = group.ravel()
    total = np.zeros((group.max() + 1, 3, 2))
    weight = np.zeros(group.max() + 1)
    for k in range(3):
        g = group[tris[use][:, k]]
        np.add.at(total, g, grad * area[use][:, None, None])
        np.add.at(weight, g, area[use])
    total /= np.maximum(weight, 1e-12)[:, None, None]
    return uvs + np.einsum("ni,nij->nj", limit(shift, MAX_UV_SLIDE), total[group])


def main(src, dst):
    data = open(src, "rb").read()
    json_len = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + json_len])
    blob = bytearray(data[28 + json_len:])

    parts, verts, uvs, tris, base = [], [], [], [], 0
    for node in gltf["nodes"]:
        if "mesh" not in node:
            continue
        if "rotation" in node or "scale" in node or "matrix" in node:
            raise SystemExit("only translated mesh nodes are supported")
        offset = np.array(node.get("translation", [0, 0, 0]), dtype=np.float64)
        for prim in gltf["meshes"][node["mesh"]]["primitives"]:
            index = prim["attributes"]["POSITION"]
            local = view(gltf, blob, index, 3)
            uv_index = prim["attributes"]["TEXCOORD_0"]
            parts.append((index, uv_index, offset, base, len(local)))
            uvs.append(view(gltf, blob, uv_index, 2).astype(np.float64))
            verts.append(local + offset)
            tris.append(view(gltf, blob, prim["indices"], 1).reshape(-1, 3).astype(int) + base)
            base += len(local)
    verts = np.vstack(verts)
    _, weld = np.unique(np.round(verts / 1e-5).astype(np.int64), axis=0, return_inverse=True)
    weld = weld.ravel()
    pos = np.zeros((weld.max() + 1, 3))
    pos[weld] = verts
    uvs, tris = np.vstack(uvs), np.vstack(tris)
    welded_tris = weld[tris]
    start = pos.copy()
    counts = []
    for _ in range(PASSES):
        pos, n = close_gaps(pos, welded_tris)
        counts.append(n)
        pos = start + limit(pos - start, MAX_MOVE)

    shift = (pos - start)[weld]
    new_uvs = slide_uvs(verts, uvs, tris, weld, shift)

    def store(index, values):
        acc = gltf["accessors"][index]
        at = gltf["bufferViews"][acc["bufferView"]].get("byteOffset", 0) + acc.get("byteOffset", 0)
        values = values.astype(np.float32)
        blob[at:at + values.nbytes] = values.tobytes()
        if "min" in acc:
            acc["min"] = values.min(0).tolist()
            acc["max"] = values.max(0).tolist()

    for index, uv_index, offset, first, n in parts:
        store(index, (verts + shift)[first:first + n] - offset)
        store(uv_index, new_uvs[first:first + n])

    for material in gltf.get("materials", []):
        material["doubleSided"] = True

    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(dst, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob)))
        f.write(struct.pack("<I4s", len(text), b"JSON") + text)
        f.write(struct.pack("<I4s", len(blob), b"BIN\0") + blob)
    print(f"{src}: moved per pass {counts}, largest move {np.linalg.norm(shift, axis=1).max() * 1000:.0f} mm")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
