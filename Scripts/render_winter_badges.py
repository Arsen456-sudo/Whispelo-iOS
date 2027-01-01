# SPDX-License-Identifier: AGPL-3.0-only
"""Rebuild winter sprite atlases and animation tracks from Brand SVGs using Pillow and resvg-py. All transforms use 512-point artboards."""

from pathlib import Path
import xml.etree.ElementTree as ET
import json, copy, io, math

import resvg_py
from PIL import Image

root = Path(__file__).resolve().parents[1]
assets = root / "Signal/Images.xcassets"
ET.register_namespace("", "http://www.w3.org/2000/svg")
ET.register_namespace("xlink", "http://www.w3.org/1999/xlink")
rigs = {}
images = {}


def start(name, *motion):
    global doc, layers, parts, used, leaves
    doc = ET.parse(root / "Brand" / ("Whisp-" + name + ".svg")).getroot()
    layers = rigs[name] = []
    parts = images[name] = []
    used = set()

    def walk(n, key):
        if len(n):
            for j, c in enumerate(n):
                yield from walk(c, key + (j,))
        else:
            yield key

    leaves = list(walk(doc[-1], ()))
    part("", 256, 256, *motion, parent=-1)


def part(spec, x, y, *tracks, parent=0):
    idx = len(layers)
    for track in tracks:
        delta = track["values"][-1] - track["values"][0]
        if track["key"] == "transform.rotation.z":
            delta = math.remainder(delta, 2 * math.pi)
        assert abs(delta) < 0.0001, track
    layers.append(dict(parent=parent, pivot=[x, y], tracks=tracks))
    if not spec:
        return idx
    keys = set()
    for item in spec.split():
        if item == "*":
            keys.update(set(leaves) - used)
            continue
        *pre, last = item.split(".")
        for n in range(int(last.split("-")[0]), int(last.split("-")[-1]) + 1):
            prefix = tuple(map(int, pre + [n]))
            keys.update(k for k in leaves if k[: len(prefix)] == prefix)
    assert keys and not keys & used, (spec, keys & used)
    used.update(keys)
    tmp = copy.deepcopy(doc)

    def prune(n, key):
        for j, c in enumerate(list(n)):
            path = key + (j,)
            if any(k[: len(path)] == path for k in keys):
                prune(c, path)
            else:
                n.remove(c)

    prune(tmp[-1], ())
    img = Image.open(
        io.BytesIO(
            resvg_py.svg_to_bytes(
                svg_string=ET.tostring(tmp, encoding="unicode"),
                width=512,
                height=512,
                skip_system_fonts=True,
            )
        )
    ).convert("RGBA")
    box = img.getbbox()
    assert box, spec
    layers[idx]["origin"] = box[:2]
    parts.append((idx, img.crop(box)))
    return idx


def finish():
    assert set(leaves) == used, set(leaves) - used


def t(k, d, v, p=0):
    return dict(key=k, duration=d, values=v, phase=p)


def r(d, v, p=0):
    return t("transform.rotation.z", d, [round(math.radians(x), 5) for x in v], p)


def y(d, v, p=0):
    return t("transform.translation.y", d, v, p)


def x(d, v, p=0):
    return t("transform.translation.x", d, v, p)


def s(d, v, p=0):
    return t("transform.scale", d, v, p)


def a(d, v, p=0):
    return t("opacity", d, v, p)


def blink(d, p=0):
    return t("transform.scale.y", d, [1] * 8 + [0.05] + [1] * 12 + [0.05] + [1] * 6, p)


def pop(d, p=0):
    return s(d, [1, 1.32, 0.88, 1, 1], p)


def glow(d, p=0):
    return a(d, [1, 0.45, 0.95, 0.65, 1], p)


def bounce(d):
    return y(d, [6, -21, 4, -5, 6])


def sway(d, b):
    return r(d, [0, b, 0, -b, 0])


