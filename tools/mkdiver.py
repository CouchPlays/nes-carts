#!/usr/bin/env python3
# Generates the graphics for Couch Diver (src/diver/chr.s and src/diver/gfx.s).
# Run from the directory that holds src/ and tools/: python3 tools/mkdiver.py
#
# Original artwork, MIT licence, computermouth. Everything is drawn here
# from the pixel grids below; the font comes from src/common/chr.s (ours).
#
# Pattern table 0 = background (font at its ASCII codes, 16x16 metatiles, the
# 2x logo, HUD icons), pattern table 1 = sprites (the diver).
#
# BG palettes: 0 couch fabric (dark red, red, white), 1 gold things (brown,
# gold, white), 2 grey things (dark grey, grey, white), 3 the mug (blue).
# Colour 3 is white in every palette, so text reads in any cell. The
# backdrop (colour 0, black) is the dug-out gap between the cushions.
# Thin or dithered detail turns into colour noise under an NTSC filter, so
# shapes use strokes 2 px wide.

import sys

# ---------------------------------------------------------------- font
def load_font():
    """Tiles $20-$5F of the shared CHR (src/common/chr.s): ASCII font, colour 3."""
    rows = [l for l in open("src/common/chr.s") if l.startswith(".byte")]
    font = {}
    for t in range(0x20, 0x60):
        b = [int(x[1:], 16) for x in rows[t].split()[1].split(",")[:16]]
        font[t] = [[((b[y] >> (7 - x)) & 1) | (((b[y + 8] >> (7 - x)) & 1) << 1) for x in range(8)] for y in range(8)]
    return font

FONT = load_font()
FONT_USED = set(map(ord, " 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ!'-:./?="))

def tile_key(px):
    return tuple(tuple(r) for r in px)

def encode(px):
    p0, p1 = [], []
    for r in px:
        a = b = 0
        for i, c in enumerate(r):
            if c & 1: a |= 0x80 >> i
            if c & 2: b |= 0x80 >> i
        p0.append(a); p1.append(b)
    return p0 + p1

class Table:
    """One 256-tile pattern table with fixed and allocated slots."""
    def __init__(self, name):
        self.name = name
        self.tiles = {}
        self.by_key = {}
    def put(self, idx, px):
        assert idx not in self.tiles, (self.name, hex(idx))
        self.tiles[idx] = px
        self.by_key.setdefault(tile_key(px), idx)
        return idx
    def get(self, px):
        k = tile_key(px)
        if k in self.by_key:
            return self.by_key[k]
        for i in list(range(0x60, 0x100)) + list(range(1, 0x20)):
            if i not in self.tiles:
                return self.put(i, px)
        sys.exit(f"{self.name}: out of tiles")
    def used(self):
        return len(self.tiles)

def blank():
    return [[0] * 8 for _ in range(8)]

def grid(rows):
    """List of strings ('.' = 0, '1'-'3') -> list of int rows."""
    return [[0 if c == "." else int(c) for c in r] for r in rows]

def split16(g, t):
    """A 16x16 grid -> 4 tile indices (TL, TR, BL, BR)."""
    out = []
    for ty in range(2):
        for tx in range(2):
            out.append(t.get([row[tx * 8:tx * 8 + 8] for row in g[ty * 8:ty * 8 + 8]]))
    return out

# ---------------------------------------------------------------- metatiles
def canvas(c=0):
    return [[c] * 16 for _ in range(16)]

