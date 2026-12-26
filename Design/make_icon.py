"""Draws the TaboMac app icon: two overlapping windows on a dark tile.

    python3 Design/make_icon.py Resources
"""
import math, os, sys
import cairocffi as cairo
from PIL import Image

out = sys.argv[1]
PI = math.pi
S, tile, m, r = 1024, 824, 100, 185
surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
ctx = cairo.Context(surf)


def rounded(x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -PI / 2, 0)
    ctx.arc(x + w - r, y + h - r, r, 0, PI / 2)
    ctx.arc(x + r, y + h - r, r, PI / 2, PI)
    ctx.arc(x + r, y + r, r, PI, 3 * PI / 2)
    ctx.close_path()


for i in range(14, 0, -1):
    ctx.set_source_rgba(0, 0, 0, 0.018)
    rounded(m - i, m + 10 - i * 0.4, tile + 2 * i, tile + 2 * i, r + i)
    ctx.fill()

grad = cairo.LinearGradient(0, m, 0, m + tile)
grad.add_color_stop_rgb(0, 0x2A / 255, 0x2A / 255, 0x2E / 255)
grad.add_color_stop_rgb(1, 0x0A / 255, 0x0A / 255, 0x0B / 255)
rounded(m, m, tile, tile, r)
ctx.set_source(grad)
ctx.fill_preserve()
ctx.set_source_rgba(1, 1, 1, 0.14)
ctx.set_line_width(4)
ctx.stroke()

# back window: outline only, hidden where the front window covers it
ctx.save()
ctx.rectangle(0, 0, S, S)
rounded(394 - 34, 446 - 34, 390 + 68, 290 + 68, 78)
ctx.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
ctx.clip()
rounded(262, 306, 390, 290, 46)
ctx.set_source_rgba(1, 1, 1, 0.6)
ctx.set_line_width(42)
ctx.stroke()
ctx.restore()

# front window: solid, with a title bar line
ctx.set_fill_rule(cairo.FILL_RULE_WINDING)
rounded(394, 446, 390, 290, 50)
ctx.set_source_rgb(1, 1, 1)
ctx.fill()
ctx.set_source_rgb(0.08, 0.08, 0.09)
for x in (446, 494):
    ctx.arc(x, 498, 15, 0, 2 * PI)
    ctx.fill()
ctx.rectangle(394, 540, 390, 14)
ctx.fill()

png = os.path.join(out, "AppIcon-1024.png")
surf.write_to_png(png)
Image.open(png).convert("RGBA").save(
    os.path.join(out, "AppIcon.icns"),
    sizes=[(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)])
os.remove(png)
