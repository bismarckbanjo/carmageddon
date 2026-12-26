#!/usr/bin/env python3
"""Back a building facade that is missing panels with a dark inner core.

Decimation dropped whole facade panels, so the sky shows through. This slices the model
into height bands, finds where the four facades sit in each, and adds stacked boxes just
behind them as a second surface. Cornices, balconies and signs are ignored, so the core
stays hidden. It is coloured from the building's own dark window texels, so missing
panels read as windows. Only for box-shaped, axis-aligned buildings.

Run once per model (needs numpy and Pillow):
    python3 add_building_core.py IN.glb OUT.glb TEXTURE.jpg INSET
INSET is in model units (buildings are about 2 units tall), e.g. 0.03.
"""
import json
import struct
import sys

import numpy as np
from PIL import Image

BANDS = 24
SAMPLES = 150_000


def read(gltf, blob, index, width):
    acc = gltf["accessors"][index]
    bv = gltf["bufferViews"][acc["bufferView"]]
    dtype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[acc["componentType"]]
    start = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return np.frombuffer(blob, dtype, acc["count"] * width, start).reshape(-1, width).copy()


def facade_box(points, facing, inset):
    """Corners of the box behind the facades around these samples, or None."""
    if len(points) < 20:
        return None
    planes = []
    for axis in (0, 2):
        for sign in (-1.0, 1.0):
            spread = points[:, axis] * sign
            back, front = np.percentile(spread, [1, 99])
            # Skip surfaces deep inside, then sit behind the recessed windows.
            limit = (back + front) / 2 + 0.45 * (front - back) / 2
            depth = spread[(facing[:, axis] * sign > 0.7) & (spread > limit)]
            if len(depth) < 20:  # this facade is missing altogether
                depth = np.array([front - 2 * inset])
            planes.append(sign * (np.percentile(depth, 8) - inset))
    x0, x1, z0, z1 = planes
    if x1 - x0 < 0.05 or z1 - z0 < 0.05:
        return None
    return np.array([(x0, z0), (x1, z0), (x1, z1), (x0, z1)])


def main(src, dst, texture, inset):
    data = open(src, "rb").read()
    json_len = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + json_len])
    blob = bytearray(data[28 + json_len:])
    if len(gltf["nodes"]) != 1 or len(gltf["meshes"][0]["primitives"]) != 1:
        raise SystemExit("expected a single untouched mesh")
    prim = gltf["meshes"][0]["primitives"][0]
    pos = read(gltf, blob, prim["attributes"]["POSITION"], 3).astype(np.float64)
    uv = read(gltf, blob, prim["attributes"]["TEXCOORD_0"], 2)
    tri = read(gltf, blob, prim["indices"], 1).reshape(-1, 3)

    rng = np.random.default_rng(1)
    p = pos[tri]
    cross = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    area = np.linalg.norm(cross, axis=1)
    pick = rng.choice(len(tri), SAMPLES, p=area / area.sum())
    bary = rng.dirichlet([1, 1, 1], SAMPLES)
    facing = cross[pick] / area[pick][:, None]
    points = np.einsum("nk,nkd->nd", bary, p[pick])
    coords = np.einsum("nk,nkd->nd", bary, uv[tri][pick]) % 1.0

    image = np.asarray(Image.open(texture).convert("RGB")).astype(float)
    h, w = image.shape[:2]
    px = np.column_stack([(coords[:, 0] * w).astype(int) % w, (coords[:, 1] * h).astype(int) % h])
    light = image[px[:, 1], px[:, 0]].mean(1)
    chosen = px[np.argsort(light)[int(SAMPLES * 0.1)]]
    core_uv = (chosen + 0.5) / [w, h]

    low, high = pos[:, 1].min(), pos[:, 1].max()
    roof = points[(facing[:, 1] > 0.8) & (points[:, 1] > low + 0.8 * (high - low))][:, 1]
    if len(roof):
        high = np.percentile(roof, 20) - inset
    levels = np.linspace(low, high, BANDS + 1)
    margin = (high - low) / BANDS  # overlap neighbours so the walls change smoothly
    verts, normals, faces = [], [], []

    def quad(corners, n):
        base = len(verts)
        verts.extend(corners)
        normals.extend([n] * len(corners))
        # glTF front faces are counter-clockwise; flip any fan facing the wrong way.
        for k in range(1, len(corners) - 1):
            a, b, c = corners[0], corners[k], corners[k + 1]
            face = (base, base + k, base + k + 1)
            if np.dot(np.cross(np.subtract(b, a), np.subtract(c, a)), n) < 0:
                face = face[::-1]
            faces.append(face)

    for y0, y1 in zip(levels[:-1], levels[1:]):
        near = (points[:, 1] >= y0 - margin) & (points[:, 1] <= y1 + margin)
        ring = facade_box(points[near], facing[near], inset)
        if ring is None:
            continue
        top = y1
        for i in range(len(ring)):
            a, b = ring[i], ring[(i + 1) % len(ring)]
            d = (b - a) / max(np.linalg.norm(b - a), 1e-9)
            quad([(a[0], y0, a[1]), (b[0], y0, b[1]), (b[0], top, b[1]), (a[0], top, a[1])], (d[1], 0.0, -d[0]))
        quad([(q[0], top, q[1]) for q in ring], (0.0, 1.0, 0.0))

    def append(array, kind, component, target):
        blob.extend(b"\0" * (-len(blob) % 4))
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": array.nbytes, "target": target})
        blob.extend(array.tobytes())
        acc = {"bufferView": len(gltf["bufferViews"]) - 1, "componentType": component, "count": len(array), "type": kind}
        if kind == "VEC3":
            acc["min"], acc["max"] = array.min(0).tolist(), array.max(0).tolist()
        gltf["accessors"].append(acc)
        return len(gltf["accessors"]) - 1

    index = np.array(faces, dtype=np.uint32).ravel()
    gltf["meshes"][0]["primitives"].append({
        "attributes": {
            "POSITION": append(np.array(verts, np.float32), "VEC3", 5126, 34962),
            "NORMAL": append(np.array(normals, np.float32), "VEC3", 5126, 34962),
            "TEXCOORD_0": append(np.tile(core_uv.astype(np.float32), (len(verts), 1)), "VEC2", 5126, 34962),
        },
        "indices": append(index, "SCALAR", 5125, 34963),
        "material": prim["material"],
    })
    blob.extend(b"\0" * (-len(blob) % 4))
    gltf["buffers"][0]["byteLength"] = len(blob)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(dst, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob)))
        f.write(struct.pack("<I4s", len(text), b"JSON") + text)
        f.write(struct.pack("<I4s", len(blob), b"BIN\0") + blob)
    print(f"{src}: core of {len(faces)} triangles, colour {image[chosen[1], chosen[0]].astype(int).tolist()}")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4]))