start("New-Year-2027", sway(4, 4))
part("0-5 15", 256, 256)
part("6", 256, 150, glow(2))
part("7", 256, 220, glow(1.6), s(3, [1, 0.91, 1]))
h = part("8.0-2 9", 256, 275, y(2, [3, -12, 3]), sway(4, 6))
part("8.3-6", 220, 183, sway(2, 10), parent=h)
part("10 11", 256, 261, blink(3), x(4, [0, -9, 0, 9, 0]), parent=h)
part("12", 256, 280, pop(2), parent=h)
part("13", 256, 282, glow(2), parent=h)
part("14", 256, 394, s(2, [1, 1.12, 1]), y(2, [0, -7, 0]))
finish()
start("PolarNight", sway(4, 4))
part("0 1 2.0", 256, 250)
part("2.1", 256, 130, x(4, [-18, 22, -18]), glow(4))
part("2.2", 204, 107, y(4, [0, -17, 0]))
part("2.3-5", 256, 250)
for i in range(3):
    part("2." + str(i + 6), [142, 370, 260][i], 339, r(3, [-4, 5, -4], i * 0.24))
part("2.9 3-8", 256, 256)
part("2.10 2.11", 256, 145, glow(1.5))
part("9", 256, 426, pop(2))
finish()
start("FrostFox", bounce(3))
part("0.0-1", 304, 365, sway(2, 17))
part("0.2-3", 256, 350)
part("0.4-5", 337, 384, r(4, [0, 180, 360]))
h = part("", 256, 306, sway(4, 11))
for j in range(2):
    part(
        "1." + str(j),
        120 + j * 272,
        173,
        r(2, [0, (-1) ** j * 17, -6, 0, 0], 0.12 * j),
        parent=h,
    )
part("1.2-4", 256, 240, parent=h)
part("1.5-6", 256, 235, blink(3), x(4, [-9, 9, -9]), parent=h)
part("1.7-8", 256, 304, pop(2), parent=h)
part("1.9", 256, 270, glow(2), parent=h)
part("1.10-11", 290, 85, sway(2, 14), parent=h)
finish()
start("Jingle", y(2, [0, -13, 0]))
h = part("0.0-5", 256, 125, r(3, [0, 25, -22, 20, -12, 5, 0, 0, 0]))
part("0.6", 256, 340, sway(1, 30), parent=h)
part("0.7-8", 256, 350, parent=h)
part("0.9-11", 256, 106, sway(1, -9), s(1, [1, 1.09, 1]), parent=h)
part("0.12", 256, 268, pop(1.5), glow(1), parent=h)
finish()
start("MintGift", r(3, [0, -6, 6, -4, 0, 0, 0]))
part("0.0-2", 256, 384)
part("0.3", 256, 348, glow(1.5), s(1.5, [0.91, 1.12, 0.91]))
h = part(
    "1.3-5", 256, 200, y(3, [0, 8, -43, -32, 4, -6, 0]), r(3, [0, 0, -8, 6, 0, 0, 0])
)
part("1.0-2", 256, 155, s(1.5, [1, 0.82, 1.1, 1]), parent=h)
part("1.6", 140, 146, sway(1.5, 9), parent=h)
finish()
start("Penguin", sway(2, 7))
part("0.0", 256, 395, sway(1, -4), y(1, [0, -15, 0]))
h = part("0.1", 256, 360, y(1, [0, -19, 0]))
part("1", 395, 320, r(2, [0, -50, 0, -46, 0, 0]), parent=h)
part("2.0-1", 256, 230, parent=h)
part("2.2-5", 256, 233, s(1, [1, 1.085, 1]), parent=h)
part("2.6-7", 256, 278, sway(1, -7), parent=h)
part("2.8 2.10", 256, 205, blink(3), parent=h)
part("2.9", 256, 237, pop(1), parent=h)
part("2.11", 256, 237, glow(2), parent=h)
finish()
start("Crystal", r(6, [0, 360]))
for i in range(6):
    part("0." + str(i), 256, 256, s(2, [1, 0.77, 1], i / 6))
part("0.6-7", 256, 256, r(6, [0, -720]))
part("0.8", 256, 256, s(2, [1, 0.82, 1]))
part("0.9", 256, 256, r(3, [0, 360]), pop(2))
finish()
start("Ginger", bounce(1.5), sway(3, 14))
part("0.0", 256, 256)
part("0.1 0.4", 256, 242, a(2, [1, 0.82, 1]))
part("0.2", 256, 146, blink(3))
part("0.3", 256, 177, pop(1.5))
part("0.5-6", 256, 250, sway(1.5, 14))
for i in range(2):
    part("0." + str(7 + i) + " 0.9." + str(i), 256, 320 + 46 * i, pop(1.5, i * 0.25))
