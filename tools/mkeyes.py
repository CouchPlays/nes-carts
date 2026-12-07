#!/usr/bin/env python3
# Generates the graphics for 100 Eyes (src/eyes/chr.s and src/eyes/gfx.s).
# Run from the directory that holds src/ and tools/: python3 tools/mkeyes.py
#
# The look is adapted from "100 Eyes" by computermouth, a raylib game jam entry
# (github.com/computermouth/tj256-100-eyes, res/*.png): a purple field full of eyes, four
# huge veined eyeballs at the edges of the screen, a small teal-headed hero
# with a brown scarf in the middle, white crescent slashes. Everything here is
# redrawn procedurally for the NES (no pixels are copied from the PNGs).
#
# Pattern table 0 = the play screen's background, pattern table 1 = sprites
# and the background of the title, the boss (the 100th eye) and the VICTORY /
# DEFEAT panel (those screens switch PPUCTRL's BG table). The title and the
# boss share one big "god" eye, after the original's god.png.
#
# Palettes (BG): 0 field + text, 1 eye, 2 eye hidden, 3 eye red (attack/death).
# In eye tiles the field's light purple is colour 3, so a hidden eye (palette
# 2 maps 1 and 2 to the backdrop) leaves the field pattern behind it intact.

import math, random, re, sys

W, H = 256, 240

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
FONT_USED = set(map(ord, " 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ!'-:./?"))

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
        self.tiles = {}       # index -> px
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
        for i in range(256):
            if i not in self.tiles:
                return self.put(i, px)
        sys.exit(f"{self.name}: out of tiles")
    def used(self):
        return len(self.tiles)

def blank():
    return [[0] * 8 for _ in range(8)]

# Characters the play screen prints (HUD, GAME OVER panel): table 0 is tight,
# so it carries only these. Table 1 (title) has the whole set.
PLAY_CHARS = set(map(ord, " 0123456789EYSLIFBTWAVGMOVRDNPC!:-"))

def put_font(t, chars=FONT_USED):
    for c in chars:
        t.put(c, FONT[c])
    t.put(0, blank())   # tile 0 = backdrop (also ' ' is $20)

# ---------------------------------------------------------------- field
# 32x32 repeating patch of small eyes: light purple eyeballs with dark pupils
# on the backdrop. Value 1 = eyeball (maps to colour 1 in palette 0, colour 3
# in eye palettes), 0 = backdrop.
def field_patch():
    g = [[0] * 32 for _ in range(32)]
    eyes = [(8, 9, 6.5, (1, 1)), (24, 6, 4.5, (-1, 1)), (21, 23, 7.5, (0, -1)), (5, 26, 3.5, (1, 0)), (30, 17, 3, (0, 0)), (13, 31, 2.5, (0, 0))]
    for cx, cy, r, (dx, dy) in eyes:
        for y in range(-10, 11):
            for x in range(-10, 11):
                if x * x + y * y <= r * r:
                    gx, gy = (cx + x) % 32, (cy + y) % 32
                    pr = max(1.0, r * 0.38)
                    px, py = x - dx * r * 0.35, y - dy * r * 0.35
                    g[gy][gx] = 0 if px * px + py * py <= pr * pr else 1
    return g

FIELD = field_patch()

def field_px(x, y):
    return FIELD[y % 32][x % 32]

# ---------------------------------------------------------------- big eyes
# Geometry on the 256x240 play screen. Each eye lives in a block-aligned
# rectangle (tiles) and is a half-ellipse against its screen edge, with the
# pupil turned towards the hero in the middle.
EYES = {
    # dir: (tile rect x0,y0,x1,y1 exclusive), ellipse centre/radii, pupil centre, iris radii (rx, ry)
    0: dict(rect=(8, 0, 24, 8), c=(128, -6), r=(62, 64), pupil=(128, 44), iris=(13, 7)),   # up
    1: dict(rect=(24, 8, 32, 22), c=(262, 120), r=(62, 56), pupil=(212, 120), iris=(7, 13)),  # right
    2: dict(rect=(8, 22, 24, 30), c=(128, 246), r=(62, 64), pupil=(128, 196), iris=(13, 7)),  # down
    3: dict(rect=(0, 8, 8, 22), c=(-6, 120), r=(62, 56), pupil=(44, 120), iris=(7, 13)),      # left
}

