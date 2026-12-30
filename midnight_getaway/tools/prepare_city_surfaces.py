"""Extract only selected color maps from the user's texture ZIPs, capped at 1K."""
import hashlib
import io
import json
from pathlib import Path
import zipfile
from PIL import Image

target = Path(__file__).resolve().parents[1] / 'assets/surfaces'
target.mkdir(parents=True, exist_ok=True)
report = []
for name in ['clean_asphalt', 'brick_pavement_03', 'asphalt_06', 'grass_ground']:
    source = Path.home() / 'Downloads/textures' / (name + '_4k.blend.zip')
    with zipfile.ZipFile(source) as archive:
        member = next(n for n in archive.namelist() if '_diff_' in n)
        image = Image.open(io.BytesIO(archive.read(member))).convert('RGB')
        original = image.size
        image.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
        output = target / (name + '.jpg')
        image.save(output, quality=88)
    report.append(dict(source=str(source), member=member, input_size=original,
        output_size=image.size, bytes=output.stat().st_size,
        sha256=hashlib.sha256(output.read_bytes()).hexdigest()))
(target / 'sources.json').write_text(json.dumps(report, indent=2) + '\n')
