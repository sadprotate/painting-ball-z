"""PBZ-124: "PBZ Display", Painting Ball Z's original display typeface (ART_DIRECTION.md §7, §15.5).

An angular, slanted, heavy capital face drawn here from chamfered bars and thick diagonals (no
existing font is copied or traced) and written directly as a TrueType file, so no font tool or
download is needed. Lower-case letters map to the capitals (a display face for titles, buttons
and banners); characters it lacks fall back to Godot's default font through the theme.

Construction: every glyph is a union of convex polygons (overlapping contours of one direction,
filled by the non-zero rule), designed upright on a 700-unit cap height and sheared by SLANT.
The signature corner cut is top-left and bottom-right (the slant's direction); round letters cut
all four corners.

Usage:
  python tools/art/make_font.py <out.ttf> [specimen.rgba]
"""
import struct
import sys

import numpy as np

UPM = 1000
CAP = 700
S = 132            # stroke
C = 96             # chamfer
BAR = (292, 412)   # horizontal middle bar (bottom, top)
SLANT = 0.21       # about 12 degrees
LSB = 36           # side bearing before the upright glyph box
RSB = 64           # side bearing after it (the slant leans into it)
ASCENT = 880
DESCENT = 230
FAMILY = "PBZ Display"
STYLE = "Bold Italic"
VERSION = "Version 1.000"


def R(x0, y0, x1, y1, tl=0, tr=0, br=0, bl=0):
    """Rectangle with chamfered corners: up the left side, along the top, down the right."""
    pts = [(x0 + bl, y0), (x0, y0 + bl)] if bl else [(x0, y0)]
    pts += [(x0, y1 - tl), (x0 + tl, y1)] if tl else [(x0, y1)]
    pts += [(x1 - tr, y1), (x1, y1 - tr)] if tr else [(x1, y1)]
    pts += [(x1, y0 + br), (x1 - br, y0)] if br else [(x1, y0)]
    return _dedupe(pts)


def H(p0, p1, w):
    """A thick diagonal with horizontal cuts: centre points p0, p1, horizontal width w."""
    (x0, y0), (x1, y1) = p0, p1
    return [(x0 - w / 2, y0), (x1 - w / 2, y1), (x1 + w / 2, y1), (x0 + w / 2, y0)]


def P(*pts):
    return list(pts)


def _dedupe(pts):
    out = []
    for p in pts:
        if not out or out[-1] != p:
            out.append(p)
    if len(out) > 1 and out[0] == out[-1]:
        out.pop()
    return out


def ring(b, c=C, s=S):
    return [R(0, 0, s, CAP, tl=c, bl=c), R(b - s, 0, b, CAP, tr=c, br=c), R(0, CAP - s, b, CAP, tl=c, tr=c), R(0, 0, b, s, bl=c, br=c)]


