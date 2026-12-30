"""Rebuild selected local sources; originals are read-only. Run with Python 3.

    python3 midnight_getaway/tools/rebuild_city_assets.py [asset-id ...]
"""
import json
from pathlib import Path
import subprocess
import sys

TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
assets = json.loads((TOOLS / 'city_assets.json').read_text())
for asset in assets:
    if len(sys.argv) > 1 and asset['id'] not in sys.argv[1:]:
        continue
    target = ROOT / 'assets/city_expansion' / (asset['id'] + '.glb')
    log = target.with_suffix('.log')
    args = ['blender', '-b', '-t', '6', '-P', str(TOOLS / 'prepare_building.py'), '--',
            asset['source'], str(target), str(asset['triangles']), str(asset['texture'])]
    if asset.get('reskin'):
        args.append('--reskin')
    print('Preparing', asset['id'], flush=True)
    with log.open('w') as stream:
        subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, check=True)
    print(json.loads(Path(str(target) + '.json').read_text())['triangles'], 'triangles', flush=True)