def make_veins(d, rng):
    """Red veins: random walks from the rim towards the pupil, 1 px, branching."""
    e = EYES[d]
    cx, cy = e["c"]; rx, ry = e["r"]
    px, py = e["pupil"]
    pts = set()
    for k in range(7):
        a = -math.pi / 2 + (k + 0.5) * math.pi / 7 + rng.uniform(-0.12, 0.12)
        # start on the rim, on the inward-facing half
        base = {0: math.pi / 2, 1: math.pi, 2: -math.pi / 2, 3: 0.0}[d]
        ang = base + a
        x, y = cx + rx * 0.97 * math.cos(ang), cy + ry * 0.97 * math.sin(ang)
        tx, ty = px, py
        length = rng.randint(10, 22)
        for s in range(length):
            vx, vy = tx - x, ty - y
            n = math.hypot(vx, vy) or 1
            x += vx / n + rng.uniform(-0.9, 0.9)
            y += vy / n + rng.uniform(-0.9, 0.9)
            pts.add((int(round(x)), int(round(y))))
            if s == length // 2 and rng.random() < 0.6:   # one short branch
                bx, by = x, y
                side = rng.choice((-1, 1))
                for _ in range(rng.randint(3, 6)):
                    bx += -vy / n * side * 0.9 + rng.uniform(-0.5, 0.5)
                    by += vx / n * side * 0.9 + rng.uniform(-0.5, 0.5)
                    pts.add((int(round(bx)), int(round(by))))
    return pts

def eye_px_fn(d):
    """Pixel (x, y) -> eye colour: 0 backdrop/field, 1 red, 2 white, 3 field purple."""
    e = EYES[d]
    cx, cy = e["c"]; rx, ry = e["r"]
    px, py = e["pupil"]; irx, iry = e["iris"]
    veins = make_veins(d, random.Random(100 + d))
    def f(x, y):
        X, Y = x + 0.5, y + 0.5
        inside = ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2 <= 1.0
        if not inside:
            return 3 if field_px(x, y) else 0
        iv = ((X - px) / irx) ** 2 + ((Y - py) / iry) ** 2
        if iv <= 0.30:
            return 0                 # pupil: the dark backdrop
        if iv <= 1.0:
            return 1                 # red iris
        if (x, y) in veins:
            return 1
        return 2
    return f