# Each glyph: (box width, [polygons]).
def build_glyphs():
    g = {}
    t, m0, m1 = CAP - S, BAR[0], BAR[1]
    b = 470
    g["A"] = (b, [R(0, 0, S, CAP, tl=C), R(b - S, 0, b, CAP, tr=C), R(0, t, b, CAP, tl=C, tr=C), R(0, m0, b, m1)])
    g["B"] = (b, [R(0, 0, S, CAP, tl=C), R(0, t, b - 50, CAP, tl=C, tr=C), R(b - 50 - S, m0, b - 50, CAP, tr=C, br=40),
                  R(0, m0, b - 50, m1), R(b - S, 0, b, m1 + 20, tr=40, br=C), R(0, 0, b, S, br=C)])
    g["C"] = (b, [R(0, 0, S, CAP, tl=C, bl=C), R(0, t, b, CAP, tl=C), R(0, 0, b, S, bl=C, br=40)])
    # D: large diagonal corners of full stroke thickness (outer cut k, inner diagonals offset by S).
    k, q = 160, round(S * 2 ** 0.5)
    top_in = (b - k) + CAP - q    # inner top diagonal: x + y = top_in
    bot_in = q - (b - k)          # inner bottom diagonal: y - x = bot_in
    g["D"] = (b, [R(0, 0, S, CAP, tl=C), R(0, t, b - k, CAP, tl=C), R(0, 0, b - k, S), R(b - S, k, b, CAP - k),
                  P((b - k, CAP), (b, CAP - k), (b - S, top_in - (b - S)), (top_in - t, t)),
                  P((b - k, 0), (S - bot_in, S), (b - S, bot_in + (b - S)), (b, k))])
    g["E"] = (440, [R(0, 0, S, CAP, tl=C), R(0, t, 440, CAP, tl=C), R(0, m0, 370, m1), R(0, 0, 440, S, br=60)])
    g["F"] = (430, [R(0, 0, S, CAP, tl=C), R(0, t, 430, CAP, tl=C), R(0, m0, 360, m1)])
    g["G"] = (b, [R(0, 0, S, CAP, tl=C, bl=C), R(0, t, b, CAP, tl=C), R(0, 0, b, S, bl=C, br=C), R(b - S, 0, b, 380, br=C),
                  R(b - 220, 270, b, 380)])
    g["H"] = (b, [R(0, 0, S, CAP, tl=C), R(b - S, 0, b, CAP, br=C), R(0, m0, b, m1)])
    g["I"] = (S, [R(0, 0, S, CAP, tl=60, br=60)])
    g["J"] = (440, [R(440 - S, 0, 440, CAP, br=C), R(0, 0, 440, S, bl=C, br=C), R(0, 0, S, 260, bl=C)])
    g["K"] = (490, [R(0, 0, S, CAP, tl=C), H((S + 70, 330), (490 - 85, CAP), 170), H((490 - 85, 0), (S + 60, 400), 175)])
    g["L"] = (430, [R(0, 0, S, CAP, tl=C), R(0, 0, 430, S, br=60)])
    g["M"] = (590, [R(0, 0, S, CAP, tl=C), R(590 - S, 0, 590, CAP, br=C), H((90, CAP), (295, 200), 160), H((500, CAP), (295, 200), 160)])
    g["N"] = (500, [R(0, 0, S, CAP, tl=C), R(500 - S, 0, 500, CAP, br=C), H((85, CAP), (415, 0), 175)])
    g["O"] = (490, ring(490))
    g["P"] = (b, [R(0, 0, S, CAP, tl=C), R(0, t, b, CAP, tl=C, tr=C), R(b - S, m0, b, CAP, tr=C, br=60), R(0, m0, b, m1, br=60)])
    g["Q"] = (490, ring(490) + [H((400, 200), (520, -70), 150)])
    g["R"] = (b, g["P"][1] + [H((b - 180, 360), (b - 72, 0), 165)])
    g["S"] = (b, [R(0, t, b, CAP, tl=C), R(0, m0, S, CAP, tl=C, bl=60), R(0, m0, b, m1, bl=60, tr=60), R(b - S, 0, b, m1, tr=60, br=C),
                  R(0, 0, b, S, br=C)])
    g["T"] = (500, [R(0, t, 500, CAP, tl=C), R(250 - S // 2, 0, 250 + S // 2 + 4, CAP, br=50)])
    g["U"] = (b, [R(0, 0, S, CAP, bl=C, tl=40), R(b - S, 0, b, CAP, br=C), R(0, 0, b, S, bl=C, br=C)])
    g["V"] = (520, [H((82, CAP), (250, 0), 168), H((438, CAP), (270, 0), 168)])
    g["W"] = (700, [H((78, CAP), (195, 0), 158), H((350, 520), (195, 0), 158), H((350, 520), (505, 0), 158), H((622, CAP), (505, 0), 158)])
    g["X"] = (520, [H((85, CAP), (435, 0), 178), H((435, CAP), (85, 0), 178)])
    g["Y"] = (520, [H((85, CAP), (260, 330), 172), H((435, CAP), (260, 330), 172), R(260 - S // 2, 0, 260 + S // 2, 360, br=50)])
    g["Z"] = (500, [R(0, t, 500, CAP, tl=C), R(0, 0, 500, S, br=C), H((500 - 100, t + 4), (100, S - 4), 200)])
    # Digits.
    d = 440
    g["0"] = (d, ring(d) + [H((d - S - 30, t - 20), (S + 30, S + 20), 70)])
    g["1"] = (340, [R(150, 0, 150 + S, CAP), R(30, t, 150 + S, CAP, tl=C), R(30, 0, 330, S, br=50)])
    g["2"] = (d, [R(0, t, d, CAP, tl=C), R(d - S, m0, d, CAP, tr=C), R(0, m0, d, m1, tl=60, br=60), R(0, 0, S, m1, tl=60), R(0, 0, d, S, br=C)])
    g["3"] = (d, [R(0, t, d, CAP, tl=C, tr=C), R(d - S, 0, d, CAP, tr=C, br=C), R(90, m0, d, m1), R(0, 0, d, S, bl=C, br=C)])
    g["4"] = (470, [R(0, m0, S, CAP, tl=C), R(0, m0, 470, m1), R(300, 0, 300 + S, CAP, br=C)])
    g["5"] = (d, [R(0, t, d, CAP, tl=C), R(0, m0, S, CAP, tl=C), R(0, m0, d, m1, tr=C), R(d - S, 0, d, m1, tr=C, br=C), R(0, 0, d, S, bl=C, br=C)])
    g["6"] = (d, [R(0, 0, S, CAP, tl=C, bl=C), R(0, t, d, CAP, tl=C), R(0, m0, d, m1, tr=C), R(d - S, 0, d, m1, tr=C, br=C), R(0, 0, d, S, bl=C, br=C)])
    g["7"] = (d, [R(0, t, d, CAP, tl=C), H((d - 95, t + 6), (150, 0), 185)])
    g["8"] = (d, ring(d) + [R(0, m0, d, m1)])
    g["9"] = (d, [R(0, t, d, CAP, tl=C, tr=C), R(0, m0 - 10, S, CAP, tl=C, bl=C), R(0, m0 - 10, d, m1 - 10, bl=C), R(d - S, 0, d, CAP, tr=C, br=C),
                  R(0, 0, d, S, br=C)])
    # Punctuation and symbols.
    g["."] = (S, [R(0, 0, S, S, br=40)])
    g[","] = (S, [P((0, S), (S, S), (S, 0), (30, -150), (-50, -150))])
    g["!"] = (S, [R(0, 220, S, CAP, tl=60), R(0, 0, S, S, br=40)])
    g["?"] = (440, [R(0, t, 440, CAP, tl=C), R(440 - S, 330, 440, CAP, tr=C, br=60), R(150, 330, 440, 450, br=60), R(150, 220, 150 + S, 450),
                    R(150, 0, 150 + S, S, br=40)])
    g[":"] = (S, [R(0, 0, S, S, br=40), R(0, 360, S, 360 + S, br=40)])
    g[";"] = (S, g[","][1] + [R(0, 360, S, 360 + S, br=40)])
    g["-"] = (300, [R(0, m0, 300, m1)])
    g["+"] = (380, [R(0, m0, 380, m1), R(190 - 60, 160, 190 + 60, 545)])
    g["="] = (380, [R(0, 200, 380, 310), R(0, 395, 380, 505)])
    g["_"] = (470, [R(0, -150, 470, -40)])
    g["/"] = (400, [H((340, CAP), (60, 0), 150)])
    g["'"] = (110, [R(0, 470, 110, CAP, tl=40)])
    g['"'] = (260, [R(0, 470, 110, CAP, tl=40), R(150, 470, 260, CAP, tl=40)])
    g["("] = (220, [R(0, -60, 120, CAP + 60, tl=80, bl=80), R(0, CAP - 40, 220, CAP + 60, tl=80), R(0, -60, 220, 40, bl=80)])
    g[")"] = (220, [R(100, -60, 220, CAP + 60, tr=80, br=80), R(0, CAP - 40, 220, CAP + 60, tr=80), R(0, -60, 220, 40, br=80)])
    g["%"] = (540, [R(0, 440, 190, CAP, tl=60), R(350, 0, 540, 260, br=60), H((490, CAP), (50, 0), 120)])
    g["#"] = (500, [R(0, 200, 500, 300), R(0, 400, 500, 500), H((190, CAP - 40), (140, 40), 110), H((380, CAP - 40), (330, 40), 110)])
    g["<"] = (380, [P((0, 280), (0, 410), (380, 610), (380, 480)), P((0, 290), (0, 420), (380, 220), (380, 90))])
    g[">"] = (380, [P((380, 280), (380, 410), (0, 610), (0, 480)), P((380, 290), (380, 420), (0, 220), (0, 90))])
    g["*"] = (360, [R(130, 360, 230, CAP), P((0, 560), (40, 640), (360, 470), (320, 390)), P((0, 470), (40, 390), (360, 560), (320, 640))])
    # PBZ-130: money ("$1,240" in the shop and HUD) and the separator dot ("Round 3 · 2:41").
    # $: the S with thinner strokes inside the cap height and a stem through it, top and bottom.
    w, s2, d0, d1 = 450, 110, 300, 400
    g["$"] = (w, [R(0, CAP - 60 - s2, w, CAP - 60, tl=C), R(0, d0, s2, CAP - 60, tl=C, bl=50), R(0, d0, w, d1, bl=50, tr=50),
                  R(w - s2, 60, w, d1, tr=50, br=C), R(0, 60, w, 60 + s2, br=C), R(w // 2 - 55, -40, w // 2 + 55, CAP + 40, br=30)])
    g["·"] = (S, [R(0, m0 - 6, S, m0 - 6 + S, br=40)])
    return g


def oriented(poly):
    """Clockwise in y-up coordinates (TrueType's filled direction)."""
    area = sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]))
    return poly if area < 0 else poly[::-1]


def sheared(glyphs):
    """Final outlines: shift by LSB, shear, round to integers; advance widths."""
    out = {}
    for ch, (width, polys) in glyphs.items():
        contours = []
        for poly in polys:
            pts = [(round(x + LSB + y * SLANT), round(y)) for x, y in poly]
            contours.append(oriented(_dedupe(pts)))
        out[ch] = (width + LSB + RSB, contours)
    return out


# --- TrueType writer -----------------------------------------------------------------------------

def _checksum(data):
    data += b"\0" * ((4 - len(data) % 4) % 4)
    return sum(struct.unpack(">%dI" % (len(data) // 4), data)) & 0xFFFFFFFF


def _glyf(contours):
    if not contours:
        return b"", (0, 0, 0, 0), 0
    xs = [x for c in contours for x, _ in c]
    ys = [y for c in contours for _, y in c]
    bbox = (min(xs), min(ys), max(xs), max(ys))
    data = struct.pack(">hhhhh", len(contours), *bbox)
    ends, n = [], 0
    for c in contours:
        n += len(c)
        ends.append(n - 1)
    data += struct.pack(">%dH" % len(ends), *ends)
    data += struct.pack(">H", 0)  # no instructions
    flags = bytearray([0x01] * n)
    flags[0] |= 0x40  # OVERLAP_SIMPLE: contours overlap (union by the non-zero rule)
    data += bytes(flags)
    px = py = 0
    dx, dy = [], []
    for c in contours:
        for x, y in c:
            dx.append(x - px)
            dy.append(y - py)
            px, py = x, y
    data += struct.pack(">%dh" % n, *dx) + struct.pack(">%dh" % n, *dy)
    data += b"\0" * ((4 - len(data) % 4) % 4)
    return data, bbox, n


def _name_table():
    names = {
        0: "Copyright 2026 Sad Dev. Original typeface drawn by script for Painting Ball Z.",
        1: FAMILY, 2: STYLE, 3: "SadDev: %s %s: 2026" % (FAMILY, STYLE), 4: "%s %s" % (FAMILY, STYLE), 5: VERSION,
        6: "PBZDisplay-BoldItalic",
    }
    records, strings = [], b""
    for name_id, text in sorted(names.items()):
        raw = text.encode("utf-16-be")
        records.append(struct.pack(">HHHHHH", 3, 1, 0x409, name_id, len(raw), len(strings)))
        strings += raw
    head = struct.pack(">HHH", 0, len(records), 6 + 12 * len(records))
    return head + b"".join(records) + strings


def _cmap(mapping):
    codes = sorted(mapping)
    segs = [(c, c, mapping[c] - c) for c in codes] + [(0xFFFF, 0xFFFF, 1)]
    n = len(segs)
    search = 2 ** (n.bit_length() - 1) * 2
    body = struct.pack(">HHHH", n * 2, search, (search // 2).bit_length() - 1, n * 2 - search)
    body += struct.pack(">%dH" % n, *[e for _, e, _ in segs]) + struct.pack(">H", 0)
    body += struct.pack(">%dH" % n, *[s for s, _, _ in segs])
    body += struct.pack(">%dh" % n, *[((d + 32768) % 65536) - 32768 for _, _, d in segs])
    body += struct.pack(">%dH" % n, *([0] * n))
    sub = struct.pack(">HHH", 4, 6 + len(body), 0) + body
    return struct.pack(">HH", 0, 2) + struct.pack(">HHI", 0, 3, 20) + struct.pack(">HHI", 3, 1, 20) + sub


def write_ttf(path, glyphs):
    order = ["notdef", "space"] + sorted(glyphs)
    notdef = [oriented([(60, 0), (60, CAP), (440, CAP), (440, 0)]), oriented([(120, 60), (120, CAP - 60), (380, CAP - 60), (380, 60)])[::-1]]
    outlines = {"notdef": (560, notdef), "space": (270, [])}
    outlines.update(glyphs)
    glyf, loca, metrics = b"", [], []
    boxes, max_points, max_contours = [], 0, 0
    for key in order:
        adv, contours = outlines[key]
        data, bbox, npts = _glyf(contours)
        loca.append(len(glyf))
        glyf += data
        metrics.append((adv, bbox[0]))
        if contours:
            boxes.append(bbox)
        max_points = max(max_points, npts)
        max_contours = max(max_contours, len(contours))
    loca.append(len(glyf))
    x_min = min(b[0] for b in boxes)
    y_min = min(b[1] for b in boxes)
    x_max = max(b[2] for b in boxes)
    y_max = max(b[3] for b in boxes)
    mapping = {32: 1}
    for i, key in enumerate(order):
        if len(key) == 1:
            mapping[ord(key)] = i
            if key.isalpha():
                mapping[ord(key.lower())] = i
    adv_max = max(a for a, _ in metrics)
    head = struct.pack(">IIIIHHqqhhhhHHhhh", 0x00010000, 0x00010000, 0, 0x5F0F3CF5, 0x000B, UPM, 0, 0,
                       x_min, y_min, x_max, y_max, 0x0003, 8, 2, 1, 0)
    hhea = struct.pack(">IhhhHhhhhhhhhhhhH", 0x00010000, ASCENT, -DESCENT, 0, adv_max, min(l for _, l in metrics),
                       0, x_max, 1000, round(1000 * SLANT), 0, 0, 0, 0, 0, 0, len(order))
    maxp = struct.pack(">IHHHHHHHHHHHHHH", 0x00010000, len(order), max_points, max_contours, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0)
    hmtx = b"".join(struct.pack(">Hh", a, l) for a, l in metrics)
    avg = round(sum(a for a, _ in metrics) / len(metrics))
    os2 = struct.pack(">HhHHHhhhhhhhhhhh", 4, avg, 800, 5, 0, 650, 600, 0, 140, 650, 600, 0, 480, 50, 330, 0)
    os2 += bytes([2, 11, 8, 2, 2, 2, 2, 9, 2, 4])  # PANOSE: Latin text, heavy, oblique
    os2 += struct.pack(">IIII", 1, 0, 0, 0) + b"SADV"
    os2 += struct.pack(">HHHhhhHHII", 0x0021, min(mapping), max(c for c in mapping if c < 0xFFFF), ASCENT, -DESCENT, 0,
                       ASCENT, DESCENT, 1, 0)
    os2 += struct.pack(">hhHHH", 500, CAP, 0, 32, 2)
    post = struct.pack(">IihhIIIII", 0x00030000, round(-12.0 * 65536), -120, 60, 0, 0, 0, 0, 0)
    tables = {
        b"OS/2": os2, b"cmap": _cmap(mapping), b"glyf": glyf, b"head": head, b"hhea": hhea, b"hmtx": hmtx,
        b"loca": struct.pack(">%dI" % len(loca), *loca), b"maxp": maxp, b"name": _name_table(), b"post": post,
    }
    tags = sorted(tables)
    n = len(tags)
    search = 2 ** (n.bit_length() - 1) * 16
    font = struct.pack(">IHHHH", 0x00010000, n, search, (search // 16).bit_length() - 1, n * 16 - search)
    offset = 12 + 16 * n
    directory, body = b"", b""
    for tag in tags:
        data = tables[tag]
        directory += struct.pack(">4sIII", tag, _checksum(data), offset + len(body), len(data))
        body += data + b"\0" * ((4 - len(data) % 4) % 4)
    font += directory + body
    adjust = (0xB1B0AFBA - _checksum(font)) & 0xFFFFFFFF
    head_offset = offset + sum(len(tables[t]) + (4 - len(tables[t]) % 4) % 4 for t in tags[:tags.index(b"head")])
    font = font[:head_offset + 8] + struct.pack(">I", adjust) + font[head_offset + 12:]
    with open(path, "wb") as f:
        f.write(font)
    return len(order), len(font)


# --- Specimen (review raster, no font engine) ----------------------------------------------------

def rasterize(polys, width, height, scale, origin, ss=3):
    """Coverage of a union of convex polygons (font units, y up) on a width x height raster."""
    ys = (np.arange(height * ss) + 0.5) / ss
    xs = (np.arange(width * ss) + 0.5) / ss
    gx, gy = np.meshgrid(xs, ys)
    fx = (gx - origin[0]) / scale
    fy = (origin[1] - gy) / scale
    inside = np.zeros(gx.shape, bool)
    for poly in polys:
        p = np.array(poly, float)
        x0, y0, x1, y1 = p[:, 0].min(), p[:, 1].min(), p[:, 0].max(), p[:, 1].max()
        box = (fx >= x0) & (fx <= x1) & (fy >= y0) & (fy <= y1)
        if not box.any():
            continue
        sub = np.ones(int(box.sum()), bool)
        bx, by = fx[box], fy[box]
        for (ax, ay), (cx, cy) in zip(p, np.roll(p, -1, axis=0)):
            sub &= (cx - ax) * (by - ay) - (cy - ay) * (bx - ax) <= 0  # clockwise: inside on the right
        inside[box] |= sub
    return inside.reshape(height, ss, width, ss).mean(axis=(1, 3))


def specimen(glyphs, path):
    lines = ["PAINTING BALL Z", "ABCDEFGHIJKLM", "NOPQRSTUVWXYZ", "0123456789 !?.,:;-+=", "READY! ROUND 3/10 +250 #1 (X) 100%", "$1,240 · 2:41 · $80"]
    scale, line_h, width = 0.09, 100, 1700
    img = np.zeros((line_h * len(lines) + 20, width, 3))
    img[:] = (24, 34, 72)
    for row, text in enumerate(lines):
        pen = 0.0
        polys = []
        for ch in text:
            if ch == " ":
                pen += 270
                continue
            adv, contours = glyphs[ch]
            polys += [[(x + pen, y) for x, y in c] for c in contours]
            pen += adv
        cov = rasterize(polys, width, line_h, scale, (12, line_h - 20), ss=3)
        band = img[row * line_h + 10:(row + 1) * line_h + 10]
        band[:] = band * (1 - cov[..., None]) + np.array([255, 214, 40]) * cov[..., None]
    out = np.concatenate([img, np.full(img.shape[:2] + (1,), 255.0)], axis=2).astype(np.uint8)
    with open(path, "wb") as f:
        f.write(b"%d %d\n" % (out.shape[1], out.shape[0]))
        f.write(out.tobytes())


def main():
    glyphs = sheared(build_glyphs())
    count, size = write_ttf(sys.argv[1], glyphs)
    print("%s: %d glyphs, %d bytes" % (sys.argv[1], count, size))
    if len(sys.argv) > 2:
        specimen(glyphs, sys.argv[2])


if __name__ == "__main__":
    main()
