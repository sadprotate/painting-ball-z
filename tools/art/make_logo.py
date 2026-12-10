"""PBZ-124: the in-game logo from the owner's supplied branding reference (ART_DIRECTION.md §8).

Removes the reference's flat background and writes a transparent, cropped, resized copy:
  1. the background colour is the median of the border pixels;
  2. the background region is every background-like pixel connected to the border (white
     highlights enclosed by the letters' outline stay opaque);
  3. edge pixels get their alpha by unmixing: pixel = a * foreground + (1 - a) * background, the
     foreground being the colour of the nearest solid pixel; glows far from any solid pixel fade
     with their distance from the background colour and keep only coloured light (the
     reference's grey watercolour haze would read as smudges over a dark menu);
  4. colours are un-premultiplied, the result cropped to its visible bounds and downscaled with
     an area filter.

Usage (raw RGBA files from tools/art/image_raw.gd):
  python tools/art/make_logo.py <logo_src.rgba> <logo_out.rgba> [width]
The original reference stays in concept_art/ (never imported or exported).
"""
import sys

import numpy as np
from scipy import ndimage

BG_LIKE = 70.0      # Euclidean RGB distance below which a border-connected pixel is background
GLOW_FLOOR = 28.0   # distance at which a far glow starts to show
GLOW_CHROMA = (12.0, 40.0)  # far glows show only coloured light: grey watercolour haze fades out
EDGE_BAND = 3       # pixels around solid shapes whose alpha is unmixed
CROP_MARGIN = 10


def read_raw(path):
    data = open(path, "rb").read()
    newline = data.index(b"\n")
    width, height = map(int, data[:newline].split())
    return np.frombuffer(data[newline + 1:], np.uint8).reshape(height, width, 4).astype(np.float64)


def write_raw(path, rgba):
    height, width = rgba.shape[:2]
    out = np.clip(np.rint(rgba), 0, 255).astype(np.uint8)
    with open(path, "wb") as f:
        f.write(b"%d %d\n" % (width, height))
        f.write(out.tobytes())


def remove_background(src):
    rgb = src[..., :3]
    border = np.concatenate([rgb[0], rgb[-1], rgb[:, 0], rgb[:, -1]])
    bg = np.median(border, axis=0)
    dist = np.linalg.norm(rgb - bg, axis=2)
    like = dist < BG_LIKE
    labels, _count = ndimage.label(like, structure=np.ones((3, 3)))
    edge_labels = np.unique(np.concatenate([labels[0], labels[-1], labels[:, 0], labels[:, -1]]))
    background = np.isin(labels, edge_labels[edge_labels > 0])
    solid = ndimage.binary_erosion(~background, iterations=2)
    solid_dist, indices = ndimage.distance_transform_edt(~solid, return_indices=True)
    fg = rgb[indices[0], indices[1]]
    delta = fg - bg
    denom = np.maximum((delta * delta).sum(axis=2), 1e-6)
    unmixed = np.clip(((rgb - bg) * delta).sum(axis=2) / denom, 0.0, 1.0)
    chroma = rgb.max(axis=2) - rgb.min(axis=2)
    glow = (np.clip((dist - GLOW_FLOOR) / (BG_LIKE - GLOW_FLOOR), 0.0, 1.0)
            * np.clip((chroma - GLOW_CHROMA[0]) / (GLOW_CHROMA[1] - GLOW_CHROMA[0]), 0.0, 1.0))
    alpha = np.ones(dist.shape)
    band = (~solid) & (solid_dist <= EDGE_BAND)
    alpha[band] = unmixed[band]
    far = background & (solid_dist > EDGE_BAND)
    alpha[far] = glow[far]
    # Un-premultiply against the background: colour = bg + (pixel - bg) / alpha.
    safe = np.maximum(alpha, 1e-3)[..., None]
    colour = np.clip(bg + (rgb - bg) / safe, 0.0, 255.0)
    colour[band] = np.where(unmixed[band][:, None] > 0.02, colour[band], fg[band])
    out = np.concatenate([colour, alpha[..., None] * 255.0], axis=2)
    out[alpha < 0.01] = 0.0
    return out, bg


def crop(rgba):
    visible = rgba[..., 3] > 2.0
    rows = np.where(visible.any(axis=1))[0]
    cols = np.where(visible.any(axis=0))[0]
    top = max(rows[0] - CROP_MARGIN, 0)
    bottom = min(rows[-1] + CROP_MARGIN + 1, rgba.shape[0])
    left = max(cols[0] - CROP_MARGIN, 0)
    right = min(cols[-1] + CROP_MARGIN + 1, rgba.shape[1])
    return rgba[top:bottom, left:right]


def resize(rgba, width):
    """Area-filtered downscale in premultiplied space."""
    scale = width / rgba.shape[1]
    if scale >= 1.0:
        return rgba
    alpha = rgba[..., 3:4] / 255.0
    premul = np.concatenate([rgba[..., :3] * alpha, rgba[..., 3:4]], axis=2)
    sigma = 0.45 / scale
    blurred = np.stack([ndimage.gaussian_filter(premul[..., c], sigma) for c in range(4)], axis=2)
    height = max(1, round(rgba.shape[0] * scale))
    ys = (np.arange(height) + 0.5) / scale - 0.5
    xs = (np.arange(width) + 0.5) / (width / rgba.shape[1]) - 0.5
    grid = np.meshgrid(ys, xs, indexing="ij")
    small = np.stack([ndimage.map_coordinates(blurred[..., c], grid, order=1, mode="nearest") for c in range(4)], axis=2)
    a = np.maximum(small[..., 3:4] / 255.0, 1e-4)
    colour = np.clip(small[..., :3] / a, 0.0, 255.0)
    return np.concatenate([colour, small[..., 3:4]], axis=2)


def main():
    src = read_raw(sys.argv[1])
    width = int(sys.argv[3]) if len(sys.argv) > 3 else 1280
    cleaned, bg = remove_background(src)
    cropped = crop(cleaned)
    out = resize(cropped, width)
    write_raw(sys.argv[2], out)
    opaque = (out[..., 3] > 250).mean()
    print("background %s; cropped %dx%d -> %dx%d; opaque share %.2f" % (
        bg.astype(int).tolist(), cropped.shape[1], cropped.shape[0], out.shape[1], out.shape[0], opaque))


if __name__ == "__main__":
    main()
