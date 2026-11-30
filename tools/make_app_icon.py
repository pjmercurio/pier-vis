"""Draws the PierVis app icon: looking down the underside of Scripps Pier at sunset,
weathered concrete pilings receding to a glowing vanishing point over long-exposure
water. Rendered procedurally (no photos) with a photographic finish.

    python3 tools/make_app_icon.py [appiconset-dir] [preview.png]
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 2048                         # working resolution
VP = (S * 0.5, S * 0.50)         # vanishing point / horizon
H = int(VP[1])
RNG = np.random.default_rng(11)


# ---------------------------------------------------------------- helpers

def noise(h, w, scale, octaves=5, stretch=(1, 1), seed=0):
    """Fractal value noise in 0..1. `scale` is the size of the largest feature in px;
    `stretch` elongates features (x, y)."""
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w))
    amp, total = 1.0, 0.0
    for o in range(octaves):
        s = scale / 2 ** o
        gw = max(2, int(w / (s * stretch[0])) + 2)
        gh = max(2, int(h / (s * stretch[1])) + 2)
        grid = Image.fromarray((rng.random((gh, gw)) * 255).astype(np.uint8))
        out += amp * np.asarray(grid.resize((w, h), Image.BICUBIC), float) / 255
        total += amp
        amp *= 0.55
    out /= total
    return (out - out.min()) / (out.max() - out.min() + 1e-9)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def vgrad(stops, h, w):
    ys = np.linspace(0, 1, h)
    col = np.zeros((h, 3))
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        m = (ys >= p0) & (ys <= p1)
        t = ((ys[m] - p0) / (p1 - p0))[:, None]
        col[m] = np.array(c0) * (1 - t) + np.array(c1) * t
    return np.repeat(col[:, None, :], w, axis=1)


def blur(a, r):
    """Gaussian blur of a float HxWxC array."""
    chans = [np.asarray(Image.fromarray(np.clip(a[..., i], 0, 255).astype(np.uint8)).filter(
        ImageFilter.GaussianBlur(r)), float) for i in range(a.shape[2])]
    return np.dstack(chans)


# ---------------------------------------------------------------- sky & sea

def sky():
    img = vgrad([(0.0, (58, 72, 118)), (0.30, (112, 108, 150)), (0.62, (214, 140, 112)),
                 (0.86, (250, 178, 108)), (1.0, (255, 214, 150))], H, S)
    yy, xx = np.mgrid[0:H, 0:S] / S
    # Clouds: stretched fractal noise, denser in a band above the horizon, lit warm from below.
    n = noise(H, S, S * 0.35, 6, stretch=(4.5, 1), seed=3)
    band = smoothstep(0.02, 0.18, yy) * (1 - smoothstep(0.40, 0.49, yy)) + 0.5 * (1 - smoothstep(0.0, 0.12, yy))
    cover = smoothstep(0.48, 0.78, n) * band
    detail = noise(H, S, S * 0.05, 4, stretch=(3, 1), seed=5)
    lit = np.dstack([255 + 0 * yy, 150 + 60 * yy, 80 + 60 * yy])            # orange → gold lower down
    shadow = np.array([96, 82, 112])
    t = smoothstep(0.35, 0.75, detail)[..., None]
    cloud = shadow * (1 - t) + lit * t
    img = img * (1 - cover[..., None] * 0.85) + cloud * cover[..., None] * 0.85
    # Glow of the setting sun behind the pier end.
    d = np.hypot((xx - 0.5) / 1.6, (yy - 0.5) * 1.6)
    g = np.exp(-(d / 0.16) ** 2)[..., None]
    img = img * (1 - 0.6 * g) + np.array([255, 226, 170]) * 0.6 * g
    return img


def sea(sky_img):
    h = S - H
    base = vgrad([(0.0, (238, 188, 140)), (0.15, (214, 162, 132)), (0.55, (148, 124, 138)),
                  (1.0, (78, 72, 96))], h, S)
    # Reflect the sky, softened and darkened.
    refl = blur(sky_img[::-1][:h], 18) * 0.85
    yy, xx = np.mgrid[0:h, 0:S] / S
    mix = 0.45 * (1 - smoothstep(0, 0.45, yy))[..., None]
    img = base * (1 - mix) + refl * mix
    # Long-exposure streaks.
    streak = noise(h, S, S * 0.25, 5, stretch=(14, 1), seed=8)
    img *= (0.82 + 0.36 * streak)[..., None]
    # Silky surf wash: long, soft bright bands.
    wash = smoothstep(0.55, 0.85, noise(h, S, S * 0.3, 5, stretch=(10, 1), seed=12))
    wash = wash * smoothstep(0.02, 0.2, yy)
    img = img * (1 - 0.35 * wash[..., None]) + np.array([226, 214, 226]) * 0.35 * wash[..., None]
    # Golden path of light down the middle.
    path = np.exp(-((xx - 0.5) / (0.06 + 0.25 * yy)) ** 2) * np.exp(-yy / 0.35)
    img = img + np.array([90, 60, 20]) * path[..., None]
    # Surf mist on the horizon.
    mist = np.exp(-(yy / 0.02) ** 2) * (0.6 + 0.4 * noise(h, S, S * 0.1, 3, stretch=(6, 1), seed=9))
    img = img * (1 - 0.5 * mist[..., None]) + np.array([240, 228, 230]) * 0.5 * mist[..., None]
    return img


# ---------------------------------------------------------------- pier

HALF_SPAN, WIDTH, UP, DOWN = S * 0.39, S * 0.10, S * 0.66, S * 0.40
DEPTHS = [1.0 * 1.55 ** k for k in range(13)]
CONCRETE = noise(S, S // 2, S * 0.08, 5, stretch=(1, 5), seed=21)   # vertical weathering streaks
PITS = noise(S, S // 2, S * 0.01, 3, seed=22)


def piling(w, h, side, z, waterline):
    """A weathered concrete piling, shaded and textured; `waterline` is the y (0..1)
    within the piling where it meets the water."""
    w, h = max(int(w), 2), max(int(h), 2)
    u = np.linspace(0, 1, w)[None, :]
    if side > 0:
        u = u[:, ::-1]                                   # u = 1 at the inner (sunlit) edge
    v = np.linspace(0, 1, h)[:, None]
    tex = np.asarray(Image.fromarray((CONCRETE * 255).astype(np.uint8)).resize((w, h), Image.BILINEAR), float) / 255
    pits = np.asarray(Image.fromarray((PITS * 255).astype(np.uint8)).resize((w, h), Image.BILINEAR), float) / 255
    haze = min(1, (z - 1) / 30)
    concrete = np.array([112, 96, 88]) * (1 - haze) + np.array([196, 158, 136]) * haze
    shade = (0.55 + 0.55 * u ** 1.5) * (0.72 + 0.5 * tex) * (0.86 + 0.24 * pits)
    shade = shade * (0.75 + 0.25 * smoothstep(0.0, 0.25, v))      # occluded under the deck
    img = concrete[None, None, :] * shade[..., None]
    # Wet, darker, greener band above the waterline (tidal zone).
    wet = smoothstep(waterline - 0.26, waterline - 0.20, v)[..., None] * (1 - 0.7 * haze)
    img = img * (1 - 0.6 * wet) + np.array([50, 52, 44]) * 0.6 * wet
    # Warm rim light on the inner edge.
    rim = smoothstep(0.80, 1.0, u)[..., None] * (1 - 0.6 * haze)
    img = img * (1 - 0.5 * rim) + np.array([255, 170, 96]) * 0.5 * rim
    return np.clip(img, 0, 255)


def deck_and_pilings(img):
    yy, xx = np.mgrid[0:S, 0:S].astype(float)
    # Deck underside: lit by the sunset bounce near the far end, dark overhead.
    deck_w = HALF_SPAN + WIDTH * 0.5
    zn, zf = 0.3, DEPTHS[-1]
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon([(VP[0] - deck_w / zn, VP[1] - UP / zn), (VP[0] + deck_w / zn, VP[1] - UP / zn),
                                  (VP[0] + deck_w / zf, VP[1] - UP / zf), (VP[0] - deck_w / zf, VP[1] - UP / zf)], fill=255)
    m = np.asarray(mask, float)[..., None] / 255
    dist = np.hypot(xx - VP[0], yy - VP[1]) / S
    warm = np.exp(-dist / 0.18)[..., None]
    tex = noise(S, S, S * 0.05, 4, seed=31)[..., None]
    ceiling = (np.array([46, 40, 44]) * (1 - warm) + np.array([200, 140, 100]) * warm) * (0.9 + 0.2 * tex)
    img[:] = img * (1 - m) + ceiling * m

    pil = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(pil)
    # Light at the far end of the pier.
    lw, lh = S * 0.011, S * 0.026
    d.rectangle([VP[0] - lw, VP[1] - lh, VP[0] + lw, VP[1] + lh * 0.1], fill=(255, 246, 224))

    shadows = Image.new("L", (S, S), 0)              # reflections in the water
    sd = ImageDraw.Draw(shadows)
    foam = Image.new("L", (S, S), 0)
    fd = ImageDraw.Draw(foam)
    for z in reversed(DEPTHS):
        x_off, w = HALF_SPAN / z, WIDTH / z
        top, bottom = VP[1] - UP / z, VP[1] + DOWN / z
        haze = min(1, (z - 1) / 30)
        # Cross beam, with a warm lit lower edge.
        bt, bb = top - S * 0.03 / z, top + S * 0.035 / z
        beam = tuple(int(c) for c in np.array([54, 46, 48]) * (1 - haze) + np.array([170, 128, 108]) * haze)
        d.rectangle([VP[0] - x_off, bt, VP[0] + x_off, bb], fill=beam)
        d.rectangle([VP[0] - x_off, bb - S * 0.006 / z, VP[0] + x_off, bb],
                    fill=tuple(min(255, int(c * 1.6)) for c in beam))
        for side in (-1, 1):
            cx = VP[0] + side * x_off
            y0 = max(top, -10)
            # Piling runs a little below the waterline; the sea covers the rest.
            y1 = bottom + S * 0.01 / z
            p = piling(w, y1 - y0, side, z, (bottom - y0) / (y1 - y0))
            pil.paste(Image.fromarray(p.astype(np.uint8)), (int(cx - w / 2), int(y0)))
            sd.rectangle([cx - w * 0.4, bottom, cx + w * 0.4, bottom + DOWN / z * 1.4], fill=int(150 * (1 - 0.5 * haze)))
            # Foam where the surge wraps around the piling.
            fd.ellipse([cx - w * 1.3, bottom - S * 0.01 / z, cx + w * 1.3, bottom + S * 0.03 / z],
                       fill=int(255 * (1 - 0.6 * haze)))
    img[:] = np.asarray(pil, float)
    # Soft, streaky reflections.
    sh = np.asarray(shadows.filter(ImageFilter.GaussianBlur(S * 0.008)), float) / 255
    fade = 1 - smoothstep(VP[1], S, yy)
    streak = noise(S, S, S * 0.2, 4, stretch=(10, 1), seed=41)
    k = (sh * fade * (0.7 + 0.5 * streak) * (yy > VP[1]))[..., None]
    img[:] = img * (1 - 0.55 * k) + np.array([40, 34, 48]) * 0.55 * k
    # Soft foam: blurred, broken up by noise.
    fm = np.asarray(foam.filter(ImageFilter.GaussianBlur(S * 0.01)), float) / 255
    fm = fm * smoothstep(0.3, 0.75, noise(S, S, S * 0.03, 4, stretch=(3, 1), seed=43))
    img[:] = img * (1 - 0.6 * fm[..., None]) + np.array([235, 228, 232]) * 0.6 * fm[..., None]


# ---------------------------------------------------------------- finish

def finish(img):
    yy, xx = np.mgrid[0:S, 0:S] / S
    # Bloom around the brightest areas (sun glow, horizon, light at the end).
    bright = np.clip(img - 200, 0, 255) * 1.4
    img = img + blur(bright, S * 0.02) * 0.6
    # Slight blur in the distance (depth of field) around the vanishing point.
    soft = blur(img, 2.5)
    dmask = np.exp(-(np.hypot(xx - 0.5, (yy - 0.5) * 1.5) / 0.12) ** 2)[..., None]
    img = img * (1 - dmask) + soft * dmask
    # Vignette and fine grain.
    v = 1 - 0.32 * smoothstep(0.35, 0.85, np.hypot(xx - 0.5, yy - 0.5) * 1.25)
    img = img * v[..., None]
    img = img + (RNG.random((S, S, 1)) - 0.5) * 7
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))


def build():
    top = sky()
    img = np.vstack([top, sea(top)])
    deck_and_pilings(img)
    return finish(img)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "PierViz/Assets.xcassets/AppIcon.appiconset"
    os.makedirs(out, exist_ok=True)
    art = build()
    images = []
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = pt * scale
            name = f"icon_{pt}x{pt}@{scale}x.png"
            small = art.resize((px, px), Image.LANCZOS)
            if px <= 64:                     # keep tiny sizes crisp
                small = small.filter(ImageFilter.UnsharpMask(radius=0.6, percent=60, threshold=0))
            small.save(os.path.join(out, name))
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{pt}x{pt}"})
    with open(os.path.join(out, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)
    if len(sys.argv) > 2:
        art.resize((768, 768), Image.LANCZOS).save(sys.argv[2])


if __name__ == "__main__":
    main()