finish()

start("Cocoa", sway(3, 7), bounce(3))
part("0-3 5", 256, 300)
part("4", 256, 206, t("transform.scale.y", 2, [1, 0.84, 1]))
part("6-7 9-10", 230, 322, blink(3))
part("8 11", 230, 350, glow(2))
part("12", 230, 337, pop(2))
part("13.0-1", 206, 108, y(2, [1, -26, 2, 1]), sway(2, 13))
part("13.2", 334, 91, pop(1.5), r(6, [0, 360]))
finish()
start("Lantern", y(3, [0, -20, 0]))
part("0-1", 256, 97)
h = part("2-4", 256, 100, sway(3, 13))
part("5", 256, 159, s(3, [1, 0.96, 1]), parent=h)
part("6", 155, 245, glow(1), parent=h)
part("7.0", 256, 290, glow(1.5), s(1.5, [1, 0.75, 1.1, 1]), parent=h)
part("7.1", 256, 288, r(6, [0, 360]), pop(1.5), parent=h)
part("7.2", 256, 287, pop(1), parent=h)
finish()
start("Snowman", bounce(3))
part("0", 256, 330)
for i in range(3):
    part(str(i + 1), 256, 313 + 51 * i, pop(2, i * 0.18))
part("4-5", 256, 246, sway(2, 5))
h = part("6.0", 256, 226, sway(3, 13))
hat = part("6.1 6.3", 256, 120, sway(1.5, -7), parent=h)
part("6.2", 349, 84, bounce(1.5), parent=hat)
part("6.4-5 6.7-8", 256, 184, blink(3), parent=h)
part("6.6 6.9", 256, 208, glow(2), parent=h)
part("6.10", 256, 195, pop(2), parent=h)
part("6.11", 247, 190, y(2, [7, 10, 7]), r(1.5, [4, 12, 4]), parent=h)
finish()
start("Fir")
part("0", 256, 433)
h = part("1", 256, 416, sway(3, 6))
part("2", 256, 324, glow(1.5), parent=h)
for i, (cx, cy) in enumerate(
    [(185, 227), (292, 285), (147, 353), (354, 382), (244, 400)]
):
    part(str(3 + i), cx, cy, pop(2, i * 0.2), a(2, [1, 0.79, 1], i * 0.2), parent=h)
for i, (cx, cy) in enumerate([(256, 90), (142, 295), (317, 369)]):
    part(
        "8." + str(i), cx, cy, sway(2, 16), s(2, [1, 0.56, 1.09, 1], i * 0.3), parent=h
    )
finish()
start("Luna", y(4, [-8, 13, -8]))
h = part("0", 256, 256, sway(4, 9))
part("1", 150, 120, glow(3), parent=h)
part("2", 187, 260, y(4, [-4, 7, -4]), parent=h)
part("3", 122, 291, pop(3), parent=h)
part("4", 320, 410, x(4, [-42, 19, -42]))
for i, (cx, cy) in enumerate([(345, 172), (443, 90), (250, 107)]):
    part(
        "5." + str(i),
        cx,
        cy,
        pop(2, i * 0.29),
        y(3, [-21, 11, -21], i * 0.22),
        r(3, [-16, 16, -16], i * 0.17),
    )
finish()
start("Owl")
part("0", 256, 435)
part("1-2", 256, 400, t("transform.scale.y", 2, [1, 0.91, 1]))
for i in range(2):
    part(str(3 + i), 184 + 139 * i, 417, s(2, [1, 0.85, 1], 0.5 * i))
h = part("5-7", 256, 265, r(4, [0, -14, -14, 0, 14, 14, 0]), y(2, [3, -12, 3]))
part("8", 256, 251, t("transform.scale.y", 2, [1, 1.38, 0.82, 1, 1]), parent=h)
eyes = part("", 256, 208, blink(3), x(4, [0, -22, -22, 19, 19, 0]), parent=h)
part("9.0 9.3", 256, 208, parent=eyes)
part("9.1-2 9.4-5", 256, 210, y(2, [0, 9, 0]), parent=eyes)
finish()
start("Skate", x(3, [-26, 20, -26]), y(3, [0, 0, -43, 0, 0]), sway(3, 11))
part("0-2 4", 256, 340)
part("3", 166, 126, sway(1.5, 6))
part("5", 250, 211, glow(1.5))
part("6", 146, 269, r(6, [0, 360]), pop(1.5))
for i in range(2):
    part(
        "7." + str(i),
        410 - 52 * i,
        183 - 68 * i,
        y(1.5, [20, -36, 20], 0.45 * i),
        s(1.5, [0.2, 1.3, 0.2], 0.45 * i),
    )
