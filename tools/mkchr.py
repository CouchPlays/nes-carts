#!/usr/bin/env python3
# Generates src/common/chr.s: the shared 8KB CHR-ROM (font + block tiles)
# for the Couch Plays demo carts. Original artwork, MIT licence, computermouth.
# Run from the directory that holds src/ and tools/: python3 tools/mkchr.py > src/common/chr.s
# Tile index == ASCII code for $20-$5F so ca65 strings map straight to tiles.

FONT5x7 = {
 '0': "01110 10001 10011 10101 11001 10001 01110",
 '1': "00100 01100 00100 00100 00100 00100 01110",
 '2': "01110 10001 00001 00010 00100 01000 11111",
 '3': "11111 00010 00100 00010 00001 10001 01110",
 '4': "00010 00110 01010 10010 11111 00010 00010",
 '5': "11111 10000 11110 00001 00001 10001 01110",
 '6': "00110 01000 10000 11110 10001 10001 01110",
 '7': "11111 00001 00010 00100 01000 01000 01000",
 '8': "01110 10001 10001 01110 10001 10001 01110",
 '9': "01110 10001 10001 01111 00001 00010 01100",
 'A': "01110 10001 10001 11111 10001 10001 10001",
 'B': "11110 10001 10001 11110 10001 10001 11110",
 'C': "01110 10001 10000 10000 10000 10001 01110",
 'D': "11100 10010 10001 10001 10001 10010 11100",
 'E': "11111 10000 10000 11110 10000 10000 11111",
 'F': "11111 10000 10000 11110 10000 10000 10000",
 'G': "01110 10001 10000 10111 10001 10001 01111",
 'H': "10001 10001 10001 11111 10001 10001 10001",
 'I': "01110 00100 00100 00100 00100 00100 01110",
 'J': "00111 00010 00010 00010 00010 10010 01100",
 'K': "10001 10010 10100 11000 10100 10010 10001",
 'L': "10000 10000 10000 10000 10000 10000 11111",
 'M': "10001 11011 10101 10101 10001 10001 10001",
 'N': "10001 10001 11001 10101 10011 10001 10001",
 'O': "01110 10001 10001 10001 10001 10001 01110",
 'P': "11110 10001 10001 11110 10000 10000 10000",
 'Q': "01110 10001 10001 10001 10101 10010 01101",
 'R': "11110 10001 10001 11110 10100 10010 10001",
 'S': "01111 10000 10000 01110 00001 00001 11110",
 'T': "11111 00100 00100 00100 00100 00100 00100",
 'U': "10001 10001 10001 10001 10001 10001 01110",
 'V': "10001 10001 10001 10001 10001 01010 00100",
 'W': "10001 10001 10001 10101 10101 10101 01010",
 'X': "10001 10001 01010 00100 01010 10001 10001",
 'Y': "10001 10001 10001 01010 00100 00100 00100",
 'Z': "11111 00001 00010 00100 01000 10000 11111",
 '-': "00000 00000 00000 11111 00000 00000 00000",
 ':': "00000 01100 01100 00000 01100 01100 00000",
 '!': "00100 00100 00100 00100 00100 00000 00100",
 '.': "00000 00000 00000 00000 00000 01100 01100",
 '/': "00001 00010 00010 00100 01000 01000 10000",
 '?': "01110 10001 00001 00010 00100 00000 00100",
 "'": "00100 00100 01000 00000 00000 00000 00000",
 '=': "00000 00000 11111 00000 11111 00000 00000",
}

# Block tiles: 8 rows of 8 chars, '.'=0 '1' '2' '3' = palette colour index.
# Everything is solid or 2px-wide shapes: thin/dithered detail turns into
# colour noise under an NTSC filter, so there are no checkers or 1px lines.
def solid(c):
    return [c * 8] * 8

XMASK = ["11....11", ".11..11.", "..1111..", "...11...",
         "...11...", "..1111..", ".11..11.", "11....11"]

def crash(c):
    return ["".join("." if m == "1" else c for m in row) for row in XMASK]

def swatch(c):
    return ["." + c * 6 + "."] * 7 + ["........"]

def outline(c, q):
    full, edge = c * 8, None
    if q == "TL": return [full, full] + [c * 2 + "......"] * 6
    if q == "TR": return [full, full] + ["......" + c * 2] * 6
    if q == "BL": return [c * 2 + "......"] * 6 + [full, full]
    if q == "BR": return ["......" + c * 2] * 6 + [full, full]

def border(t=None, b=None, l=None, r=None, corner=None):
    g = [["2"] * 8 for _ in range(8)]
    def paint(rows, cols, c):
        for y in rows:
            for x in cols:
                g[y][x] = c
    # light (inner) edges first, dark (outer) edges on top
    for edge, c in sorted([("t", t), ("b", b), ("l", l), ("r", r)], key=lambda e: e[1] == "1"):
        if c is None: continue
        if edge == "t": paint(range(0, 2), range(8), c)
        if edge == "b": paint(range(6, 8), range(8), c)
        if edge == "l": paint(range(8), range(0, 2), c)
        if edge == "r": paint(range(8), range(6, 8), c)
    if corner:
        q, c = corner
        ys = range(0, 2) if q[0] == "t" else range(6, 8)
        xs = range(0, 2) if q[1] == "l" else range(6, 8)
        paint(ys, xs, c)
    return ["".join(row) for row in g]

