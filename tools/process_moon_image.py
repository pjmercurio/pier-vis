import sys
import numpy as np
from PIL import Image, ImageFilter, ImageDraw
src, out, preview = sys.argv[1:4]
im = Image.open(src).convert("RGBA")
a = np.array(im)
ys, xs = np.where(a[:, :, 3] > 128)
x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
r = max(x1 - x0, y1 - y0) / 2
print("disc", cx, cy, r)
side = int(2 * r) + 2
disc = im.crop((int(cx - side / 2), int(cy - side / 2), int(cx - side / 2) + side, int(cy - side / 2) + side))
# Rotate to north-up (the source is turned ~41° counter-clockwise).
disc = disc.rotate(-41, resample=Image.BICUBIC, expand=False)
rgb = np.array(disc.convert("RGB")).astype(float) / 255
L = rgb @ np.array([0.299, 0.587, 0.114])
lo, hi = np.percentile(L[np.array(disc)[:, :, 3] > 200], [1, 99.5])
L = np.clip((L - lo) / (hi - lo), 0, 1)
L = 0.30 + 0.66 * L ** 0.95          # soft grey maria, bright highlands
tint = np.array([1.0, 0.985, 0.955])  # faint warm cast
outrgb = np.clip(L[:, :, None] * tint, 0, 1)
img = Image.fromarray((outrgb * 255).astype(np.uint8), "RGB")
size = 360
img = img.resize((size, size), Image.LANCZOS).filter(ImageFilter.UnsharpMask(radius=1.2, percent=45, threshold=1))
# Clean circular alpha, slightly inset to drop the source's edge fringe (supersampled for antialiasing).
m = Image.new("L", (size * 4, size * 4), 0)
ImageDraw.Draw(m).ellipse((6, 6, size * 4 - 7, size * 4 - 7), fill=255)
img.putalpha(m.resize((size, size), Image.LANCZOS))
img.save(out)
bg = Image.new("RGB", (size, size), (20, 20, 24)); bg.paste(img, (0, 0), img); bg.save(preview)
