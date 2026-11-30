"""Makes Resources/AppIcon.icns from the pixel-art source (10x scaled 32 x 32 sprite): the sprite with crisp
pixels (nearest neighbour, whole multiples) on a dark grey rounded square laid out on the macOS icon grid.
usage: make_icon.py tools/icon_source.png Resources/AppIcon.icns"""
import subprocess
import sys
import tempfile
from pathlib import Path
from PIL import Image, ImageDraw

src, out = Path(sys.argv[1]), Path(sys.argv[2])
big = Image.open(src).convert("RGBA")
block = 10
sprite = Image.new("RGBA", (big.width // block, big.height // block))
for y in range(sprite.height):
    for x in range(sprite.width):
        sprite.putpixel((x, y), big.getpixel((x * block + block // 2, y * block + block // 2)))
sprite = sprite.crop(sprite.getbbox())


def icon(size):
    """One square icon image of `size` pixels."""
    ss = 4 if size < 512 else 2                       # draw the plate larger, then shrink: smooth corners
    S = size * ss
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    body = round(S * 824 / 1024)
    off = (S - body) // 2
    radius = round(S * 185 / 1024)
    plate = Image.new("RGBA", (body, body), (0, 0, 0, 0))
    grad = Image.new("RGBA", (body, body))
    top, bottom = (84, 84, 92), (46, 46, 52)
    for yy in range(body):
        t = yy / max(1, body - 1)
        c = tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,)
        ImageDraw.Draw(grad).line([(0, yy), (body, yy)], fill=c)
    mask = Image.new("L", (body, body), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, body - 1, body - 1], radius=radius, fill=255)
    plate.paste(grad, (0, 0), mask)
    im.alpha_composite(plate, (off, off + round(S * 10 / 1024)))
    im = im.resize((size, size), Image.LANCZOS)
    # the sprite: the largest whole multiple that fits in ~72 % of the plate
    room = size * 824 / 1024 * 0.72
    k = max(1, int(room // max(sprite.size)))
    sp = sprite.resize((sprite.width * k, sprite.height * k), Image.NEAREST)
    if max(sp.size) > room * 1.15 or k == 1 and max(sprite.size) > room:   # tiny sizes: smooth shrink instead
        f = room / max(sprite.size)
        sp = sprite.resize((max(1, round(sprite.width * f)), max(1, round(sprite.height * f))), Image.LANCZOS)
    im.alpha_composite(sp, ((size - sp.width) // 2, (size - sp.height) // 2 + round(size * 10 / 1024)))
    return im


with tempfile.TemporaryDirectory() as tmp:
    iconset = Path(tmp) / "AppIcon.iconset"
    iconset.mkdir()
    for base in (16, 32, 128, 256, 512):
        icon(base).save(iconset / f"icon_{base}x{base}.png")
        icon(base * 2).save(iconset / f"icon_{base}x{base}@2x.png")
    icon(1024).save(out.parent.parent / "docs" / "icon.png")   # shown in the README
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(out)], check=True)
print(out)
