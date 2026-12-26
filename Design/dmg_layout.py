"""Writes the .DS_Store that tells Finder how to show the disk image's window.

    python3 Design/dmg_layout.py <mounted disk image> <background> <app>

Asking Finder to do it would need permission to control it, and would open a
window. It would also store the path of the build folder in the disk image.
"""
import os
import plistlib
import struct
import sys

disk, background, app = sys.argv[1:]
MAC_EPOCH = 2082844800   # seconds from 1904 to 1970


def alias():
    """An alias (version 2) to a file inside a folder of this disk."""
    path = os.path.join(disk, background)
    folder, name = os.path.split(background)
    volume = "TaboMac"
    here, root, parent = os.stat(path), os.stat(disk), os.stat(os.path.dirname(path))
    date = lambda s: int(s.st_birthtime) + MAC_EPOCH

    def field(tag, data):
        return struct.pack(">HH", tag, len(data)) + data + b"\0" * (len(data) % 2)

    def wide(s):
        return struct.pack(">H", len(s)) + s.encode("utf-16-be")

    def fixed(s, size):
        s = s.encode()
        return bytes([len(s)]) + s.ljust(size, b"\0")

    body = struct.pack(">H", 0) + fixed(volume, 27) + struct.pack(">I", date(root)) + b"H+" + struct.pack(">H", 5)
    body += struct.pack(">I", parent.st_ino) + fixed(name, 63) + struct.pack(">II", here.st_ino, date(here))
    body += b"\0" * 8 + struct.pack(">hhI", -1, -1, 0x00000D02) + b"\0" * 2 + b"\0" * 10
    body += field(0, folder.encode())
    body += field(1, struct.pack(">I", parent.st_ino))
    body += field(2, f"{volume}:{folder}:\0{name}".encode())
    body += field(14, wide(name)) + field(15, wide(volume))
    body += field(18, ("/" + background).encode()) + field(19, ("/Volumes/" + volume).encode())
    body += struct.pack(">HH", 0xFFFF, 0)
    return b"\0" * 4 + struct.pack(">HH", len(body) + 8, 2) + body


def blob(name, code, data):
    return struct.pack(">I", len(name)) + name.encode("utf-16-be") + code + b"blob" + struct.pack(">I", len(data)) + data


window = {"ShowStatusBar": False, "ShowToolbar": False, "ShowTabView": False, "ContainerShowSidebar": False,
          "ShowSidebar": False, "WindowBounds": "{{200, 408}, {640, 428}}"}
icons = {"viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias(),
         "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
         "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0, "arrangeBy": "none", "iconSize": 128.0,
         "textSize": 13.0, "labelOnBottom": True, "showItemInfo": False, "showIconPreview": True}
pack = lambda d: plistlib.dumps(d, fmt=plistlib.FMT_BINARY)
records = [blob(".", b"bwsp", pack(window)), blob(".", b"icvp", pack(icons)),
           struct.pack(">I", 1) + ".".encode("utf-16-be") + b"vSrnlong" + struct.pack(">I", 1),
           blob(app, b"Iloc", struct.pack(">II", 320, 182) + b"\xff" * 6 + b"\0\0")]

# The file: a small allocator with three blocks (itself, the tree, one leaf).
leaf = struct.pack(">II", 0, len(records)) + b"".join(records)
assert len(leaf) <= 4096
tree = struct.pack(">IIIII", 2, 0, len(records), 1, 4096)
info = struct.pack(">II", 3, 0) + struct.pack(">III", 2048 | 11, 32 | 5, 4096 | 12).ljust(1024, b"\0")
info += struct.pack(">I", 1) + b"\x04DSDB" + struct.pack(">I", 1)
free = {6: [64], 7: [128], 8: [256], 9: [512], 10: [1024], **{n: [1 << n] for n in range(13, 31)}}
for n in range(32):
    info += struct.pack(f">I{len(free.get(n, []))}I", len(free.get(n, [])), *free.get(n, []))
data = bytearray(4 + 8192)
data[0:4] = struct.pack(">I", 1)
for place, part in [(0, b"Bud1" + struct.pack(">III", 2048, 2048, 2048)), (32, tree), (2048, info), (4096, leaf)]:
    data[4 + place:4 + place + len(part)] = part
with open(os.path.join(disk, ".DS_Store"), "wb") as f:
    f.write(data)
