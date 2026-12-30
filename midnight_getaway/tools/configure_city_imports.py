"""After first Godot import, enable GPU compression and mipmaps on new city textures.

Run the Godot import command again after this script. Existing vehicle/person/city
imports are deliberately outside its scope.
"""
from pathlib import Path

root = Path(__file__).resolve().parents[1] / 'assets'
count = 0
for folder in ['city_expansion', 'surfaces']:
    for path in (root / folder).glob('*.jpg.import'):
        text = path.read_text()
        updated = text.replace('compress/mode=0', 'compress/mode=2').replace(
            'mipmaps/generate=false', 'mipmaps/generate=true')
        if updated != text:
            path.write_text(updated)
            count += 1
print('Updated', count, 'city texture imports')