def disc(g, cx, cy, r, c, only=None):
    for y in range(16):
        for x in range(16):
            if (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2 <= r * r:
                if only is None or g[y][x] in only:
                    g[y][x] = c

def rect(g, x0, y0, x1, y1, c):
    for y in range(max(0, y0), min(16, y1)):
        for x in range(max(0, x0), min(16, x1)):
            g[y][x] = c

def fabric():
    """Couch fabric: dark red with a 2 px red weave on the diagonal."""
    g = canvas(1)
    for y in range(16):
        for x in range(16):
            if (x + y) % 8 in (0, 1):
                g[y][x] = 2
    return g

def tufted():
    """Fabric with a tufting button in the middle and four seams."""
    g = canvas(1)
    for y in range(16):
        for x in range(16):
            if abs(x - 7.5) + abs(y - 7.5) in (7.0, 8.0):
                g[y][x] = 2
    disc(g, 8, 8, 3.2, 2)
    rect(g, 6, 6, 8, 8, 3)
    return g

def surface():
    """Top of the seat cushion: a light piping band, then fabric."""
    g = fabric()
    rect(g, 0, 0, 16, 2, 3)
    rect(g, 0, 2, 16, 5, 2)
    return g

def arm(left):
    """The couch's arm (the side walls): rolled, shaded in vertical bands."""
    g = canvas(1)
    bands = [1, 1, 2, 2, 2, 2, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1]
    for y in range(16):
        for x in range(16):
            g[y][x] = bands[x if left else 15 - x]
        if y % 8 in (3, 4):  # stitching every 8 px
            for x in range(16):
                if g[y][x] == 2:
                    g[y][x] = 1
    return g

def spring(bent):
    """A couch spring: grey coil between two dark bars, on the black gap."""
    g = canvas(0)
    rect(g, 1, 0, 15, 2, 1)
    rect(g, 1, 14, 15, 16, 1)
    if bent:
        # squashed coil: three flat loops, leaning
        for i, y in enumerate((4, 7, 10)):
            rect(g, 2 + i, y, 14 - (2 - i), y + 2, 2)
            rect(g, 3 + i, y, 5 + i, y + 2, 3)
    else:
        # zigzag coil, 2 px strokes
        pts = [(2, 2), (13, 5), (2, 8), (13, 11), (2, 14)]
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            n = 24
            for s in range(n + 1):
                x = round(x0 + (x1 - x0) * s / n)
                y = round(y0 + (y1 - y0) * s / n)
                rect(g, x - 1, y - 1, x + 1, y + 1, 2)
        for (x, y) in pts[1:-1]:
            rect(g, x - 1, y - 1, x + 1, y + 1, 3)
    return g

def coin():
    g = canvas(0)
    disc(g, 8, 8, 6.6, 1)
    disc(g, 8, 8, 5.2, 2)
    rect(g, 7, 5, 9, 11, 1)          # the mark on the face
    rect(g, 4, 5, 6, 7, 3)           # shine
    return g

def popcorn():
    g = canvas(0)
    for cx, cy, r in ((5, 6, 3.6), (11, 6, 3.4), (8, 11, 3.8), (4, 12, 2.6), (12, 12, 2.6)):
        disc(g, cx, cy, r, 3)
    for cx, cy in ((5, 7), (11, 5), (8, 12)):
        disc(g, cx, cy, 1.4, 2)        # the golden hulls
    for cx, cy, r in ((5, 6, 3.6), (11, 6, 3.4), (8, 11, 3.8)):
        pass
    return g

def remote():
    g = canvas(0)
    rect(g, 4, 1, 12, 15, 1)         # body
    rect(g, 5, 0, 11, 1, 1)
    rect(g, 5, 15, 11, 16, 1)
    rect(g, 6, 2, 10, 4, 3)          # the power button
    for y in (6, 9, 12):              # button rows
        rect(g, 5, y, 7, y + 2, 2)
        rect(g, 9, y, 11, y + 2, 2)
    return g

def keys():
    g = canvas(0)
    disc(g, 5, 5, 4.4, 2)            # the ring
    disc(g, 5, 5, 2.4, 0)
    # two keys hanging off the ring
    rect(g, 7, 7, 9, 15, 2)
    rect(g, 9, 11, 11, 13, 2)
    rect(g, 9, 13, 12, 15, 2)
    rect(g, 10, 5, 15, 7, 1)
    rect(g, 13, 7, 15, 9, 1)
    rect(g, 12, 3, 14, 5, 1)
    rect(g, 3, 2, 5, 3, 3)           # shine
    return g

def phone():
    g = canvas(0)
    rect(g, 3, 0, 13, 16, 2)         # case
    rect(g, 5, 2, 11, 12, 1)         # screen
    rect(g, 6, 3, 8, 5, 3)           # glint
    rect(g, 7, 13, 9, 15, 3)         # home button
    return g

def mug():
    g = canvas(0)
    rect(g, 2, 3, 11, 15, 2)         # cup
    rect(g, 2, 3, 11, 5, 1)          # rim
    rect(g, 11, 6, 14, 8, 2)         # handle
    rect(g, 13, 8, 15, 11, 2)
    rect(g, 11, 11, 14, 13, 2)
    rect(g, 4, 7, 6, 13, 3)          # shine
    rect(g, 4, 0, 6, 2, 1)           # a wisp of (cold) steam
    rect(g, 7, 1, 9, 3, 1)
    return g

def bunny():
    """A dust bunny: grey fluff with ears, white eyes looking at you."""
    g = canvas(0)
    disc(g, 8, 10, 6.2, 1)
    disc(g, 8, 10, 4.8, 2)
    rect(g, 3, 2, 5, 6, 2)           # ears
    rect(g, 11, 2, 13, 6, 2)
    for x, y in ((2, 8), (14, 9), (3, 14), (13, 14), (8, 3)):
        rect(g, x - 1, y - 1, x + 1, y + 1, 1)   # stray fluff
    rect(g, 4, 8, 7, 11, 3)          # eyes
    rect(g, 9, 8, 12, 11, 3)
    rect(g, 5, 9, 7, 11, 0)          # pupils
    rect(g, 10, 9, 12, 11, 0)
    return g

# cell type -> (grid, palette); order = the cart's cell type numbers
METATILES = [
    ("EMPTY", canvas(0), 0),
    ("STUFF", fabric(), 0),
    ("TUFT", tufted(), 0),
    ("SPRING", spring(False), 2),
    ("BENT", spring(True), 2),
    ("COIN", coin(), 1),
    ("POPCORN", popcorn(), 1),
    ("REMOTE", remote(), 2),
    ("KEYS", keys(), 1),
    ("PHONE", phone(), 2),
    ("MUG", mug(), 3),
    ("BUNNY", bunny(), 2),
    ("ARM_L", arm(True), 0),
    ("ARM_R", arm(False), 0),
    ("SURFACE", surface(), 0),
]

# HUD icons (8x8): coin, popcorn, remote, in their palettes
ICONS = {
    "ICON_COIN": (["..1111..", ".122221.", "12322121", "12222121", "12222121", "12222121", ".122221.", "..1111.."], 1),
    "ICON_POP": (["..33.33.", ".333333.", "33233333", "3333333.", ".3332333", "33333333", ".333333.", "..3..3.."], 1),
    "ICON_REMOTE": (["..1111..", "..1331..", "..1111..", "..2112..", "..1111..", "..2112..", "..1111..", "..2112.."], 2),
}

# ---------------------------------------------------------------- sprites (table 1)
# The diver, 16x16: 1 suit (green), 2 helmet and flippers (yellow), 3 visor (cyan).
DIVER = {
    "stand": [
        "................",
        ".....222222.....",
        "....22222222....",
        "...2223333222...",
        "...2233333322...",
        "...2233333322...",
        "...2223333222...",
        "....22222222....",
        ".....222222.....",
        "....11111111....",
        "...1111111111...",
        "..111.1111.111..",
        "..11..1111..11..",
        ".....111111.....",
        ".....11..11.....",
        "...2222..2222...",
    ],
    "dig": [
        "..11........11..",
        "..11.222222.11..",
        "..1122222222.1..",
        "...2223333222...",
        "...2233333322...",
        "...2233333322...",
        "...2223333222...",
        "....22222222....",
        ".....222222.....",
        "....11111111....",
        "....11111111....",
        ".....111111.....",
        ".....111111.....",
        ".....111111.....",
        ".....11..11.....",
        "...2222..2222...",
    ],
    "flat": [
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "..3.3......3.3..",
        "...3...33...3...",
        "..3.3.2222.3.3..",
        "...222333322....",
        ".1111122221111..",
        "2221111111111222",
    ],
}

SPR_STAND, SPR_DIG, SPR_FLAT = 0x00, 0x04, 0x08

# ---------------------------------------------------------------- title
def logo_tiles(t, text, wt):
    """2x logo: face colour 3 (white) with a colour 2 drop shadow; rows of tile indices."""
    Wp, Hp = wt * 8, 16
    face = [[False] * Wp for _ in range(Hp)]
    x0 = (Wp - (len(text) * 12 - 2)) // 2
    for i, ch in enumerate(text):
        if ch == " ":
            continue
        f = FONT[ord(ch)]
        for fy in range(7):
            for fx in range(6):
                if f[fy][fx] == 3:
                    for dy in range(2):
                        for dx in range(2):
                            face[fy * 2 + dy][x0 + i * 12 + fx * 2 + dx] = True
    rows = []
    for ty in range(2):
        row = []
        for tx in range(wt):
            px = blank()
            for y in range(8):
                for x in range(8):
                    X, Y = tx * 8 + x, ty * 8 + y
                    if face[Y][X]:
                        px[y][x] = 3
                    elif Y > 0 and X > 1 and (face[Y - 1][X - 1] or face[Y - 1][X - 2]):
                        px[y][x] = 2
            row.append(t.get(px))
        rows.append(row)
    return rows

TITLE_TEXT = [
    (21, 2, "D-PAD: ONE PRESS DIGS ONE TILE"),
    (24, 10, "PRESS START"),
    (27, 3, "COUCH PLAYS DEMO CART - MIT"),
]

def build_title(t, mt):
    """Title screen: logo on black, then a slice of couch with a dug tunnel."""
    nt = [[0] * 32 for _ in range(30)]
    pal = [[0] * 16 for _ in range(15)]
    for row, name in ((4, "COUCH"), (7, "DIVER")):
        lg = logo_tiles(t, name, 16)
        for ty in range(2):
            for tx in range(16):
                nt[row + ty][8 + tx] = lg[ty][tx]
    # couch slice: metarows 6-9 (tile rows 12-19)
    layout = [
        "LSSSSSSSSSSSSSSR",
        "LTF.FFCFFTFFKFFR",
        "LFF.FFFF.FFFFPFR",
        "LFT..FMFBFFTFFFR",
    ]
    code = {"L": "ARM_L", "R": "ARM_R", "S": "SURFACE", "F": "STUFF", "T": "TUFT", ".": "EMPTY", "C": "COIN",
            "K": "KEYS", "P": "POPCORN", "M": "MUG", "B": "BUNNY"}
    for my, line in enumerate(layout):
        for mx, ch in enumerate(line):
            tiles, p = mt[code[ch]]
            r, c = (6 + my) * 2, mx * 2
            nt[r][c], nt[r][c + 1], nt[r + 1][c], nt[r + 1][c + 1] = tiles
            pal[6 + my][mx] = p
    for row, col, s in TITLE_TEXT:
        for i, ch in enumerate(s):
            nt[row][col + i] = ord(ch)
    return nt, pal

TITLE_DIVER = (3 * 16, 9 * 16)   # the diver sprite in the tunnel on the title (x, y)

def main():
    t0, t1 = Table("bg"), Table("spr")
    for c in FONT_USED:
        t0.put(c, FONT[c])
    t0.put(0, blank())
    mt = {}
    for name, g, p in METATILES:
        mt[name] = (split16(g, t0), p)
    icons = {}
    for name, (rows, p) in ICONS.items():
        icons[name] = t0.get(grid(rows))
    title_nt, title_pal = build_title(t0, mt)
    t1.put(0xFF, blank())
    for base, key in ((SPR_STAND, "stand"), (SPR_DIG, "dig"), (SPR_FLAT, "flat")):
        g = grid(DIVER[key])
        for i, (ty, tx) in enumerate(((0, 0), (0, 1), (1, 0), (1, 1))):
            t1.tiles[base + i] = [row[tx * 8:tx * 8 + 8] for row in g[ty * 8:ty * 8 + 8]]

    with open("src/diver/chr.s", "w") as f:
        f.write("; GENERATED by tools/mkdiver.py - do not edit by hand.\n")
        f.write("; Couch Diver CHR-ROM: table 0 = background, table 1 = sprites.\n")
        f.write("; Original art, MIT licence, computermouth.\n")
        f.write('.segment "CHARS"\n')
        for t in (t0, t1):
            for i in range(256):
                data = encode(t.tiles[i]) if i in t.tiles else [0] * 16
                f.write(".byte " + ",".join("$%02X" % b for b in data) + "\n")

    def attr_bytes(pal):
        out = []
        for ay in range(8):
            for ax in range(8):
                v = 0
                for sy in range(2):
                    for sx in range(2):
                        bx, by = ax * 2 + sx, ay * 2 + sy
                        p = pal[by][bx] if by < 15 else 0
                        v |= p << ((sy * 2 + sx) * 2)
                out.append(v)
        return out

    with open("src/diver/gfx.s", "w") as f:
        f.write("; GENERATED by tools/mkdiver.py - do not edit by hand.\n")
        f.write('.segment "RODATA"\n')
        f.write("title_nt:\n")
        for row in title_nt:
            f.write("    .byte " + ",".join("$%02X" % b for b in row) + "\n")
        f.write("title_attr:\n")
        a = attr_bytes(title_pal)
        for i in range(0, 64, 8):
            f.write("    .byte " + ",".join("$%02X" % b for b in a[i:i + 8]) + "\n")
        f.write("; metatiles by cell type: top-left, top-right, bottom-left, bottom-right tile; palette\n")
        for k, col in enumerate(("mt_tl", "mt_tr", "mt_bl", "mt_br")):
            f.write(f"{col}: .byte " + ", ".join("$%02X" % mt[n][0][k] for n, _, _ in METATILES) + "\n")
        f.write("mt_pal: .byte " + ", ".join(str(p) for _, _, p in METATILES) + "\n")
        for i, (n, _, _) in enumerate(METATILES):
            f.write(f"C_{n} = {i}\n")
        for n, idx in icons.items():
            f.write(f"{n} = ${idx:02X}\n")
        f.write(f"SPR_STAND = ${SPR_STAND:02X}\nSPR_DIG = ${SPR_DIG:02X}\nSPR_FLAT = ${SPR_FLAT:02X}\n")
        f.write(f"TITLE_DIVER_X = {TITLE_DIVER[0]}\nTITLE_DIVER_Y = {TITLE_DIVER[1]}\n")
    print(f"table 0: {t0.used()} tiles, table 1: {t1.used()} tiles", file=sys.stderr)

main()