finish()
start("Mittens", y(3, [0, -15, 0]))
part("0", 256, 370, t("transform.scale.y", 1.5, [1, 0.76, 1]))
for i in range(2):
    h = part(
        "5.0.0-1" if i else "1-2",
        125 + 262 * i,
        370,
        r(2, [0, (-1) ** (i + 1) * 14, 0, (-1) ** i * 3, 0]),
        y(2, [-25, 9, -25], 0.5 * i),
    )
    part(
        "5.0.2" if i else "3",
        118 + 276 * i,
        216,
        pop(2, 0.5 * i),
        sway(2, 18),
        parent=h,
    )
    part("5.0.3" if i else "4", 256, 256, glow(2, 0.5 * i), parent=h)
finish()
start("Candle", y(4, [-9, 7, -9]))
part("0-1 3", 256, 340)
part("2", 255, 183, t("transform.scale.y", 3, [1, 1.23, 1]))
part("4", 187, 412, sway(2, 12))
part("5", 179, 424, pop(2))
part("6", 207, 395, pop(2, 0.45))
h = part(
    "7.0",
    256,
    173,
    r(2, [0, 14, -12, 5, -9, 17, 0]),
    t("transform.scale.y", 1.5, [1, 0.79, 1.06, 0.89, 1]),
)
part("7.1", 256, 136, pop(1), glow(1), parent=h)
finish()
start("Deer", sway(4, 9), y(2, [0, -14, 0]))
part("0", 256, 201, s(2, [1, 0.9, 1]))
part("1", 256, 229, t("transform.scale.y", 2, [1, 0.54, 1, 1, 1]))
part("2-3", 256, 294)
part("4-5 7-8", 256, 296, blink(3), x(4, [0, 9, 0, -9, 0]))
part("6 9", 256, 321, glow(1.5))
part("10-11", 256, 392, pop(2))
h = part("12.0", 256, 345, s(2, [1, 1.28, 1, 1.18, 1, 1, 1]))
part("12.1", 224, 339, x(2, [0, 34, 0]), parent=h)
finish()


# Messenger collection. The layered SVGs also provide the static accessible variants.
start("Echo", sway(3, 5), bounce(2))
part("0-1 4", 256, 256)
part("2", 153, 265, r(3, [0, 360]))
part("3", 359, 265, r(3, [0, 360]))
for i in range(5):
    part(
        str(i + 5),
        222 + 17 * i,
        265,
        t("transform.scale.y", 1, [1, 0.25, 1.05, 0.52, 1], i * 0.17),
    )
part("10", 80, 80, sway(2, 12), y(2, [8, -13, 8]))
part("11", 434, 94, pop(2))
part("12", 474, 146, pop(2, 0.35))
finish()

start("Pulse", sway(2, 9), y(1, [0, -12, 0]))
part("0", 256, 224)
for i in range(4):
    part(
        "1." + str(i) + " 1.4." + str(i),
        256,
        390,
        t("transform.scale.y", 1, [1, 0.3, 0.84, 0.58, 1], i * 0.16),
    )
part("2", 256, 300, s(1, [1, 0.94, 1]))
part("3", 256, 267, blink(3), x(3, [0, 10, 0, -10, 0]))
part("4", 256, 298, glow(2))
part("5", 256, 283, pop(1))
part("6", 256, 262, s(1, [1, 1.05, 1]))
part("7", 256, 128, y(1, [3, -11, 3]), s(1, [1, 0.86, 1]))
part("8", 256, 415, pop(1), glow(1))
part("9", 92, 126, pop(2))
part("10", 415, 369, pop(2, 0.4))
finish()

