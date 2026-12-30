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
    'mail': '<rect x="9" y="21" width="82" height="58" rx="10"/><path fill="none" stroke="#fff" stroke-width="6.500" stroke-linecap="round" stroke-linejoin="round" d="M20 33l30 24 30-24"/>',
    'calendar': '<rect x="13" y="17" width="74" height="70" rx="11"/><g stroke="#000" stroke-width="9" stroke-linecap="round"><path d="M32 11v12M68 11v12"/></g><rect x="22" y="38" width="56" height="40" rx="3" fill="#fff"/><g><rect x="28" y="44" width="10" height="10" rx="2.500"/><rect x="45" y="44" width="10" height="10" rx="2.500"/><rect x="62" y="44" width="10" height="10" rx="2.500"/><rect x="28" y="61" width="10" height="10" rx="2.500"/><rect x="45" y="61" width="10" height="10" rx="2.500"/><rect x="62" y="61" width="10" height="10" rx="2.500"/></g>',
    'notes': '<path d="M20 11h60q8 0 8 8v43L62 89H20q-8 0-8-8V19q0-8 8-8z"/><g stroke="#fff" stroke-width="6.500" stroke-linecap="round"><path d="M27 31h46M27 46h46M27 61h24"/></g><path fill="#fff" d="M62 89V70q0-8 8-8h18l-4 4H71q-5 0-5 5v14z"/>',
    'clock': '<circle cx="50" cy="50" r="40"/><circle cx="50" cy="50" r="29" fill="#fff"/><path fill="none" stroke="#000" stroke-width="8" stroke-linecap="round" stroke-linejoin="round" d="M50 31v19l12 9"/>',
    'camera': '<path d="M35 18h30l7 11h9q9 0 9 9v33q0 9-9 9H19q-9 0-9-9V38q0-9 9-9h9z"/><circle cx="50" cy="54" r="19" fill="#fff"/><circle cx="50" cy="54" r="12"/>',
    'phones': '<rect x="27" y="6" width="46" height="88" rx="11"/><path fill="#fff" d="M36 22h28v50H36z"/><circle cx="50" cy="83" r="4.500" fill="#fff"/><path fill="none" stroke="#000" stroke-width="6.500" stroke-linecap="round" stroke-linejoin="round" d="M50 62V34M41 42l9-9 9 9"/>',
    'voice': '<g stroke="#000" stroke-width="10" stroke-linecap="round"><path d="M12 43v14M31 30v40M50 15v70M69 30v40M88 43v14"/></g>',
    'pdf': '<path d="M29 9h30l18 18v57q0 7-7 7H29q-7 0-7-7V16q0-7 7-7z"/><path fill="none" stroke="#fff" stroke-width="5.500" stroke-linecap="round" stroke-linejoin="round" d="M34 73c10-8 17-24 16-35-.5-6-7-5-6 1 2 14 12 24 23 24 7 0 6-7-1-7-11 0-23 6-32 17z"/>',
    'fonts': '<path fill="none" stroke="#000" stroke-width="13" stroke-linecap="round" stroke-linejoin="round" d="M10 82L33 20l23 62M19 61h28"/><path fill="none" stroke="#000" stroke-width="11" stroke-linecap="round" stroke-linejoin="round" d="M88 48v34M88 65a12.500 14 0 1 1-25 0 12.500 14 0 0 1 25 0z"/>',
    'disks': '<rect x="33" y="8" width="34" height="26" rx="5"/><rect x="40" y="17" width="7" height="8" rx="1.500" fill="#fff"/><rect x="53" y="17" width="7" height="8" rx="1.500" fill="#fff"/><path d="M31 37h38q7 0 7 7v39q0 9-9 9H33q-9 0-9-9V44q0-7 7-7z"/><circle cx="50" cy="73" r="6.500" fill="#fff"/>',
    'tasks': '<rect x="9" y="14" width="82" height="72" rx="12"/><path fill="none" stroke="#fff" stroke-width="7" stroke-linecap="round" stroke-linejoin="round" d="M20 53h13l8-21 14 39 9-18h16"/>',
    'help': '<circle cx="50" cy="50" r="41"/><path fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" d="M38 40a12.500 12.500 0 1 1 18 11c-4 2-6 4.500-6 9"/><circle cx="50" cy="73" r="5.500" fill="#fff"/>',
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
