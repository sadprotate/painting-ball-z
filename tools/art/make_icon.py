"""PBZ-124: the application icon, derived from the Painting Ball Z branding (ART_DIRECTION.md §8).

Drawn as vectors and rendered at every icon size (no downscaled bitmap): a navy badge with a gold
rim, the red "Z" of PBZ Display (tools/art/make_font.py) with a thick black outline and a light
top edge, the logo's gold orbit ring passing behind the Z and in front of it, and from 48 px up
the logo's red paintball with a yellow star.

Usage:
  python tools/art/make_icon.py <out_dir>
writes icon_<size>.rgba for 256, 128, 64, 48, 32 and 16 px (encode them with
tools/art/image_raw.gd), then:
  python tools/art/make_icon.py --ico <icon.ico> <png256> <png128> <png64> <png48> <png32> <png16>
"""
import os
import struct
import sys

import numpy as np
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_font  # noqa: E402

SIZES = [256, 128, 64, 48, 32, 16]
SS = 4
NAVY_TOP = np.array([34, 52, 128.0])
NAVY_BOTTOM = np.array([12, 20, 56.0])
GOLD = np.array([255, 196, 32.0])
GOLD_LIGHT = np.array([255, 236, 130.0])
RED_TOP = np.array([255, 70, 46.0])
RED_BOTTOM = np.array([196, 10, 16.0])
OUTLINE = np.array([14, 10, 18.0])
STAR = np.array([255, 222, 40.0])


def over(dst, colour, alpha):
    a = alpha[..., None]
    dst[..., :3] = colour * a + dst[..., :3] * (1 - a)
    dst[..., 3] = alpha + dst[..., 3] * (1 - alpha)


def z_mask(n, u, v, cap):
    """The Z of PBZ Display, cap height `cap` of the icon, centred."""
    width, polys = make_font.build_glyphs()["Z"]
    polys = [[(x + y * make_font.SLANT, y) for x, y in p] for p in polys]
    xs = [x for p in polys for x, _ in p]
    xc = (min(xs) + max(xs)) / 2
    yc = make_font.CAP / 2
    scale = cap / make_font.CAP
    fx = (u - 0.5) / scale + xc
    fy = (0.5 - v) / scale + yc
    inside = np.zeros(u.shape, bool)
    for poly in polys:
        p = np.array(make_font.oriented(poly), float)
        sub = np.ones(u.shape, bool)
        for (ax, ay), (cx, cy) in zip(p, np.roll(p, -1, axis=0)):
            sub &= (cx - ax) * (fy - ay) - (cy - ay) * (fx - ax) <= 0
        inside |= sub
    return inside


def ellipse_ring(u, v, centre, radii, angle, thickness):
    c, s = np.cos(angle), np.sin(angle)
    x = (u - centre[0]) * c + (v - centre[1]) * s
    y = -(u - centre[0]) * s + (v - centre[1]) * c
    outer = (x / (radii[0] + thickness / 2)) ** 2 + (y / (radii[1] + thickness / 2)) ** 2 <= 1
    inner = (x / (radii[0] - thickness / 2)) ** 2 + (y / (radii[1] - thickness / 2)) ** 2 <= 1
    return outer & ~inner, y


def _convex(u, v, pts):
    """Inside a convex polygon given in either winding."""
    pts = np.array(pts)
    signs = []
    for (ax, ay), (cx, cy) in zip(pts, np.roll(pts, -1, axis=0)):
        signs.append((cx - ax) * (v - ay) - (cy - ay) * (u - ax))
    signs = np.array(signs)
    return (signs >= 0).all(axis=0) | (signs <= 0).all(axis=0)


def star(u, v, centre, r_out, r_in):
    """A five-point star, tip up: the inner pentagon and its five tip triangles."""
    tips = [(centre[0] + r_out * np.cos(-np.pi / 2 + k * 2 * np.pi / 5), centre[1] + r_out * np.sin(-np.pi / 2 + k * 2 * np.pi / 5))
            for k in range(5)]
    notches = [(centre[0] + r_in * np.cos(-np.pi / 2 + (k + 0.5) * 2 * np.pi / 5), centre[1] + r_in * np.sin(-np.pi / 2 + (k + 0.5) * 2 * np.pi / 5))
               for k in range(5)]
    inside = _convex(u, v, notches)
    for k in range(5):
        inside |= _convex(u, v, [notches[k - 1], tips[k], notches[k]])
    return inside