start("Orbit", sway(6, 4))
part("0", 256, 271, r(6, [0, 360]))
part("1", 146, 297, sway(2, 10))
part("2", 366, 297, sway(2, -10))
h = part("3.0", 256, 278, y(2, [0, -12, 0]), sway(3, 5))
part("3.1", 256, 275, blink(3), x(3, [-6, 6, -6]), parent=h)
part("3.2", 256, 301, glow(2), parent=h)
part("3.3", 256, 289, pop(2), parent=h)
crown = part("4", 256, 175, sway(3, 7), y(2, [0, -13, 0]))
part("5", 256, 122, pop(2), parent=crown)
part("6", 256, 427, s(3, [1, 0.91, 1]))
part("7", 256, 427, s(1.5, [1, 0.85, 1]), sway(3, 9))
for i, (cx, cy) in enumerate([(77, 128), (435, 111), (398, 405), (132, 428)]):
    part(str(8 + i), cx, cy, r(3, [0, 360]), pop(2, i * 0.25), glow(2, i * 0.25))
finish()

for name in ["Sonata", "Aurora", "Eclipse"]:
    start(name, y(4, [0, -7, 0]))
    if name == "Sonata":
        part("0", 256, 256, sway(5, 3))
        part("1", 256, 256, y(2, [0, -10, 0]), glow(3))
        note = part("2", 256, 280, sway(2.6, 8), bounce(2.6))
        part("3", 256, 256, glow(1.3), parent=note)
    elif name == "Aurora":
        part("0", 256, 256, sway(6, 2))
        for i in range(19):
            part(f"1.{i}", 92+i*18, 240, y(3, [0, -22, 0], i/19), glow(3, i/19))
        part("2", 256, 256, sway(5, 5), glow(4))
        part("3", 256, 256, y(5, [0, 5, 0]))
    else:
        part("0", 256, 256, r(30, [0, 360]))
        part("1", 256, 256, s(3, [1, 1.035, 1]))
        part("2", 256, 256, x(6, [0, 28, 0]), y(6, [0, 22, 0]))
        part("3", 256, 256, sway(7, 16))
    for i, (cx, cy) in enumerate([(100,118),(400,99),(442,318),(120,406)]):
        part(str(i+4), cx, cy, pop(2.4, i/4), glow(2.4, i/4), r(5, [0,360]))
    finish()

for asset in ["Echo", "Pulse", "Orbit", "Sonata", "Aurora", "Eclipse", "Pells"]:
    name = "Pells" if asset == "Pells" else "Winter" + asset
    folder = assets / (name + ".imageset")
    folder.mkdir(exist_ok=True)
    source = (root / "Brand" / ("Whisp-" + asset + ".svg")).read_text(encoding="utf8")
    (folder / (name + ".png")).write_bytes(
        resvg_py.svg_to_bytes(
            svg_string=source, width=512, height=512, skip_system_fonts=True
        )
    )
    (folder / "Contents.json").write_text(
        json.dumps(
            {
                "images": [
                    {"filename": name + ".png", "idiom": "universal", "scale": "1x"}
                ],
                "info": {"author": "xcode", "version": 1},
                "properties": {"template-rendering-intent": "original"},
            },
            indent=2,
        )
        + "\n"
    )


def export(name, data):
    folder = assets / (name + ".dataset")
    folder.mkdir(exist_ok=True)
    (folder / "Contents.json").write_text(
        json.dumps(
            {
                "data": [{"idiom": "universal", "filename": name + ".bin"}],
                "info": {"author": "xcode", "version": 1},
            },
            indent=2,
        )
        + "\n"
    )
    (folder / (name + ".bin")).write_bytes(data)


for name, parts in images.items():
    atlas = Image.new("RGBA", (1024, 4096))
    left = top = line = 0
    for idx, image in sorted(parts, key=lambda p: -p[1].height):
        w, h = image.size
        if left + w + 4 > 1024:
            left = 0
            top += line + 4
            line = 0
        atlas.paste(image, (left + 2, top + 2))
        rigs[name][idx]["rect"] = [left + 2, top + 2, w, h]
        left += w + 4
        line = max(line, h)
    assert top + line + 4 < 4096
    buf = io.BytesIO()
    atlas.crop((0, 0, 1024, top + line + 4)).save(buf, "PNG")
    export("Motion-" + name, buf.getvalue())
export("WinterMotion", json.dumps(rigs, separators=(",", ":")).encode())
print(len(rigs), sum(map(len, rigs.values())))