BLOCKS = {
 0x01: solid("1"), 0x02: solid("2"), 0x03: solid("3"),      # trails
 0x04: crash("1"), 0x05: crash("2"), 0x06: crash("3"),      # crashed rider
 0x07: [".333333.", "33333333", "33111133", "33111133",
        "33111133", "33111133", "33333333", ".333333."],   # rider head (sprite)
 0x08: ["..1111..", ".111111.", "11111111", "11111111",
        "11111111", "11111111", ".111111.", "..1111.."],   # ball (sprite)
 0x09: ["......33"] * 5 + ["........"] * 3,               # net, left of centre
 0x0A: ["33......"] * 5 + ["........"] * 3,               # net, right of centre
 0x0B: [".111111."] * 8,                                   # paddle (sprite)
 0x10: swatch("1"), 0x11: swatch("2"), 0x12: swatch("3"),   # HUD swatches
 # bevelled border: base colour 2, outer edge 1 (dark), inner edge 3 (light)
 0x80: border(t="1", l="1"), 0x81: border(t="1"), 0x82: border(t="1", r="1"),
 0x83: border(l="1"),        0x84: border(r="1"),
 0x85: border(b="1", l="1"), 0x86: border(b="1"), 0x87: border(b="1", r="1"),
 0x88: border(b="3"), 0x89: border(t="3"), 0x8A: border(r="3"), 0x8B: border(l="3"),
 0x8C: border(corner=("br", "3")), 0x8D: border(corner=("bl", "3")),
 0x8E: border(corner=("tr", "3")), 0x8F: border(corner=("tl", "3")),
}
for i, c in enumerate("123"):              # join-slot outlines, $60-$6B
    for j, q in enumerate(["TL", "TR", "BL", "BR"]):
        BLOCKS[0x60 + i * 4 + j] = outline(c, q)

def font_tile(rows):
    out = []
    for r in rows.split():
        v = int(r, 2) << 3          # 5 wide at x=0..4 within 8
        v |= v >> 1                 # embolden to 6 wide
        out.append("".join("3" if v & (0x80 >> i) else "." for i in range(8)))
    out.append("........")
    return out

tiles = {}
for ch, rows in FONT5x7.items():
    tiles[ord(ch)] = font_tile(rows)
tiles.update(BLOCKS)

# Big 2x logos with a drop shadow: face colour 3, shadow colour 2.
# LIGHTCYCLES -> tiles $A0-$B3 (top row) and $B4-$C7 (bottom row), 20 wide.
# COUCH PONG  -> tiles $C8-$D9 (top row) and $DA-$EB (bottom row), 18 wide.
def logo(text, width_tiles, base):
    W, H = width_tiles * 8, 16
    px = [[0] * W for _ in range(H)]
    face = [[False] * W for _ in range(H)]
    x0 = (W - (len(text) * 14 - 2)) // 2
    for i, ch in enumerate(text):
        if ch == " ":
            continue
        rows = font_tile(FONT5x7[ch])
        for fy in range(7):
            for fx in range(8):
                if rows[fy][fx] == "3":
                    for dy in range(2):
                        for dx in range(2):
                            face[fy * 2 + dy][x0 + i * 14 + fx * 2 + dx] = True
    for y in range(H):
        for x in range(W):
            if face[y][x]:
                px[y][x] = 3
            elif y > 0 and x > 0 and face[y - 1][x - 1]:
                px[y][x] = 2
    for ty in range(2):
        for tx in range(width_tiles):
            tiles[base + ty * width_tiles + tx] = [
                "".join(".123"[px[ty * 8 + r][tx * 8 + c]] for c in range(8)) for r in range(8)]

logo("LIGHTCYCLES", 20, 0xA0)
logo("COUCH PONG", 18, 0xC8)

# Light Cycles only (python3 tools/mkchr.py lightcycles > src/lightcycles/lc_chr.s):
# directional rider heads and countdown "ghost" chevrons, one per p_dir
# (0 up, 1 right, 2 down, 3 left). Couch Pong keeps the shared chr.s.
def rot_cw(rows):
    return ["".join(rows[7 - x][y] for x in range(8)) for y in range(8)]

def rotations(up):
    out, t = [], up
    for _ in range(4):
        out.append(t)
        t = rot_cw(t)
    return out

HEAD_UP = ["...33...",
           "..3333..",
           ".333333.",
           "33311333",
           "33111133",
           "33111133",
           "33111133",
           ".333333."]
GHOST_UP = ["........",
            "...11...",
            "..1111..",
            ".11..11.",
            "11....11",
            "........",
            "........",
            "........"]
import sys
if len(sys.argv) > 1 and sys.argv[1] == "lightcycles":
    for i, t in enumerate(rotations(HEAD_UP)):
        tiles[0x13 + i] = t                    # heads $13-$16
    for i, t in enumerate(rotations(GHOST_UP)):
        tiles[0x17 + i] = t                    # ghost chevrons $17-$1A

def encode(rows):
    p0, p1 = [], []
    for r in rows:
        a = b = 0
        for i, c in enumerate(r):
            n = 0 if c == '.' else int(c)
            if n & 1: a |= 0x80 >> i
            if n & 2: b |= 0x80 >> i
        p0.append(a); p1.append(b)
    return p0 + p1

print("; GENERATED by tools/mkchr.py - do not edit by hand.")
print("; Couch Plays demo cart CHR-ROM (8KB). MIT licence, computermouth." + (" Light Cycles variant." if len(sys.argv) > 1 else ""))
print('.segment "CHARS"')
for t in range(512):
    data = encode(tiles[t]) if t in tiles else [0] * 16
    print(".byte " + ",".join("$%02X" % b for b in data) + ("  ; $%02X" % t if t in tiles else ""))
