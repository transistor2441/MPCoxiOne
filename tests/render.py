"""Draw tests/shots.json (what the simulated OXI ONE shows) as a contact sheet."""
import json, sys
from PIL import Image, ImageDraw
shots = json.load(open("tests/shots.json"))
W, H = 760, 300
sheet = Image.new("RGB", (W * 2, H * ((len(shots) + 1) // 2)), (30, 30, 34))
for n, (name, s) in enumerate(shots.items()):
    im = Image.new("RGB", (W, H), (30, 30, 34)); d = ImageDraw.Draw(im); d.text((10, 6), name, fill="white")
    o = bytes.fromhex(s["oled"]); scr = Image.new("RGB", (128, 64))
    for p in range(8):
        for x in range(128):
            for b in range(8):
                if o[p * 128 + x] >> b & 1: scr.putpixel((x, p * 8 + b), (190, 230, 255))
    im.paste(scr.resize((256, 128), 0), (10, 30))
    for i, c in enumerate(s["pads"]):
        x, y = i % 16, i // 16
        col = tuple(min(255, int((v / 46) ** 0.5 * 255)) for v in c)
        d.rounded_rectangle([280 + x * 29, 30 + y * 29, 305 + x * 29, 55 + y * 29], 4, fill=tuple(max(v, 42) for v in col))
    d.text((10, 170), "LEDs: " + str(s["buttons"]), fill=(180, 180, 180)); sheet.paste(im, (n % 2 * W, n // 2 * H))
sheet.save(sys.argv[1])
