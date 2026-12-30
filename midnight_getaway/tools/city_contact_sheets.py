"""Arrange the four unaltered renders of each model into a labeled review sheet."""
from pathlib import Path
from PIL import Image, ImageDraw

folder = Path(__file__).resolve().parents[2] / 'docs/city-rebuild/previews'
for first in sorted(folder.glob('*-0.png')):
    key = first.stem[:-2]
    images = [folder / f'{key}-{side}.png' for side in range(4)]
    if not all(p.exists() for p in images):
        continue
    sheet = Image.new('RGB', (1600, 430), (35, 38, 45))
    for side, path in enumerate(images):
        image = Image.open(path)
        image.thumbnail((400, 400))
        sheet.paste(image, (side * 400, 30))
        ImageDraw.Draw(sheet).text((side * 400 + 8, 8), path.stem, fill='white')
    sheet.save(folder / (key + '-review.jpg'), quality=92)
