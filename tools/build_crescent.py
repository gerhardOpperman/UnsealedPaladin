"""Generate Crescent.tga with Python, NumPy and Pillow. No build step in WoW."""

from pathlib import Path

import numpy as np
from PIL import Image


def layer(luminance, alpha):
    grey, opacity = np.broadcast_arrays(luminance, alpha)
    pixels = np.stack((grey, grey, grey, opacity), axis=-1)
    return Image.fromarray((np.clip(pixels, 0, 1) * 255).round().astype("uint8"))


# Four 128 x 512 columns, at 50 x 200 UI units. Match the tip positions
# and quadratic center line in Crescent.lua. Downsample for soft edges.
scale = 4
y, x = np.mgrid[:512 * scale, :128 * scale]
x = (x + 0.5) * 50 / (128 * scale) - 25
y = (y + 0.5) * 200 / (512 * scale) - 100
t = y / 92
offset = x - (20 * t**2 - 10)
taper = np.maximum(0, 1 - t**2) ** 0.72
half = 0.55 + 3.55 * taper
edge = np.abs(offset) - half
inside = np.abs(t) <= 1

# Recessed dark channel with a fine, lit outer lip.
rim = np.exp(-((edge - 0.55) / 0.38) ** 2)
track = layer(0.07 + 0.10 * taper + rim * (0.38 + 0.3 * taper),
              inside * np.where(edge < 1.45, 0.94, 0.4 * np.exp(-(edge - 1.45) ** 2)))

# The body and the specular reflection get different tints in the client.
u = offset / half
body = layer(np.where(edge <= 0, 0.56 + 0.44 * np.exp(-((u + 0.18) / 0.82) ** 2), 1),
             inside * np.where(edge <= 0, 1, 0.32 * taper * np.exp(-(edge / 4.5) ** 2)))
shine = 0.94 * np.exp(-((u + 0.52) / 0.23) ** 2) + 0.42 * np.exp(-((u + 0.16) / 0.67) ** 2)
highlight = layer(1, inside * (edge <= 0) * shine * (0.52 + 0.48 * taper))

# A small four-point reflection at the moving edge, in the top 128 x 128 tile.
v = y + 75
flare = 0.6 * np.exp(-(x*x + v*v) / 72)
flare += np.exp(-(x / 11)**2 - (v / 1.4)**2) + np.exp(-(x / 1.3)**2 - (v / 8)**2)
spark = layer(1, flare)

atlas = Image.new("RGBA", (512, 512))
for i, column in enumerate((track, body, highlight, spark)):
    atlas.paste(column.resize((128, 512), Image.Resampling.LANCZOS), (128 * i, 0))

# Two white masks below the spark let WoW tint the halo and bright rim
# independently. Keep the timer center transparent on both layers.
distance = edge - 1.65
core = np.exp(-(distance / 1.15) ** 2)
halo = np.exp(-(np.maximum(distance, 0) / 5.6) ** 2)
inner_fade = np.clip((edge + 0.2) / 1.2, 0, 1)
tip_fade = np.exp(-(np.maximum(np.abs(y) - 92, 0) / 2.65) ** 2)
fade = inner_fade * tip_fade
for top, opacity in ((132, 0.82 * halo + 0.3 * core), (320, 1.4 * core)):
    mask = layer(1, fade * opacity)
    atlas.paste(mask.resize((128, 184), Image.Resampling.LANCZOS), (384, top))
atlas.save(Path(__file__).resolve().parents[1] / "Crescent.tga")
