#!/usr/bin/env python3
"""Presses the flat shapes below into beveled platinum icons (needs scipy). Run it only when a shape changes; the results are kept in icons/metal/."""
import io
import pathlib
import subprocess

import numpy as np
from PIL import Image
from scipy import ndimage

OUT = pathlib.Path(__file__).parent / "icons/metal"
SHAPES = {   # on a 100 x 100 board, black is metal, white is cut away
    "calc": '<rect x="20" y="10" width="60" height="80" rx="10"/><g fill="#fff"><rect x="30" y="20" width="40" height="15" rx="4"/>'
            + "".join(f'<circle cx="{x}" cy="{y}" r="5.2"/>' for y in (48, 63, 78) for x in (35, 50, 65)) + "</g>",
    "text": '<path d="M29 9h30l18 18v57q0 7-7 7H29q-7 0-7-7V16q0-7 7-7z"/><g stroke="#fff" stroke-width="6.500" stroke-linecap="round"><path d="M35 44h29M35 58h29M35 72h17"/></g>',
    "photos": '<rect x="10" y="17" width="80" height="66" rx="10"/><path fill="#fff" d="M20 73V29q0-2 2-2h56q2 0 2 2v44z"/><circle cx="35" cy="40" r="7"/><path d="M20 75l19-19 10 9 16-20 17 21v9z"/>',
    "player": '<path d="M27 15q0-8 7-4l49 34q7 5 0 10L34 89q-7 4-7-4z"/>',
    "terminal": '<g fill="none" stroke="#000" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"><path d="M18 26l25 24-25 24M55 76h27"/></g>',
    "recorder": '<rect x="7" y="25" width="58" height="50" rx="11"/><path d="M70 43l17-11q6-3 6 3v30q0 6-6 3L70 57z"/><circle cx="36" cy="50" r="13" fill="#fff"/><circle cx="36" cy="50" r="7"/>',
}
N = 768


def metal(shape):
    doc = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="-4 -4 108 108"><rect x="-4" y="-4" width="108" height="108" fill="#fff"/>{shape}</svg>'
    png = subprocess.run(["rsvg-convert", "-w", str(N)], input=doc.encode(), check=True, stdout=subprocess.PIPE).stdout
    ink = 1 - np.asarray(Image.open(io.BytesIO(png)).convert("L"), float) / 255
    d = ndimage.distance_transform_edt(ink > .5)
    edge = 44
    h = ndimage.gaussian_filter(np.where(d < edge, np.sqrt(np.clip(1 - (1 - np.minimum(d, edge) / edge) ** 2, 0, 1)), 1) * edge * .8, 3)
    gy, gx = np.gradient(h)
    nz = 1 / np.sqrt(gx ** 2 + gy ** 2 + 1)
    ny, nx = -gy * nz, -gx * nz
    facing = np.clip(-.45 * nx - .72 * ny + .53 * nz, -1, 1)           # light from the upper left
    tone = np.interp(facing, [-1, -.35, .1, .45, .6, .85, 1], [48, 66, 104, 146, 166, 226, 255])
    tone += 16 * np.sin(np.linspace(0, np.pi * 2, N))[:, None] * nz     # a soft room reflection
    a = ndimage.gaussian_filter(ink, .8)
    px = np.dstack([np.clip(tone + t, 0, 255) for t in (-2, 0, 5)] + [a * 255]).astype("uint8")
    return Image.fromarray(px, "RGBA").resize((192, 192), Image.LANCZOS)


OUT.mkdir(parents=True, exist_ok=True)
for name, shape in SHAPES.items():
    metal(shape).save(OUT / f"{name}.webp", lossless=True)
