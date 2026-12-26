"""Draws all the pixel art. How to use: python3 tools/scene.py FOLDER (needs Pillow)"""

import math, os, sys
from PIL import Image, ImageDraw

rgb = lambda c: tuple(bytes.fromhex(c[1:])) + (255,)
INK, W, G = "#14213D", 256, 100  # G is where the ground starts.


class Art:
    def __init__(s, w, h, bg=None):
        s.im = Image.new("RGBA", (w, h), rgb(bg) if bg else (0, 0, 0, 0))
        s.d = ImageDraw.Draw(s.im)

    def b(s, x, y, w, h, c):
        s.d.rectangle((x, y, x + w - 1, y + h - 1), fill=rgb(c))

    def hit(s, cx, r, x, y):  # Is this pixel inside the hill?
        if (cx, r) not in s.__dict__.setdefault("masks", {}):
            m = Image.new("L", s.im.size)
            ImageDraw.Draw(m).pieslice((cx - r, G - r, cx + r, G + r), 180, 360, fill=1)
            s.masks[cx, r] = m.load()
        return s.masks[cx, r][x, y]


# Night uses the same picture with other colors.
NIGHT = {
    "#6CC6F2": "#1A2547",
    "#A6E0F7": "#2B3B70",
    "#FFFFFF": "#4A5A8C",
    "#CDEBF8": "#36457A",
    "#57B96A": "#2A5F5B",
    "#3E9A55": "#214C4C",
    "#7BD07F": "#37736A",
    "#9A5B34": "#4F3140",
    "#5CC24A": "#357A5C",
    "#A5E86B": "#5BA57A",
}
STARS = (
    (70, 48),
    (12, 44),
    (138, 50),
    (28, 58),
    (104, 56),
    (156, 46),
    (196, 48),
    (222, 58),
    (246, 46),
    (184, 20),
    (6, 22),
    (52, 24),
    (88, 64),
    (118, 66),
    (64, 75),
    (208, 78),
)  # Keep the stars away from the text.
DUSK = {
    "#6CC6F2": "#E8805A",
    "#A6E0F7": "#FFC27A",
    "#FFFFFF": "#FFD9B8",
    "#CDEBF8": "#F5A98A",
    "#57B96A": "#5E8A55",
    "#3E9A55": "#4B7548",
    "#7BD07F": "#7FA45F",
    "#9A5B34": "#7E4630",
    "#5CC24A": "#6FA04A",
    "#A5E86B": "#C6D073",
}
DAY = {}


def sky(pal):
    C = lambda c: pal.get(c, c)
    a = Art(W, 108, C("#6CC6F2"))
    bayer = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
    for y in range(30, G):
        for x in range(W):
            if (y - 30) / 64 * 16 > bayer[y % 4][x % 4] + 0.5:
                a.im.putpixel((x, y), rgb(C("#A6E0F7")))
    return a.im


def stars(part):
    a = Art(W, 108)
    for i, (x, y) in enumerate(STARS):
        if i % 2 == part:
            a.b(x, y, 1, 1, "#FFF3B0")
            if i % 4 < 2:
                a.b(x - 1, y, 3, 1, "#FFF3B0")
                a.b(x, y - 1, 1, 3, "#FFF3B0")
    return a.im


PUFFS = dict(  # Each part is x, y, width and height. The last one is the shadow.
    big=((0, 0, 32, 5), (4, -4, 14, 4), (7, -7, 8, 3), (17, -3, 11, 3), (3, 5, 26, 1)),
    medium=((0, 0, 22, 4), (4, -3, 12, 3), (7, -5, 6, 2), (2, 4, 18, 1)),
    long=((0, 0, 28, 3), (12, -3, 11, 3), (5, -1, 9, 1), (3, 3, 21, 1)),
    small=((0, 0, 13, 3), (3, -2, 6, 2), (2, 3, 9, 1)),
    tiny=((0, 0, 9, 2), (3, -1, 4, 1), (1, 2, 6, 1)),
)
NEAR = (
    (8, 36, "big"),
    (74, 24, "medium"),
    (126, 57, "long"),
    (178, 29, "big"),
    (226, 47, "medium"),
)
FAR = (
    (46, 53, "small"),
    (92, 41, "tiny"),
    (128, 20, "small"),
    (160, 48, "tiny"),
    (212, 20, "tiny"),
    (246, 62, "small"),
)


