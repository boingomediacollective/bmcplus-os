#!/usr/bin/env python3
"""Makes every picture, startup frame and sound BMC+ OS ships.

Usage: build.py OUT_DIR    (needs Pillow, numpy and rsvg-convert)
"""
import math
import pathlib
import subprocess
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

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
    for f in (HERE / "icons").glob("*.svg"):
        svg(f, 160).save(icons / f"{f.stem}.png")
    art = folder("art")
    for f in (HERE / "art").glob("*.webp"):
        im = Image.open(f).convert("RGBA")
        im.thumbnail((900, 900), Image.LANCZOS)
        im.save(art / f"{f.stem}.png")
    logo = folder("logo")
    svg(HERE / "logo/bmc-plus.svg", 480).save(logo / "bmc-plus.png")
    dark = Image.new("RGBA", svg(HERE / "logo/bmc-plus.svg", 480).size, (11, 42, 110, 255))
    dark.putalpha(svg(HERE / "logo/bmc-plus.svg", 480).getchannel("A"))
    dark.save(logo / "bmc-plus-ink.png")
    platinum(760).save(logo / "platinum.png")
    fonts = folder("fonts")
    for f in (HERE / "fonts").iterdir():
        (fonts / f.name).write_bytes(f.read_bytes())


def startup_frames(width=475, frames=48):
    """Light sweeping across the platinum logo, and the loading circle under it."""
    ply = folder("plymouth")
    base = platinum(width)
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
        out = rgb * (1 - halo[..., None]) + np.array([140, 192, 255.]) * halo[..., None]
        out = out * (1 - core[..., None]) + 255 * core[..., None]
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
    d.rounded_rectangle((12, 12, s * 4 - 13, s * 4 - 13), (r - 3) * 4, fill=(223, 229, 239, 255))
    pill = pill.resize((s, s), Image.LANCZOS)
    c = 16
    cuts = {"nw": (0, 0, c, c), "n": (c, 0, s - c, c), "ne": (s - c, 0, s, c), "w": (0, c, c, s - c),
            "c": (c, c, s - c, s - c), "e": (s - c, c, s, s - c), "sw": (0, s - c, c, s),
            "s": (c, s - c, s - c, s), "se": (s - c, s - c, s, s)}
    for k, b in cuts.items():
        pill.crop(b).save(g / f"select_{k}.png")


RATE = 48000


def tone(freq, secs, attack, release, partials=((1, 1.),)):
    t = np.arange(int(secs * RATE)) / RATE
    x = sum(a * np.sin(2 * np.pi * freq * p * t) for p, a in partials)
    env = np.minimum(1, t / attack) * np.minimum(1, np.maximum(0, secs - t) / release)
    return x * env


def room(x, secs, wet, seed=1):
    rng = np.random.default_rng(seed)
    n = int(secs * RATE)
    tail = rng.normal(size=(2, n)) * np.exp(-np.arange(n) / RATE * 5 / secs)
    size = len(x) + n
    f = np.fft.rfft(x, size)
    out = []
    for ch in tail:
        y = np.fft.irfft(f * np.fft.rfft(ch, size), size)
        out.append(np.pad(x, (0, n)) + y / (np.abs(y).max() + 1e-9) * wet)
    return np.stack(out, 1)


def save(name, x, peak):
    x = x / np.abs(x).max() * peak
    fade = int(.02 * RATE)
    x[-fade:] *= np.linspace(1, 0, fade)[:, None]
    with wave.open(str(folder("sounds") / f"{name}.wav"), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def sounds():
    soft = ((1, 1), (2, .22), (3, .06))
    n = int(4.2 * RATE)
    mix = np.zeros(n)

    def add(x, at, gain):
        i = int(at * RATE)
        x = x[:n - i]
        mix[i:i + len(x)] += x * gain

    t = np.arange(int(2.2 * RATE)) / RATE                       # low bloom
    add(np.sin(2 * np.pi * np.cumsum(38 + 35 * np.exp(-t * 3)) / RATE) * np.exp(-t * 1.6) * np.minimum(1, t / .02), .55, 1.0)
    for i, f in enumerate((73.4, 110, 146.8, 220, 293.7, 370, 440)):   # D major, opening upward
        add(tone(f, 3.4 - i * .1, .55 + i * .09, 1.9, soft), .12 * i, .30 / (1 + i * .22))
    for at, f in ((.62, 1174.7), (.80, 1480), (1.02, 1760)):    # light catching the glass
        add(tone(f, 1.6, .012, 1.5) * np.exp(-np.arange(int(1.6 * RATE)) / RATE * 3), at, .10)
    save("startup", room(mix, 2.2, .35), .62)
    small = {"notify": ((0, 880, .5), (.09, 1318.5, .7)), "unlock": ((0, 587.3, .35), (.07, 880, .5)),
             "lock": ((0, 880, .3), (.07, 587.3, .5)), "error": ((0, 196, .28), (.11, 185, .34)),
             "open": ((0, 740, .22),), "trash": ((0, 330, .16), (.05, 247, .24))}
    for name, notes in small.items():
        n = int(1.1 * RATE)
        mix = np.zeros(n)
        for at, f, secs in notes:
            x = tone(f, secs, .006, secs * .9, soft) * np.exp(-np.arange(int(secs * RATE)) / RATE * 6)
            add(x, at, .6)
        save(name, room(mix[:int(.8 * RATE)], .5, .16), {"notify": .3, "error": .3}.get(name, .2))


if __name__ == "__main__":
    pictures()
    startup_frames()
    boot_screen()
    sounds()
    print("branding written to", OUT)
