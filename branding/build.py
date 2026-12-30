#!/usr/bin/env python3
"""Makes every picture, startup frame and sound bmcOS ships.

Usage: build.py OUT_DIR    (needs Pillow, numpy and rsvg-convert)
"""
import math
import pathlib
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = pathlib.Path(__file__).parent
OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "out")
# Order of the cells in the platinum icon sheet.
CELLS = "hub files res brave obs toolbox settings shared trash".split()
SHIPPED = "hub files toolbox settings shared trash".split()


def folder(name):
    p = OUT / name
    p.mkdir(parents=True, exist_ok=True)
    return p


def svg(src, width, height=None):
    cmd = ["rsvg-convert", "-w", str(width)] + (["-h", str(height)] if height else []) + [str(src)]
    from io import BytesIO
    return Image.open(BytesIO(subprocess.run(cmd, check=True, stdout=subprocess.PIPE).stdout)).convert("RGBA")


def gradient(size, stops):
    """Vertical gradient image from (position, (r, g, b)) stops."""
    w, h = size
    ys = np.linspace(0, 1, h)
    cols = np.stack([np.interp(ys, [s[0] for s in stops], [s[1][i] for s in stops]) for i in range(3)], 1)
    return Image.fromarray(np.repeat(cols[:, None, :], w, 1).astype("uint8"), "RGB")


def platinum(width):
    mark = svg(HERE / "logo/bmc-plus.svg", width).getchannel("A")
    metal = gradient(mark.size, [(0, (251, 252, 255)), (.38, (185, 194, 208)), (.52, (111, 122, 140)),
                                 (.6, (217, 223, 233)), (1, (134, 145, 163))])
    metal.putalpha(mark)
    return metal


def white(width):
    mark = svg(HERE / "logo/bmc-plus.svg", width).getchannel("A")
    out = Image.new("RGBA", mark.size, (255, 255, 255, 255))
    out.putalpha(mark)
    return out


def pictures():
    walls = folder("walls")
    for f in sorted((HERE / "walls").glob("*.webp")):
        name = f.stem.removeprefix("wall-")
        im = Image.open(f).convert("RGB")
        im.resize((1920, 1200), Image.LANCZOS).save(walls / f"{name}.jpg", quality=92, subsampling=0)
        im.resize((320, 200), Image.LANCZOS).save(walls / f"{name}-small.jpg", quality=88)
    icons = folder("icons")
    sheet = Image.open(HERE / "icons/icons-metal.webp").convert("RGBA")
    cell = sheet.width / len(CELLS)
    for i, name in enumerate(CELLS):
        if name in SHIPPED:
            box = (round(i * cell), 0, round((i + 1) * cell), sheet.height)
            sheet.crop(box).resize((192, 192), Image.LANCZOS).save(icons / f"{name}.png")
    for f in (HERE / "icons/metal").glob("*.webp"):
        Image.open(f).save(icons / f"{f.stem}.png")
    for f in (HERE / "icons").glob("*.svg"):
        svg(f, 160).save(icons / f"{f.stem}.png")
    for f in (HERE / "icons/apps").glob("*.webp"):
        Image.open(f).save(icons / f"{f.stem}.png")
    art = folder("art")
    for f in (HERE / "art").glob("plus-*.webp"):
        im = Image.open(f).convert("RGBA")
        im.thumbnail((900, 900), Image.LANCZOS)
        im.save(art / f"{f.stem}.png")
    Image.open(HERE / "art/welcome.webp").convert("RGB").save(art / "welcome.jpg", quality=92, subsampling=0)
    logo = folder("logo")
    svg(HERE / "logo/bmc-plus.svg", 480).save(logo / "bmc-plus.png")
    dark = Image.new("RGBA", svg(HERE / "logo/bmc-plus.svg", 480).size, (11, 42, 110, 255))
    dark.putalpha(svg(HERE / "logo/bmc-plus.svg", 480).getchannel("A"))
    dark.save(logo / "bmc-plus-ink.png")
    svg(HERE / "logo/bmc-plus-white.svg", 416).save(logo / "bmc-plus-white.png")
    platinum(760).save(logo / "platinum.png")
    fonts = folder("fonts")
    for f in (HERE / "fonts").iterdir():
        (fonts / f.name).write_bytes(f.read_bytes())