def clouds(pal):
    """Big clouds on the top half, small ones that move slower on the bottom half."""
    C = lambda c: pal.get(c, c)
    a = Art(W, 216)
    for top, row in ((0, NEAR), (108, FAR)):
        for x, y, kind in row:
            parts = PUFFS[kind]
            for k, (dx, dy, w, h) in enumerate(parts):
                for o in (0, -W):
                    a.b(
                        x + dx + o,
                        top + y + dy,
                        w,
                        h,
                        C("#CDEBF8" if k == len(parts) - 1 else "#FFFFFF"),
                    )  # Continue on the other side.
    return a.im


HILLS = (
    (30, 34, "#57B96A", "#3E9A55"),
    (92, 26, "#57B96A", "#3E9A55"),
    (172, 40, "#57B96A", "#3E9A55"),
    (226, 24, "#57B96A", "#3E9A55"),
    (128, 18, "#7BD07F", "#57B96A"),
    (60, 15, "#7BD07F", "#57B96A"),
    (250, 16, "#7BD07F", "#57B96A"),
)


def hills(pal):
    C = lambda c: pal.get(c, c)
    a = Art(W, 108)
    for cx, r, c, e in HILLS:
        for o in (0, -W):
            a.d.pieslice((cx - r + o, G - r, cx + r + o, G + r), 180, 360, fill=rgb(C(c)))
        for i in range(r // 5):
            for o in (0, -W):
                a.b(cx - r // 2 + i * 11 % r + o, G - r // 2 + (i * 5) % (r // 3), 3, 3, C(e))
    a.b(0, G, W, 8, C("#9A5B34"))
    a.b(0, G, W, 5, C("#5CC24A"))
    a.b(0, G, W, 1, C("#A5E86B"))
    for x in range(0, W, 8):
        a.b(x, G + 5, 4, 1 + (x // 8 * 3) % 3, C("#5CC24A"))
    return a.im


def drifts(white, shade):
    """Snow for the hills and the ground at Christmas."""
    a = Art(W, 108)
    jag = (0, 1, 1, 2, 3, 3, 2, 1, 2, 2, 1, 0, 1, 3, 4, 3, 1)
    for n, (cx, r, _, _) in enumerate(HILLS):
        for o in (-W, 0, W):
            if cx + r + o < 0 or cx - r + o >= W:
                continue
            a.d.pieslice(
                (cx - r + o, G - r, cx + r + o, G + r), 180, 360, fill=(0, 0, 0, 0)
            )  # The front hill hides the snow behind it.
            for dx in range(-r, r + 1):
                x = cx + o + dx
                if not 0 <= x < W:
                    continue
                top = next((y for y in range(G - r, G) if a.hit(cx + o, r, x, y)), None)
                if top is None:
                    continue
                deep = int(r * 0.34 * (1 - abs(dx) / r) ** 0.8) + (
                    jag[(dx + r + n * 5) % 17] if abs(dx) < r * 0.85 else 0
                )
                if deep < 1:
                    continue
                a.b(x, top, 1, min(deep, G - top), white)
                if deep > 2:
                    a.b(x, top + deep - 1, 1, 1, shade)
    a.b(0, G, W, 4, white)
    for x in range(W):
        d = (1, 2, 2, 3, 2, 1, 0, 0, 1, 1, 0, 1, 2, 3, 3, 1)[x % 16]
        a.b(x, G + 4, 1, d + 1, white)
        a.b(x, G + 4 + d, 1, 1, shade)
    return a.im


def santa():
    """The robot with a Santa hat. The tip moves right, then left."""
    a = Art(216, 62)
    a.im.paste(robot(True), (0, 0))
    a.im.paste(robot(True, True), (0, 31))
    return a.im


def moon():
    a = Art(12, 12)
    a.d.ellipse((0, 0, 11, 11), fill=rgb("#FFF3B0"))
    hole = Image.new("L", (12, 12), 0)
    ImageDraw.Draw(hole).ellipse((-5, -3, 6, 8), fill=255)
    a.im.paste((0, 0, 0, 0), (0, 0), hole)
    return a.im.transpose(Image.FLIP_LEFT_RIGHT)


def brick():
    a = Art(16, 16, "#7C4527")
    for y, o in ((0, 0), (8, 8)):
        for x in (o - 16, o):
            a.b(x, y, 15, 7, "#B36E40")
            a.b(x, y, 15, 1, "#CC8651")
            a.b(x, y + 6, 15, 1, "#9A5B34")
    return a.im


def block(face, hi, lo):
    a = Art(18, 16)
    a.b(0, 0, 16, 16, INK)
    a.b(1, 1, 14, 14, face)
    a.b(1, 1, 14, 2, hi)
    a.b(1, 1, 2, 14, hi)
    a.b(2, 13, 13, 2, lo)
    a.b(13, 2, 2, 13, lo)
    for x, y in ((3, 3), (12, 3), (3, 12), (12, 12)):
        a.b(x, y, 1, 1, lo)
    return a.im


def robot(hat=False, tip_left=False):
    """The robot: walking, sad, off, worried, very sad, flickering and facing right."""
    a = Art(18 * 12, 31)
    for f in range(12):
        x, sad, off = f * 18 + 1, f in (2, 3), f in (4, 9)
        y = 11 + (f in (1, 3, 6, 8, 11)) + (3 if off else 0) + (f == 9)
        a.b(x, y, 16, 12, INK)
        a.b(x + 1, y + 1, 14, 10, "#F4F5F7")
        a.b(x + 1, y + 9, 14, 2, "#C3CBD8")
        if f < 10:
            a.b(x + 3, y + 2, 10, 6, INK)
        else:
            a.b(x + 1, y + 1, 2, 8, "#C3CBD8")
            a.b(x + 5, y + 2, 10, 6, INK)  # He is turned to the side.
        if off:
            for ex in (x + 4, x + 9):
                a.b(ex, y + 5, 3, 1, "#7DF0C0" if f == 9 and ex == x + 9 else "#8D97A6")
        elif sad:
            for ex in (x + 5, x + 9):
                a.b(ex, y + 4, 2, 2, "#FFB3A0")
            a.b(x + 4, y + 3, 2, 1, "#FFB3A0")
            a.b(x + 10, y + 3, 2, 1, "#FFB3A0")
        elif f in (5, 6):  # Worried.
            for ex in (x + 5, x + 9):
                a.b(ex, y + 4, 2, 1, "#FFE58A")
            a.b(x + 6, y + 6, 4, 1, "#FFE58A")
        elif f > 9:
            for ex in (x + 8, x + 12):
                a.b(ex, y + 3, 2, 3, "#7DF0C0")
        elif f > 6:  # Very sad.
            for ex in (x + 4, x + 9):
                a.b(ex, y + 4, 3, 1, "#FFB3A0")
            a.b(x + 6, y + 6, 4, 1, "#FFB3A0")
            a.b(x + 4, y + 5 + (f == 8), 1, 2, "#6CC6F2")
        else:
            for ex in (x + 5, x + 9):
                a.b(ex, y + 3, 2, 3, "#7DF0C0")
        if hat:
            # The tip of the hat points right, left, or down when he is off.
            rows = (
                ((4, 8), (4, 8), (5, 7), (6, 6), (8, 4))
                if not off
                else ((4, 8), (5, 8), (8, 5), (0, 0), (0, 0))
            )
            left = tip_left
            for i, (o, w) in enumerate(rows):
                if w:
                    a.b(x + (16 - o - w if left else o), y - 3 - i, w, 1, "#D8323C")
            px, py = (12, -5) if off else (11, -7)
            a.b(x + (16 - px - 2 if left else px), y + py, 2, 2, "#FFFFFF")
            a.b(x + 3, y - 2, 10, 2, "#FFFFFF")
        if off:
            a.b(x + 1, 28, 5, 3, "#FF5A1F")
            a.b(x + 10, 28, 5, 3, "#FF5A1F")
            a.b(x + 2, 26, 12, 2, INK)
        else:
            l, r = ((0, 2), (2, 0))[f % 2]
            t = y + 12
            if f > 9:
                a.b(x + 3, t, 3, 28 - l - t, INK)
                a.b(x + 3, 28 - l, 6, 3, "#FF5A1F")
                a.b(x + 10, t, 3, 28 - r - t, INK)
                a.b(x + 10, 28 - r, 6, 3, "#FF5A1F")
                continue
            a.b(x + 3, t, 3, 28 - l - t, INK)
            a.b(x + 2, 28 - l, 5, 3, "#FF5A1F")
            a.b(x + 10, t, 3, 28 - r - t, INK)
            a.b(x + 10, 28 - r, 5, 3, "#FF5A1F")
    return a.im


# The colors and the sign for each light.
LIGHTS = (
    ("#4DB8FF", "#FFFFFF", ""),
    ("#2C5F96", "#4DB8FF", ""),
    ("#FFD23F", "#FFFFFF", ""),
    ("#FFD23F", "#FFFFFF", "near"),
    ("#FF3B3B", "#FFFFFF", "x"),
    ("#8E2430", "#FF3B3B", "x"),
    ("#FF3B3B", "#FFFFFF", "lock"),
    ("#4DF0A0", "#FFFFFF", "near"),
    ("#4DF0A0", "#FFFFFF", "wide"),
    ("#C77DFF", "#FFFFFF", "?"),
    ("#6A3D96", "#C77DFF", "?"),
)
SIGNS = {
    "x": ("#...#", ".#.#.", "..#..", ".#.#.", "#...#"),
    "lock": (".###.", ".#.#.", "#####", "##.##", "#####"),
    "?": ("###..", "..##.", ".##..", ".....", ".#..."),
}


def tower():
    """The tower, drawn once for each light in LIGHTS."""
    a = Art(46 * len(LIGHTS), 62)
    for f, (lamp, shine, sign) in enumerate(LIGHTS):
        x = f * 46
        m = x + 23
        for y in range(20, 60):  # The two legs of the tower.
            w = 3 + (y - 20) * 8 // 40
            a.b(m - w - 1, y, 3, 1, INK)
            a.b(m + w - 1, y, 3, 1, INK)
        for y in range(20, 60):
            w = 3 + (y - 20) * 8 // 40
            a.b(m - w, y, 1, 1, "#C3CBD8")
            a.b(m + w, y, 1, 1, "#C3CBD8")
        for y0, y1 in ((22, 32), (32, 45), (45, 59)):  # The bars between the legs.
            w0, w1 = 3 + (y0 - 20) * 8 // 40, 3 + (y1 - 20) * 8 // 40
            a.d.line((m - w0 + 1, y0, m + w1 - 1, y1), fill=rgb("#5B6472"))
            a.d.line((m + w0 - 1, y0, m - w1 + 1, y1), fill=rgb("#5B6472"))
            a.b(m - w1, y1, w1 * 2 + 1, 1, INK)
        a.b(m - 14, 59, 9, 3, INK)
        a.b(m + 6, 59, 9, 3, INK)
        a.b(m - 13, 59, 7, 1, "#8D97A6")
        a.b(m + 7, 59, 7, 1, "#8D97A6")
        a.b(m - 5, 18, 11, 3, INK)
        a.b(m - 4, 18, 9, 1, lamp)
        a.b(m, 15, 1, 3, INK)
        a.b(m - 3, 8, 7, 7, INK)
        a.b(m - 2, 9, 5, 5, lamp)
        a.b(m - 2, 9, 2, 2, shine)
        white = set()
        for x0 in (m - 12, m + 8):  # The sign on both sides of the light.
            for y, row in enumerate(SIGNS.get(sign, ())):
                for k, c in enumerate(row):
                    if c == "#":
                        white.add((x0 + k, 9 + y))
        for r, dots in (
            (7, ((0, -2), (0, -1), (0, 0), (0, 1), (0, 2), (-1, -3), (-1, 3))),
            (
                12,
                (
                    (0, -3),
                    (0, -2),
                    (0, -1),
                    (0, 0),
                    (0, 1),
                    (0, 2),
                    (0, 3),
                    (-1, -5),
                    (-1, -4),
                    (-1, 4),
                    (-1, 5),
                    (-2, 6),
                    (-2, -6),
                ),
            ),
        ):
            if sign == "wide" or (sign == "near" and r == 7):
                for d in (1, -1):
                    for dx, dy in dots:
                        white |= {
                            (m + d * (r + dx) - (0 if d > 0 else 1) + k, 11 + dy) for k in (0, 1)
                        }
        for x, y in white:
            a.b(x - 1, y - 1, 3, 3, INK)  # A dark outline, so clouds can pass behind it.
        for x, y in white:
            a.b(x, y, 1, 1, "#FFFFFF")
    return a.im


def snow():
    a = Art(64, 96)
    for i in range(26):
        a.b((i * 37 + 5) % 63, (i * 53 + 7) % 95, 1 + (i % 4 == 0), 1 + (i % 4 == 0), "#FFFFFF")
    return a.im


def burst():
    """Coins and confetti. The first picture is empty."""
    a = Art(60 * 7, 48)
    colors = ("#FFD23F", "#FF5A1F", "#7DF0C0", "#FFFFFF", "#6CC6F2", "#FFD23F")
    for f in range(1, 7):
        t = f / 6
        for i in range(22):
            ang = math.pi * (0.12 + 0.76 * i / 21)
            v = 34 + (i * 7) % 17
            x, y = 30 + math.cos(ang) * v * t * 0.95, 44 - math.sin(ang) * v * 1.5 * t + 34 * t * t
            if 0 <= y < 47 and 1 <= x < 58:
                big = i % 3 == 0
                a.b(f * 60 + int(x), int(y), 2, 3 if big and f % 2 else 2, colors[i % 6])
    return a.im


def firework():
    """Fireworks in two colors. The first picture is empty."""
    a = Art(32 * 7, 64)
    for row, (c1, c2) in enumerate((("#FFD23F", "#FF5A1F"), ("#7DF0C0", "#FFFFFF"))):
        for f in range(1, 7):
            rad = (0, 2, 6, 10, 13, 14, 15)[f]
            for i in range(12):
                ang = i * math.pi / 6
                far = rad * (1 if i % 2 else 0.72)
                for k in range(1 if f in (1, 6) else 2):
                    x, y = (
                        16 + math.cos(ang) * (far - k * 3),
                        16 + math.sin(ang) * (far - k * 3) + (f > 4),
                    )
                    if f < 6 or i % 2:
                        a.b(
                            f * 32 + min(int(x), 30),
                            row * 32 + min(int(y), 30),
                            1 if k or f > 4 else 2,
                            1 if k or f > 4 else 2,
                            c1 if (i + k) % 2 else c2,
                        )
            if f == 1:
                a.b(f * 32 + 15, row * 32 + 15, 2, 2, "#FFFFFF")
    return a.im


def hack():
    """The robot hacking the tower while a code is checked."""
    a = Art(56 * 8, 62)
    m = 33  # The middle of the tower.
    lines = (
        (3, 0, 5),
        (7, 1, 2),
        (2, 1, 6),
        (5, 0, 3),
        (8, 0, 0),
        (4, 2, 4),
        (6, 0, 2),
        (3, 1, 5),
    )
    for f in range(8):
        x = f * 56
        a.b(x + 6, 44, 10, 6, INK)
        for r in range(3):  # Code moves up on his face.
            n, ind, more = lines[(f + r * 3) % 8]
            a.b(x + 7 + ind, 44 + r * 2, min(n, 8 - ind), 1, "#7DF0C0" if r else "#FFFFFF")
            if more and ind + n + 1 < 8:
                a.b(x + 7 + ind + n + 1, 44 + r * 2, 8 - ind - n - 1, 1, "#3E9A7C")
        a.b(x + 16, 50, 9, 3, INK)
        a.b(x + 17, 51, 7, 1, "#FF5A1F")
        a.b(x + 22, 49, 4, 5, INK)
        a.b(x + 23, 50, 2, 3, "#C3CBD8")  # The cable.
        a.b(x + 17 + (f * 2) % 6, 51, 2, 1, "#FFFFFF")
        for y in range(20, 58):  # Lights go up both legs.
            if (y + f * 2) % 16 < 5:
                w = 3 + (y - 20) * 8 // 40
                a.b(x + m - w, y, 1, 1, "#FFD23F")
                a.b(x + m + w, y, 1, 1, "#FFD23F")
    return a.im


def bits():
    """Ones and zeros that float up when a guest was let in without a code."""
    a = Art(56 * 32, 62)
    bits = {"0": ("###", "#.#", "#.#", "#.#", "###"), "1": (".#.", "##.", ".#.", ".#.", "###")}
    # One line for each number: where it is, when it starts, and how it moves.
    trips = (
        (1, 0, ("1", 0, 0), ("0", 1, 1), ("0", 2, 0), ("1", 1, 1)),
        (7, 5, ("0", 0, 1), ("0", 1, 0), ("1", 0, 0), ("1", 1, 0)),
        (13, 2, ("1", 1, 0), ("1", 0, 1), ("0", 1, 0), ("0", 0, 0)),
        (19, 7, ("0", 1, 0), ("1", 0, 0), ("1", 1, 1), ("0", 0, 0)),
    )
    for f in range(32):
        x = f * 56
        for k, (left, start, *ways) in enumerate(trips):
            t = (f + start) % 32
            digit, aside, flip = ways[t // 8]
            bx = left + aside
            by = 27 - (t % 8) * 2
            if flip and t % 8 > 3:
                digit = "10"[int(digit)]
            white = {
                (x + bx + c, by + r)
                for r, row in enumerate(bits[digit])
                for c, v in enumerate(row)
                if v == "#"
            }
            for px, py in white:
                a.b(px - 1, py - 1, 3, 3, INK)
            for px, py in white:
                a.b(px, py, 1, 1, "#7DF0C0" if k % 2 else "#FFD23F")
    return a.im


def idle():
    """The robot wondering, sleeping and charging."""
    a = Art(24 * 16, 48)
    e = "#7DF0C0"
    mark = (".###.", "#...#", "....#", "..##.", "..#..", ".....", "..#..")
    for f in range(4):
        x = f * 24
        look = (-2, -2, 2, 2)[f]
        up = f % 2
        a.b(x + 4, 30, 10, 6, INK)
        for ex, high in ((x + 6, 0), (x + 10, 1)):
            a.b(ex + look, 32 - high, 2, 2 + high, e)
        a.b(x + 3, 3 - up, 13, 11, INK)
        a.b(x + 2, 4 - up, 15, 9, INK)
        a.b(x + 4, 4 - up, 11, 9, "#FFFFFF")
        a.b(x + 3, 5 - up, 13, 7, "#FFFFFF")
        a.b(x + 7, 14 - up, 5, 1, INK)
        a.b(x + 8, 13 - up, 3, 1, "#FFFFFF")
        a.b(x + 8, 15 - up, 3, 1, INK)
        a.b(x + 9, 14 - up, 1, 1, "#FFFFFF")
        for r, row in enumerate(mark):
            for c, v in enumerate(row):
                if v == "#":
                    a.b(x + 7 + c, 5 + r - up, 1, 1, "#FF5A1F")
    big, small = ("#####", "...#.", "..#..", ".#...", "#####"), ("####", "..#.", ".#..", "####")
    for f in range(4):  # He sits down.
        x = (f + 4) * 24
        a.b(x + 4, 33, 10, 6, INK)
        for ex in (x + 5, x + 10):
            a.b(ex, 36, 3, 1, e)
        for k, (zx, zy, z) in enumerate(((10, 21, small), (14, 14, small), (9, 6, big))):
            if f > k:
                on = {
                    (x + zx + c, zy + r)
                    for r, row in enumerate(z)
                    for c, v in enumerate(row)
                    if v == "#"
                }
                for px, py in on:
                    a.b(px - 1, py - 1, 3, 3, INK)
                for px, py in on:
                    a.b(px, py, 1, 1, "#FFFFFF")
    for f in range(8):  # A battery. The next bar blinks.
        x = (f + 8) * 24
        level, on = f // 2, f % 2
        c = ("#FF3B3B", "#FFC21F", "#FFC21F", "#4DF0A0")[level]
        a.b(x + 1, 10, 15, 9, INK)
        a.b(x + 16, 12, 2, 5, INK)
        a.b(x + 2, 11, 13, 7, "#FFFFFF")
        a.b(x + 3, 12, 11, 5, INK)
        for k in range(level + on):
            a.b(x + 3 + k * 3, 12, 2, 5, c)
    return a.im


def wild():
    """The angry robot. The bottom row has the Santa hat."""
    a = Art(28 * 3, 62)
    red, hot = "#FF3B3B", "#FFB3A0"
    for row in range(2):
        for f in range(3):
            x, y = f * 28 + 6, row * 31 + 11 + (f == 1)
            for side in (-1, 1):  # Draw the arms first, so the body covers them.
                p = lambda dx, dy, w, h, c: a.b(
                    x + (16 + dx if side > 0 else -dx - w), y + dy, w, h, c
                )
                if f == 2:
                    p(-1, 6, 4, 3, INK)
                    p(1, 8, 3, 6, INK)
                    p(1, 13, 3, 3, "#FF5A1F")
                elif (f == 0) == (side > 0):
                    p(-1, 5, 4, 3, INK)
                    p(2, -4, 3, 11, INK)
                    p(1, -7, 5, 4, "#FF5A1F")
                else:
                    p(-1, 5, 4, 3, INK)
                    p(2, 1, 3, 6, INK)
                    p(1, -2, 5, 4, "#FF5A1F")
            a.b(x, y, 16, 12, INK)
            a.b(x + 1, y + 1, 14, 10, "#F4F5F7")
            a.b(x + 1, y + 9, 14, 2, "#C3CBD8")
            a.b(x + 2, y + 2, 12, 7, INK)
            a.b(x + 3, y + 2, 2, 1, red)
            a.b(x + 3, y + 3, 4, 1, red)
            a.b(x + 4, y + 4, 3, 1, red)  # Angry eyes.
            a.b(x + 11, y + 2, 2, 1, red)
            a.b(x + 9, y + 3, 4, 1, red)
            a.b(x + 9, y + 4, 3, 1, red)
            a.b(x + 5, y + 4, 1, 1, hot)
            a.b(x + 10, y + 4, 1, 1, hot)
            for k in range(8):
                a.b(x + 4 + k, y + 6 + (k + f) % 2, 1, 1, red)  # Teeth.
            if row:
                for i, (o, w) in enumerate(((4, 8), (4, 8), (5, 7), (6, 6), (8, 4))):
                    a.b(x + (16 - o - w if f == 1 else o), y - 3 - i, w, 1, "#D8323C")
                a.b(x + (3 if f == 1 else 11), y - 7, 2, 2, "#FFFFFF")
                a.b(x + 3, y - 2, 10, 2, "#FFFFFF")
            l, r = ((0, 3), (3, 0), (0, 0))[f]
            g = row * 31 + 28
            t = y + 12
            a.b(x + 3, t, 3, g - l - t, INK)
            a.b(x + 2, g - l, 5, 3, "#FF5A1F")
            a.b(x + 10, t, 3, g - r - t, INK)
            a.b(x + 10, g - r, 5, 3, "#FF5A1F")
    return a.im


SKIES = dict(day=DAY, dusk=DUSK, night=NIGHT)
ART = dict(
    stars1=lambda: stars(0),
    stars2=lambda: stars(1),
    moon=moon,
    snow=snow,
    burst=burst,
    firework=firework,
    santa=santa,
    brick=brick,
    empty=lambda: block("#8D97A6", "#C3CBD8", "#5B6472"),
    lit=lambda: block("#FFC21F", "#FFE58A", "#D98A1C"),
    robot=robot,
    tower=tower,
    hack=hack,
    bits=bits,
    idle=idle,
    wild=wild,
)
ART.update(
    {
        "drifts-day": lambda: drifts("#FFFFFF", "#CFE6F2"),
        "drifts-dusk": lambda: drifts("#FFEBDD", "#F0BFA6"),
        "drifts-night": lambda: drifts("#BCC9EC", "#8C9DCB"),
    }
)
for n, pal in SKIES.items():
    ART.update(
        {
            "sky-" + n: lambda pal=pal: sky(pal),
            "clouds-" + n: lambda pal=pal: clouds(pal),
            "hills-" + n: lambda pal=pal: hills(pal),
        }
    )
# Safari blurs small pictures that repeat, so make them bigger first.
REPEAT = {k for k in ART if k[:4] in ("sky-", "clou", "hill", "star", "drif")} | {
    "snow",
    "brick",
    "empty",
    "lit",
}
if __name__ == "__main__":
    for n, f in ART.items():
        im = f().quantize(64, method=Image.Quantize.FASTOCTREE, dither=0)
        if n in REPEAT:
            im = im.resize((im.width * 6, im.height * 6), Image.NEAREST)
        im.save(os.path.join(sys.argv[1], n + ".png"), optimize=True)