# ---------------------------------------------------------------- play screen
def build_play(t):
    nt = [[0] * 32 for _ in range(30)]
    pal = [[0] * 16 for _ in range(15)]       # per 16x16 block
    owner = [[None] * 32 for _ in range(30)]
    for d, e in EYES.items():
        x0, y0, x1, y1 = e["rect"]
        for ty in range(y0, y1):
            for tx in range(x0, x1):
                owner[ty][tx] = d
        for by in range(y0 // 2, y1 // 2):
            for bx in range(x0 // 2, x1 // 2):
                pal[by][bx] = 1
    for (row, col) in HEART_CELLS:
        pal[row // 2][col // 2] = 1
    fns = {d: eye_px_fn(d) for d in EYES}
    for ty in range(30):
        for tx in range(32):
            d = owner[ty][tx]
            if d is None:
                fv = 1 if pal[ty // 2][tx // 2] == 0 else 3    # field purple's colour index in this block's palette
                px = [[fv * field_px(tx * 8 + x, ty * 8 + y) for x in range(8)] for y in range(8)]
            else:
                px = [[fns[d](tx * 8 + x, ty * 8 + y) for x in range(8)] for y in range(8)]
            nt[ty][tx] = t.get(px)
    # HUD labels (on plain backdrop tiles) in the four corners
    def text(row, col, s):
        for i, ch in enumerate(s):
            nt[row][col + i] = ord(ch)
    for row, col, s in HUD_TEXT:
        text(row, col, s)
    for row, col, n in HUD_BLANK:
        for i in range(n):
            nt[row][col + i] = 0
    for (row, col) in HEART_CELLS:
        nt[row][col] = HEART_FULL
    return nt, pal

HUD_TEXT = [(2, 1, "EYES"), (2, 26, "LIFE"), (25, 1, "TIME"), (25, 26, "WAVE")]
HUD_BLANK = [(3, 1, 6), (26, 1, 6), (26, 26, 5), (4, 26, 5), (3, 26, 5), (2, 5, 2), (2, 30, 1), (25, 5, 2), (25, 30, 1)]
HEART_CELLS = [(4, 26), (4, 28), (4, 30)]   # one heart per 16x16 block... (8 px heart + gap)

# hearts (eye palette): colour 1 red fill, 2 white glint; empty = white outline
HEART = ["........",
         ".11..11.",
         "1121.111",
         "11211111",
         "11111111",
         ".111111.",
         "..1111..",
         "...11..."]
def heart(full):
    """Full: red with a white glint. Empty: a white outline."""
    g = [[0 if c == "." else int(c) for c in r] for r in HEART]
    if full:
        return g
    on = lambda x, y: 0 <= x < 8 and 0 <= y < 8 and g[y][x] != 0
    return [[2 if on(x, y) and not all(on(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))) else 0
             for x in range(8)] for y in range(8)]

HEART_FULL = 0x01
HEART_EMPTY = 0x02
PIP0 = 0x03      # table 1: $03-$05 = a god-health tile with 0, 1, 2 pips (white on black)
BAR0 = 0x03      # $03-$0B: timer bar tile with 0..8 px filled (colour 3 white, track colour 2 black)

def pip_tile(n):
    px = blank()
    for i in range(2):
        for y in range(2, 6):
            for x in range(1, 3):
                px[y][i * 4 + x] = 3 if i < n else 2
    return px

def bar_tile(n):
    px = blank()
    for y in range(2, 6):
        for x in range(8):
            px[y][x] = 3 if x < n else 2
    return px

# ---------------------------------------------------------------- title screen (pattern table 1)
def logo_tiles(t, text, base_cols):
    """2x logo, face colour 3 (white), shadow colour 2 (black); returns rows of tile indices."""
    Wt = base_cols
    Wp, Hp = Wt * 8, 16
    face = [[False] * Wp for _ in range(Hp)]
    x0 = (Wp - (len(text) * 14 - 2)) // 2
    for i, ch in enumerate(text):
        if ch == " ":
            continue
        f = FONT[ord(ch)]
        for fy in range(7):
            for fx in range(8):
                if f[fy][fx] == 3:
                    for dy in range(2):
                        for dx in range(2):
                            face[fy * 2 + dy + 1][x0 + i * 14 + fx * 2 + dx] = True
    rows = []
    for ty in range(2):
        row = []
        for tx in range(Wt):
            px = blank()
            for y in range(8):
                for x in range(8):
                    X, Y = tx * 8 + x, ty * 8 + y
                    if face[Y][X]:
                        px[y][x] = 3
                    elif Y > 0 and X > 0 and face[Y - 1][X - 1]:
                        px[y][x] = 2
            row.append(t.get(px))
        rows.append(row)
    return rows

GOD_RECT = (8, 2, 16, 8)      # col, row, width, height in tiles (attribute-aligned)

def god_eye(t):
    """The god (the 100th eye), shared by the title and the boss screen: a big
    white eyeball with thick red veins and a red iris looking down at the hero.
    Colours as in the play eyes: 0 pupil, 1 red, 2 white, 3 field purple."""
    col0, row0, wt, ht = GOD_RECT
    Wp, Hp = wt * 8, ht * 8
    cx, cy, rx, ry = Wp / 2, Hp / 2, 56, 31
    px0, py0 = cx, cy + 7
    rng = random.Random(26)
    veins = set()
    def stroke(x, y, x1, y1):
        n = int(max(abs(x1 - x), abs(y1 - y))) + 1
        for i in range(n + 1):
            X, Y = x + (x1 - x) * i / n, y + (y1 - y) * i / n
            for dx in (0, 1):
                for dy in (0, 1):
                    veins.add((int(X) + dx, int(Y) + dy))
    for k in range(9):
        ang = k * 2 * math.pi / 9 + rng.uniform(-0.25, 0.25)
        x, y = cx + rx * 0.98 * math.cos(ang), cy + ry * 0.98 * math.sin(ang)
        steps = rng.randint(3, 5)
        for s_ in range(steps):
            # walk towards the iris, bending a little; stop short of it
            vx, vy = px0 - x, py0 - y
            d = math.hypot(vx, vy) or 1
            if d < 20:
                break
            ln = rng.uniform(6, 10)
            a = math.atan2(vy, vx) + rng.uniform(-0.6, 0.6)
            nx, ny = x + ln * math.cos(a), y + ln * math.sin(a)
            stroke(x, y, nx, ny)
            if s_ == 1 and rng.random() < 0.7:      # a side branch
                b = a + rng.choice((-1, 1)) * rng.uniform(0.8, 1.3)
                stroke(nx, ny, nx + 7 * math.cos(b), ny + 7 * math.sin(b))
            x, y = nx, ny
    rows = []
    for ty in range(ht):
        row = []
        for tx in range(wt):
            px = blank()
            for y in range(8):
                for x in range(8):
                    X, Y = tx * 8 + x + 0.5, ty * 8 + y + 0.5
                    gx, gy = (col0 + tx) * 8 + x, (row0 + ty) * 8 + y
                    if ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2 > 1:
                        px[y][x] = 3 if field_px(gx, gy) else 0
                        continue
                    iv = ((X - px0) / 15) ** 2 + ((Y - py0) / 11) ** 2
                    if iv <= 0.36:
                        px[y][x] = 0                       # pupil
                    elif iv <= 1:
                        # iris: red with dark radial streaks
                        a = math.atan2(Y - py0, X - px0)
                        px[y][x] = 0 if iv > 0.55 and int((a + math.pi) * 24 / math.pi) % 4 == 0 else 1
                    elif (tx * 8 + x, ty * 8 + y) in veins:
                        px[y][x] = 1
                    else:
                        px[y][x] = 2
            row.append(t.get(px))
        rows.append(row)
    return rows

def god_pal(pal):
    col0, row0, wt, ht = GOD_RECT
    for by in range(row0 // 2, (row0 + ht) // 2):
        for bx in range(col0 // 2, (col0 + wt) // 2):
            pal[by][bx] = 1

def field_nt(t):
    return [[t.get([[field_px(tx * 8 + x, ty * 8 + y) for x in range(8)] for y in range(8)]) for tx in range(32)] for ty in range(30)]

def put_god(t, nt):
    col0, row0, wt, ht = GOD_RECT
    for ty, row in enumerate(god_eye(t)):
        for tx, idx in enumerate(row):
            nt[row0 + ty][col0 + tx] = idx

def put_text(nt, items, blanks):
    for row, col, n in blanks:
        for i in range(n):
            nt[row][col + i] = 0
    for row, col, s in items:
        for i, ch in enumerate(s):
            nt[row][col + i] = ord(ch)

def centred(row, text):
    return (row, (32 - len(text)) // 2, text)

TITLE_TEXT = [
    (18, 9, "BEST"),
    centred(20, "SLASH EVERY EYE: D-PAD"),
    centred(21, "NEVER SLASH THE EMPTY SIDE"),
    centred(22, "33 WAVES. THEN THE 100TH EYE"),
    centred(23, "THREE HITS AND YOU'RE OUT"),
    (25, 10, "PRESS START"),
    centred(27, "100 EYES BY COMPUTERMOUTH"),
    (28, 2, "COUCH PLAYS DEMO CART - MIT"),
]
TITLE_BLANK = [(18, 8, 16), (20, 4, 24), (21, 2, 28), (22, 1, 30), (23, 2, 28), (25, 9, 13), (27, 1, 31), (28, 1, 31)]

def build_title(t):
    nt = field_nt(t)
    pal = [[0] * 16 for _ in range(15)]
    put_god(t, nt)
    god_pal(pal)
    # logo rows 11-12: "100 EYES", centred
    lg = logo_tiles(t, "100 EYES", 14)
    for ty in range(2):
        for i in range(16):
            nt[11 + ty][8 + i] = 0
        for tx, idx in enumerate(lg[ty]):
            nt[11 + ty][9 + tx] = idx
    put_text(nt, TITLE_TEXT, TITLE_BLANK)
    return nt, pal

# Boss screen: the god on top (as on the title), the hero below it, the HUD
# corners as in play, the god's health as 10 pip tiles (2 HP each), and room
# for "ATTACK!!!" (written at run time).
BOSS_TEXT = [(2, 1, "EYES"), (2, 26, "LIFE"), (25, 1, "TIME"), (19, 10, "THE 100TH EYE")]
BOSS_BLANK = [(2, 1, 7), (3, 1, 7), (25, 1, 6), (26, 1, 6), (2, 25, 7), (3, 25, 7), (4, 25, 7), (19, 9, 15), (20, 10, 12), (23, 10, 12)]
PIP_ROW, PIP_COL = 20, 11

def build_boss(t):
    nt = field_nt(t)
    pal = [[0] * 16 for _ in range(15)]
    put_god(t, nt)
    god_pal(pal)
    put_text(nt, BOSS_TEXT, BOSS_BLANK)
    for i in range(10):
        nt[PIP_ROW][PIP_COL + i] = PIP0 + 2
    for (row, col) in HEART_CELLS:
        nt[row][col] = HEART_FULL
        pal[row // 2][col // 2] = 1
    return nt, pal

# VICTORY / DEFEAT: a dark panel over the field; the text is written at run
# time. Attribute rows colour the text (palette 3 of the panel palettes is
# the colour for each line): rows 8-9 title, 12-13, 14-15, 16-17 the lines.
PANEL = (4, 6, 24, 18)        # col, row, w, h (attribute-aligned)
PANEL_PALS = {4: 1, 6: 2, 7: 3, 8: 1}   # attribute block row -> palette

def build_panel(t):
    nt = field_nt(t)
    pal = [[0] * 16 for _ in range(15)]
    c0, r0, w, h = PANEL
    for ty in range(r0, r0 + h):
        for tx in range(c0, c0 + w):
            nt[ty][tx] = 0
    for by, p in PANEL_PALS.items():
        for bx in range(c0 // 2, (c0 + w) // 2):
            pal[by][bx] = p
    return nt, pal

# ---------------------------------------------------------------- sprites (pattern table 1)
# Hero: from the original's 16x16 frames (6x12 figure), doubled to 12x24 in a
# 16x24 box (2x3 sprites). a teal head, b black eye, c brown scarf/arm,
# d grey body, e white chest. Head row uses sprite palette 0 (teal, black,
# white), the body rows palette 1 (brown, grey, white).
HERO = {
    "dn": ["..a..a..",
           "..aaaa..",
           "..baba..",
           "..aaaa..",
           "..cccc..",
           ".cccccc.",
           "..deed..",
           "..deed..",
           "..dded..",
           "..dddd..",
           "..dddd..",
           "..d..d.."],
    "up": ["..a..a..",
           "..aaaa..",
           "..aaaa..",
           "..aaaa..",
           "..cccc..",
           ".cccccc.",
           "..cddc..",
           "..cddc..",
           "..cddc..",
           "..ddcd..",
           "..dddd..",
           "..d..d.."],
    "rt": ["..a..a..",
           "..aaaa..",
           "..aaba..",
           "..aaaa..",
           "..cccc..",
           ".cccccc.",
           ".cdded..",
           ".cdded..",
           "c.dddd..",
           "..dddd..",
           "..dddd..",
           "..d..d.."],
}
HEAD_COL = {"a": 1, "b": 2, "e": 3, ".": 0}
BODY_COL = {"c": 1, "d": 2, "e": 3, ".": 0, "a": 0, "b": 0}

def hero_tiles(t, base):
    """6 tiles per facing at base, base+6, base+12: dn, up, rt. Order: row-major 2x3."""
    order = []
    for fi, name in enumerate(("dn", "up", "rt")):
        src = HERO[name]
        big = [[src[y // 2][x // 2] for x in range(16)] for y in range(24)]
        for ty in range(3):
            for tx in range(2):
                cmap = HEAD_COL if ty == 0 else BODY_COL
                px = [[cmap.get(big[ty * 8 + y][tx * 8 + x], 0) for x in range(8)] for y in range(8)]
                t.put(base + fi * 6 + ty * 2 + tx, px)

def crescent(w, h, horizontal):
    """White crescent (colour 1, grey edge 2) opening towards the hero.
    horizontal: 32x16 arc for an up-slash (bulging up)."""
    g = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            if horizontal:
                X, Y = x + 0.5 - w / 2, y + 0.5
                o = (X / (w / 2)) ** 2 + ((Y - h) / h) ** 2 <= 1.0
                i = (X / (w / 2 - 3)) ** 2 + ((Y - h - 3) / (h - 2)) ** 2 <= 1.0
            else:
                X, Y = x + 0.5, y + 0.5 - h / 2
                o = ((X) / w) ** 2 + (Y / (h / 2)) ** 2 <= 1.0
                i = ((X + 3) / (w - 2)) ** 2 + (Y / (h / 2 - 3)) ** 2 <= 1.0
            if o and not i:
                g[y][x] = 1
    # grey rim on the outer edge pixels
    out = [r[:] for r in g]
    for y in range(h):
        for x in range(w):
            if g[y][x] == 1:
                nb = [(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))]
                if any(not (0 <= a < w and 0 <= b < h) or g[b][a] == 0 for a, b in nb):
                    out[y][x] = 2
    return out

def put_grid(t, base, g, wt, ht):
    for ty in range(ht):
        for tx in range(wt):
            t.put(base + ty * wt + tx, [r[tx * 8:tx * 8 + 8] for r in g[ty * 8:ty * 8 + 8]])

CLAW = ["......1.......1.",
        ".....11......11.",
        "....11......11..",
        "...112.....112..",
        "..112.....112...",
        "..12.....112....",
        ".112....112.....",
        ".12....112......",
        "112...112.......",
        "12...112........",
        "1...112.........",
        "...112..........",
        "..112...........",
        ".112............",
        ".12.............",
        ".1.............."]

SPR_BASE = 0xC0           # sprite tiles live at $C0-$FF of table 1
SPR_HERO = SPR_BASE       # 18 tiles
SPR_SLASH_H = SPR_BASE + 0x14   # 4x2
SPR_SLASH_V = SPR_BASE + 0x1C   # 2x4
SPR_CLAW = SPR_BASE + 0x24      # 2x2

def main():
    t0 = Table("bg0")
    put_font(t0, PLAY_CHARS)
    t0.put(HEART_FULL, heart(True))
    t0.put(HEART_EMPTY, heart(False))
    for n in range(9):
        t0.put(BAR0 + n, bar_tile(n))
    play_nt, play_pal = build_play(t0)

    t1 = Table("bg1/spr")
    put_font(t1)
    t1.put(HEART_FULL, heart(True))      # same indices as table 0: the HUD code is shared
    t1.put(HEART_EMPTY, heart(False))
    for n in range(3):
        t1.put(PIP0 + n, pip_tile(n))
    hero_tiles(t1, SPR_HERO)
    put_grid(t1, SPR_SLASH_H, crescent(32, 16, True), 4, 2)
    put_grid(t1, SPR_SLASH_V, crescent(16, 32, False), 2, 4)
    put_grid(t1, SPR_CLAW, [[int(c) if c != "." else 0 for c in r] for r in CLAW], 2, 2)
    title_nt, title_pal = build_title(t1)
    boss_nt, boss_pal = build_boss(t1)
    panel_nt, panel_pal = build_panel(t1)

    with open("src/eyes/chr.s", "w") as f:
        f.write("; GENERATED by tools/mkeyes.py - do not edit by hand.\n")
        f.write("; 100 Eyes CHR-ROM: table 0 = play background, table 1 = sprites + title background.\n")
        f.write("; Art adapted from 100 Eyes by computermouth (see README.md). MIT licence, computermouth.\n")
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

    with open("src/eyes/gfx.s", "w") as f:
        f.write("; GENERATED by tools/mkeyes.py - do not edit by hand.\n")
        f.write('.segment "RODATA"\n')
        for name, nt, pal in (("play", play_nt, play_pal), ("title", title_nt, title_pal), ("boss", boss_nt, boss_pal), ("panel", panel_nt, panel_pal)):
            f.write(f"{name}_nt:\n")
            for row in nt:
                f.write("    .byte " + ",".join("$%02X" % b for b in row) + "\n")
            f.write(f"{name}_attr:\n")
            a = attr_bytes(pal)
            for i in range(0, 64, 8):
                f.write("    .byte " + ",".join("$%02X" % b for b in a[i:i + 8]) + "\n")
        # per eye: the attribute bytes it touches, with the mask of its 2-bit fields
        f.write("; eye_attr_<d>: count, then (index, mask) pairs\n")
        for d, e in EYES.items():
            x0, y0, x1, y1 = e["rect"]
            masks = {}
            for by in range(y0 // 2, y1 // 2):
                for bx in range(x0 // 2, x1 // 2):
                    i = (by // 2) * 8 + bx // 2
                    masks[i] = masks.get(i, 0) | (3 << (((by & 1) * 2 + (bx & 1)) * 2))
            f.write(f"eye_attr_{d}:\n    .byte {len(masks)}\n")
            for i in sorted(masks):
                f.write(f"    .byte ${i:02X}, ${masks[i]:02X}\n")
        f.write("eye_attr_lo: .byte " + ", ".join(f"<eye_attr_{d}" for d in range(4)) + "\n")
        f.write("eye_attr_hi: .byte " + ", ".join(f">eye_attr_{d}" for d in range(4)) + "\n")
        f.write(f"HEART_FULL = ${HEART_FULL:02X}\nHEART_EMPTY = ${HEART_EMPTY:02X}\nBAR0 = ${BAR0:02X}\nPIP0 = ${PIP0:02X}\n")
        f.write(f"SPR_HERO = ${SPR_HERO:02X}\nSPR_SLASH_H = ${SPR_SLASH_H:02X}\nSPR_SLASH_V = ${SPR_SLASH_V:02X}\nSPR_CLAW = ${SPR_CLAW:02X}\n")
    print(f"table 0: {t0.used()} tiles, table 1: {t1.used()} tiles", file=sys.stderr)

main()