def startup_frames(width=475, frames=48):
    """Light sweeping across the white logo, and the loading circle under it."""
    ply = folder("plymouth")
    base = white(width)
    w, h = base.size
    alpha = base.getchannel("A")
    xs, ys = np.meshgrid(np.arange(w), np.arange(h))
    band = w * .3
    rgb = np.asarray(base.convert("RGB"), float)
    for n in range(frames):
        t = n / (frames - 1)
        t = t * t * (3 - 2 * t)
        pos = -band + t * (w + 2 * band + h * .35)
        d = np.abs(xs + (ys * .325) - pos) / band
        core = np.clip(1 - d * 3.4, 0, 1) ** 1.4
        halo = np.clip(1 - d, 0, 1) ** 2 * .75
        out = rgb * (1 - halo[..., None]) + np.array([214, 231, 255.]) * halo[..., None]
        out = out * (1 - core[..., None]) + np.array([150, 194, 255.]) * core[..., None]
        im = Image.fromarray(np.clip(out, 0, 255).astype("uint8"), "RGB")
        im.putalpha(alpha)
        im.save(ply / f"logo-{n:02d}.png", optimize=True)
    base.save(ply / "logo.png", optimize=True)
    size, ss = 58, 4
    for n in range(60):
        im = Image.new("RGBA", (size * ss,) * 2, (0, 0, 0, 0))
        dr = ImageDraw.Draw(im)
        m, lw = 3 * ss, round(3.1 * ss)
        box = (m, m, size * ss - m, size * ss - m)
        dr.ellipse(box, outline=(226, 233, 245, 41), width=lw)
        a = n * 6 - 90
        dr.arc(box, a, a + 94, fill=(230, 235, 244, 255), width=lw)
        r = (size * ss - 2 * m - lw) / 2
        for ang in (a, a + 94):
            x = size * ss / 2 + r * math.cos(math.radians(ang))
            y = size * ss / 2 + r * math.sin(math.radians(ang))
            dr.ellipse((x - lw / 2, y - lw / 2, x + lw / 2, y + lw / 2), fill=(230, 235, 244, 255))
        im.resize((size, size), Image.LANCZOS).save(ply / f"ring-{n:02d}.png", optimize=True)

    # Where the password goes on an installed laptop.
    w, h, k = 380, 54, 4
    im = Image.new("RGBA", (w * k, h * k), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle((2, 2, w * k - 3, h * k - 3), 13 * k, fill=(14, 20, 36, 255), outline=(142, 163, 201, 255), width=6)
    im.resize((w, h), Image.LANCZOS).save(ply / "field.png", optimize=True)
    im = Image.new("RGBA", (10 * k, 10 * k), (0, 0, 0, 0))
    ImageDraw.Draw(im).ellipse((0, 0, 10 * k - 1, 10 * k - 1), fill=(241, 244, 249, 255))
    im.resize((10, 10), Image.LANCZOS).save(ply / "dot.png", optimize=True)


# Every line on the start menus, by its --class. GRUB can't load our font while Secure Boot is on, so they are pictures.
START_LINES = {
    "run": "Run bmcOS from this USB", "install": "Install bmcOS on this laptop", "fresh": "Start fresh, without saving",
    "start": "Start bmcOS", "before": "Start the previous version", "recovery": "Recovery", "basic": "Start with basic graphics",
    "usb": "Start from a USB", "bios": "Laptop settings (BIOS)", "off": "Turn off",
}


def boot_screen():
    """Background and highlight pieces for the GRUB boot screen."""
    g = folder("grub")
    bg = Image.new("RGB", (1920, 1080), "black")
    plus = Image.open(HERE / "art/plus-crystal.webp").convert("RGBA").resize((1150, 1150), Image.LANCZOS)
    bg.paste(plus, (1010, 40), plus)
    mark = svg(HERE / "logo/bmc-plus.svg", 139)
    bg.paste(mark, (147, 160), mark)
    bg.save(g / "background.png")
    r, s = 14, 48
    pill = Image.new("RGBA", (s * 4, s * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(pill)
    d.rounded_rectangle((0, 0, s * 4 - 1, s * 4 - 1), r * 4, fill=(33, 104, 235, 255))
    d.rounded_rectangle((12, 12, s * 4 - 13, s * 4 - 13), (r - 3) * 4, fill=(16, 38, 84, 255))
    pill = pill.resize((s, s), Image.LANCZOS)
    c = 16
    cuts = {"nw": (0, 0, c, c), "n": (c, 0, s - c, c), "ne": (s - c, 0, s, c), "w": (0, c, c, s - c),
            "c": (c, c, s - c, s - c), "e": (s - c, c, s, s - c), "sw": (0, s - c, c, s),
            "s": (c, s - c, s - c, s), "se": (s - c, s - c, s, s)}
    for k, b in cuts.items():
        pill.crop(b).save(g / f"select_{k}.png")
        Image.new("RGBA", pill.crop(b).size).save(g / f"item_{k}.png")   # same size but clear, so every line sits alike
    icons = folder("grub/icons")
    font = ImageFont.truetype(str(HERE / "fonts/Geist-Medium.ttf"), 26)
    for name, words in START_LINES.items():
        line = Image.new("RGBA", (560, 48), (0, 0, 0, 0))
        ImageDraw.Draw(line).text((4, 24), words, font=font, fill=(241, 244, 249, 255), anchor="lm")
        line.save(icons / f"{name}.png", optimize=True)


def sounds():
    for f in (HERE / "sounds").glob("*.flac"):
        shutil.copy(f, folder("sounds"))


if __name__ == "__main__":
    pictures()
    startup_frames()
    boot_screen()
    sounds()
    print("branding written to", OUT)
