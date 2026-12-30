"""Verify final GLB payloads, budgets, provenance hashes and texture import settings."""
import hashlib
import json
import math
from pathlib import Path
import struct

root = Path(__file__).resolve().parents[1]
manifest = json.loads((root / 'tools/city_assets.json').read_text())
source_bytes = output_bytes = source_triangles = output_triangles = 0
for asset in manifest:
    path = root / 'assets/city_expansion' / (asset['id'] + '.glb')
    data = path.read_bytes()
    magic, version, length = struct.unpack_from('<4sII', data)
    assert magic == b'glTF' and version == 2 and length == len(data), path
    json_length = struct.unpack_from('<I', data, 12)[0]
    gltf = json.loads(data[20:20 + json_length])
    blob = data[28 + json_length:]
    triangles = 0
    for mesh in gltf['meshes']:
        for primitive in mesh['primitives']:
            assert primitive.get('mode', 4) == 4, path
            position = gltf['accessors'][primitive['attributes']['POSITION']]
            view = gltf['bufferViews'][position['bufferView']]
            offset = view.get('byteOffset', 0) + position.get('byteOffset', 0)
            for i in range(position['count']):
                xyz = struct.unpack_from('<3f', blob, offset + i * view.get('byteStride', 12))
                assert all(math.isfinite(x) for x in xyz), path
            index = gltf['accessors'][primitive['indices']]
            view = gltf['bufferViews'][index['bufferView']]
            offset = view.get('byteOffset', 0) + index.get('byteOffset', 0)
            code, width = {5121: ('B', 1), 5123: ('H', 2), 5125: ('I', 4)}[index['componentType']]
            values = struct.unpack_from('<' + code * index['count'], blob, offset)
            assert index['count'] % 3 == 0 and max(values) < position['count'], path
            triangles += index['count'] // 3
    assert triangles <= asset['triangles'], (path, triangles)
    receipt = json.loads(Path(str(path) + '.json').read_text())
    assert hashlib.sha256(data).hexdigest() == receipt['output_sha256'], path
    source = Path(asset['source'])
    assert hashlib.sha256(source.read_bytes()).hexdigest() == receipt['source_sha256'], source
    source_bytes += source.stat().st_size
    output_bytes += len(data)
    source_triangles += receipt['source_triangles']
    output_triangles += triangles
    print('pass ', asset['id'], triangles, 'triangles;', len(data), 'bytes')

textures = 0
for folder in ['city_expansion', 'surfaces']:
    for path in (root / 'assets' / folder).glob('*.jpg.import'):
        text = path.read_text()
        assert 'mipmaps/generate=true' in text and 'compress/mode=2' in text, path
        textures += 1
print('pass ', textures, 'texture imports use mipmaps and GPU compression')
print('TOTAL', source_triangles, '->', output_triangles, 'triangles;', source_bytes, '->', output_bytes, 'bytes')
print('ALL ASSET CHECKS PASSED')
