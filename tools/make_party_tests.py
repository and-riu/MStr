"""Makes synthetic party-list test screenshots: real party rows (1x, from beanguri's tests/frames/party_row_gh7_0.png)
stacked at the game's 17-pixel pitch, scaled like the game scales its UI, pasted on a real window screenshot.
usage: make_party_tests.py <party_row_gh7_0.png> <tests/images dir>"""
import sys
from pathlib import Path
from PIL import Image

row_path, out = Path(sys.argv[1]), Path(sys.argv[2])
row = Image.open(row_path).convert("RGBA")

def stack(rows):
    """1x list: one row at each given row index (a missing index = a gap)."""
    n = max(rows) + 1
    im = Image.new("RGBA", (row.width, 17 * (n - 1) + row.height), (0, 0, 0, 0))
    for k in rows:
        im.alpha_composite(row, (0, 17 * k))
    return im

cases = [
    ("play_expected-61375-44.26_mesos-34343_E-106_R-142.png", 2.0, Image.NEAREST, [0, 1, 2], (300, 300), "partysyn_expected-61375-44.26_party-3.png"),
    ("play_expected-61375-44.26_mesos-34343_E-106_R-142.png", 2.0, Image.NEAREST, [0, 2], (300, 300), "partysyn_gap_expected-61375-44.26_party-x.png"),
    ("lv33_live_expected-55064-39.71.png", 1.875, Image.BILINEAR, [0, 1, 2, 3], (1900, 260), "partysyn_lv33_expected-55064-39.71_party-4.png"),
    ("lv33_live_expected-55064-39.71.png", 1.875, Image.BILINEAR, [0, 1], (400, 500), "partysyn_lv33_two_expected-55064-39.71_party-2.png"),
    ("lv33_busy_expected-55813-40.25.png", 1.875, Image.BILINEAR, [0, 1, 2], (900, 400), "partysyn_covered_expected-55813-40.25_party-x.png"),
]
COVER = {"partysyn_covered_expected-55813-40.25_party-x.png": (900 + 91 * 1.875 + 30 * 1.875, 400 + 34 * 1.875 + 2, 1600, 600)}
for src, s, how, rows, pos, name in cases:
    bg = Image.open(out / src).convert("RGBA")
    lst = stack(rows)
    lst = lst.resize((round(lst.width * s), round(lst.height * s)), how)
    bg.alpha_composite(lst, pos)
    if name in COVER:                     # a window over the right half of the last row
        x0, y0, x1, y1 = (int(c) for c in COVER[name])
        bg.paste((120, 120, 130, 255), (x0, y0, x1, y1))
    bg.convert("RGB").save(out / name)
    print(name)