def render(n):
    m = n * SS
    grid = (np.arange(m) + 0.5) / m
    u, v = np.meshgrid(grid, grid)
    px = 1.0 / n
    img = np.zeros((m, m, 4))
    # Badge: navy disc with a gold rim.
    d = np.hypot(u - 0.5, v - 0.5)
    rim = max(0.03, 1.2 * px)
    disc = d <= 0.485
    over(img, NAVY_TOP * (1 - v[..., None]) + NAVY_BOTTOM * v[..., None], disc.astype(float))
    over(img, GOLD, (disc & (d > 0.485 - rim)).astype(float))
    detailed = n >= 48
    ring, ring_y = ellipse_ring(u, v, (0.5, 0.56), (0.43, 0.15), np.radians(-18), max(0.045, 1.5 * px))
    if detailed:
        back = ring & (ring_y < 0) & disc
        over(img, GOLD, back.astype(float))
    # The Z: black outline, red gradient, a light top edge.
    cap = 0.58 if detailed else 0.66
    zm = z_mask(n, u, v, cap)
    outline_px = max(0.045, 1.6 * px) * m
    outline = ndimage.distance_transform_edt(~zm) <= outline_px
    over(img, OUTLINE, outline.astype(float))
    t = np.clip((v - 0.2) / 0.6, 0, 1)[..., None]
    over(img, RED_TOP * (1 - t) + RED_BOTTOM * t, zm.astype(float))
    if detailed:
        shine = zm & ~ndimage.binary_erosion(zm, iterations=max(1, int(0.018 * m))) & (v < 0.5)
        shine &= ndimage.shift(zm.astype(float), (int(0.03 * m), 0), order=0) < 0.5
        over(img, np.array([255, 190, 170.0]), shine.astype(float) * 0.9)
        # Ring in front: the lower half, with a dark edge where it crosses the Z.
        front = ring & (ring_y >= 0)
        edge = ndimage.binary_dilation(front, iterations=max(1, int(0.012 * m))) & ~front & zm
        over(img, OUTLINE, edge.astype(float))
        t2 = np.clip((ring_y + 0.15) / 0.3, 0, 1)[..., None]
        over(img, GOLD_LIGHT * (1 - t2) + GOLD * t2, front.astype(float))
        # The paintball with a star.
        bc, br = (0.25, 0.74), 0.115
        ball_d = np.hypot(u - bc[0], v - bc[1])
        over(img, OUTLINE, (ball_d <= br + 0.03).astype(float))
        shade = np.clip(((u - bc[0]) + (v - bc[1])) / (2 * br) + 0.5, 0, 1)[..., None]
        over(img, RED_TOP * (1 - shade) + RED_BOTTOM * shade, (ball_d <= br).astype(float))
        over(img, STAR, (star(u, v, (bc[0] + 0.012, bc[1] + 0.008), br * 0.66, br * 0.27) & (ball_d <= br)).astype(float))
        glint = np.hypot(u - (bc[0] - 0.045), v - (bc[1] - 0.05)) <= br * 0.22
        over(img, np.array([255, 255, 255.0]), glint.astype(float) * 0.85)
    # Downsample (premultiplied average).
    premul = np.concatenate([img[..., :3] * img[..., 3:4], img[..., 3:4]], axis=2)
    small = premul.reshape(n, SS, n, SS, 4).mean(axis=(1, 3))
    a = np.maximum(small[..., 3:4], 1e-6)
    return np.concatenate([np.clip(small[..., :3] / a, 0, 255), small[..., 3:4] * 255], axis=2)


def write_raw(path, rgba):
    out = np.clip(np.rint(rgba), 0, 255).astype(np.uint8)
    with open(path, "wb") as f:
        f.write(b"%d %d\n" % (out.shape[1], out.shape[0]))
        f.write(out.tobytes())


def write_ico(path, pngs):
    """An ICO holding one PNG image per size (Windows Vista and later)."""
    blobs = [open(p, "rb").read() for p in pngs]
    offset = 6 + 16 * len(blobs)
    header = struct.pack("<HHH", 0, 1, len(blobs))
    entries = b""
    for size, blob in zip(SIZES, blobs):
        entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(blob), offset)
        offset += len(blob)
    with open(path, "wb") as f:
        f.write(header + entries + b"".join(blobs))


def main():
    if sys.argv[1] == "--ico":
        write_ico(sys.argv[2], sys.argv[3:])
        print("wrote %s (%d sizes)" % (sys.argv[2], len(sys.argv) - 3))
        return
    for n in SIZES:
        write_raw(os.path.join(sys.argv[1], "icon_%d.rgba" % n), render(n))
    print("rendered %s" % SIZES)


if __name__ == "__main__":
    main()
