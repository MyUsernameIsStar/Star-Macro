#!/usr/bin/env python3
"""Draws the Wrench Macros launcher window as pictures.

Reads the card text from the `; @key: value` comment lines at the top of every script in macros/,
and AppVersion from WrenchLauncher.ahk. Writes everything into ui/:
  ui.png                       the whole window, drawn at 2x for sharp text
  btn_open.png / btn_close.png     card buttons
  hero_open.png / hero_close.png   featured-card buttons
  upd_idle.png / upd_new.png       sidebar update button
  pill_ready_N.png / pill_loaded_N.png   status pill on the art of macro N
  wrench.ico                   exe icon
  layout.ini                   window size and where each clickable picture goes (1x units)
Needs Pillow and numpy.
"""
import os
import random
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
MACRO_DIR = ROOT / "macros"
OUT = ROOT / "ui"
FONT_DIR = Path(__file__).resolve().parent / "fonts"

K = 4          # drawing scale; everything is drawn at 4x and shrunk to 2x for smooth edges
OUT_SCALE = 2  # scale of the saved pictures; the launcher shows them at 1x size
CARD_W = 230
MIN_WIN_W = 760
PAD = 40
GAP = 20
MAX_COLS = 4
CARD_H = 400
TOPBAR_H = 72
CARDS_Y = 176
FOOT_H = 44

BG = (10, 10, 15)
PANEL = (13, 13, 19)
CARD = (20, 20, 29)
CARD_LINE = (44, 36, 64)
WHITE = (255, 255, 255)
SUB = (138, 138, 153)
PURPLE = (191, 0, 255)
PURPLE_DIM = (123, 31, 214)
GREEN = (51, 255, 102)


# ---- reading the macros -----------------------------------------------------------------------

def read_macros():
    macros = []
    for path in sorted(MACRO_DIR.glob("*.ahk")):
        m = {"file": path.name, "name": path.stem, "category": "Macro", "desc": "", "version": "",
             "color": "5B1FBF", "icon": "", "order": "100", "focus": "0.5", "image": None, "logo": None}
        logo = MACRO_DIR / f"{path.stem}.logo.png"
        if logo.exists():
            m["logo"] = logo
        for ext in ("png", "jpg", "jpeg"):
            cand = MACRO_DIR / f"{path.stem}.{ext}"
            if cand.exists():
                m["image"] = cand
                break
        lines = path.read_text(encoding="utf-8-sig").splitlines()[:25]
        for line in lines:
            hit = re.match(r"(?i)^;\s*@(\w+)\s*:\s*(.+?)\s*$", line)
            if hit and hit.group(1).lower() in ("name", "category", "desc", "version", "color", "icon", "order", "focus"):
                m[hit.group(1).lower()] = hit.group(2)
        if not re.fullmatch(r"(?i)[0-9a-f]{6}", m["color"]):
            m["color"] = "5B1FBF"
        m["order"] = int(m["order"]) if m["order"].lstrip("-").isdigit() else 100
        try:
            m["focus"] = min(1.0, max(0.0, float(m["focus"])))
        except ValueError:
            m["focus"] = 0.5
        macros.append(m)
    macros.sort(key=lambda m: (m["order"], m["name"].lower()))
    return macros


def read_app_version():
    text = (ROOT / "WrenchLauncher.ahk").read_text(encoding="utf-8-sig")
    hit = re.search(r'(?m)^AppVersion\s*:=\s*"([^"]+)"', text)
    return hit.group(1) if hit else "?"


# ---- drawing helpers (all coordinates are 1x units, scaled by K inside) -----------------------

_fonts = {}


def font(weight, size):
    key = (weight, size)
    if key not in _fonts:
        _fonts[key] = ImageFont.truetype(str(FONT_DIR / f"Inter-{weight}.otf"), int(round(size * K)))
    return _fonts[key]


def hexrgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def new_canvas(w, h, color):
    return Image.new("RGBA", (w * K, h * K), color + (255,))


def draw_of(img):
    return ImageDraw.Draw(img, "RGBA")


def rrect(img, box, radius, fill=None, outline=None, width=1):
    x, y, w, h = box
    draw_of(img).rounded_rectangle(
        [x * K, y * K, (x + w) * K - 1, (y + h) * K - 1], radius=radius * K,
        fill=fill, outline=outline, width=int(width * K))


def glow(img, cx, cy, r, color, strength):
    """Soft round light centered at cx, cy (1x units) that fades out at radius r."""
    bx0, by0 = int(max(0, cx - r)), int(max(0, cy - r))
    bx1, by1 = int(min(img.width // K, cx + r)) + 1, int(min(img.height // K, cy + r)) + 1
    bx1, by1 = min(bx1, img.width // K), min(by1, img.height // K)
    if bx1 <= bx0 or by1 <= by0:
        return
    xs, ys = np.meshgrid(np.arange(bx0, bx1), np.arange(by0, by1))
    d = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2) / r
    a = np.clip(1 - d, 0, 1) ** 2 * strength
    layer = np.zeros(a.shape + (4,), dtype=np.uint8)
    layer[..., 0], layer[..., 1], layer[..., 2] = color
    layer[..., 3] = (a * 255).astype(np.uint8)
    tile = Image.fromarray(layer, "RGBA").resize(((bx1 - bx0) * K, (by1 - by0) * K), Image.BICUBIC)
    region = img.crop((bx0 * K, by0 * K, bx1 * K, by1 * K))
    img.paste(Image.alpha_composite(region, tile), (bx0 * K, by0 * K))


def text(img, x, y, s, weight, size, fill, anchor="lm", spacing=0.0):
    f = font(weight, size)
    d = draw_of(img)
    if spacing == 0:
        d.text((x * K, y * K), s, font=f, fill=fill, anchor=anchor)
        return
    width = sum(f.getlength(c) for c in s) + spacing * K * (len(s) - 1)
    cx = x * K
    if anchor[0] == "m":
        cx -= width / 2
    elif anchor[0] == "r":
        cx -= width
    for c in s:
        d.text((cx, y * K), c, font=f, fill=fill, anchor="l" + anchor[1])
        cx += f.getlength(c) + spacing * K


def text_width(s, weight, size):
    return font(weight, size).getlength(s) / K


def wrap(s, weight, size, max_w, max_lines):
    f = font(weight, size)
    limit = max_w * K
    words, lines, cur = s.split(), [], ""
    for w in words:
        trial = (cur + " " + w).strip()
        if f.getlength(trial) <= limit or not cur:
            cur = trial
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    if len(lines) > max_lines:
        lines = lines[:max_lines]
        last = lines[-1]
        while last and f.getlength(last + "...") > limit:
            last = last[:-1].rstrip()
        lines[-1] = last + "..."
    return lines


def paste_round(img, tile, x, y, radius):
    mask = Image.new("L", tile.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, tile.width - 1, tile.height - 1], radius=radius * K, fill=255)
    img.paste(tile.convert("RGB"), (x * K, y * K), mask)


# ---- art for a macro --------------------------------------------------------------------------

def art(m, w, h, focus=0.53):
    """Banner picture for a macro: its own picture if there is one, otherwise drawn from its color and icon."""
    W, H = w * K, h * K
    if m["image"]:
        src = Image.open(m["image"]).convert("RGB")
        scale = max(W / src.width, H / src.height)
        src = src.resize((int(src.width * scale) + 1, int(src.height * scale) + 1), Image.LANCZOS)
        left, top = int((src.width - W) * m["focus"]), (src.height - H) // 2
        return src.crop((left, top, left + W, top + H)).convert("RGBA")

    base = hexrgb(m["color"])
    dark = mix(base, (0, 0, 0), 0.62)
    light = mix(base, WHITE, 0.28)
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    t = np.clip((xs / W * 0.55 + (1 - ys / H) * 0.65), 0, 1)[..., None]
    arr = np.array(dark, np.float32) * (1 - t) + np.array(base, np.float32) * t
    img = Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")

    d = draw_of(img)
    rng = random.Random(m["name"])
    for i, rr in enumerate((0.55, 0.85, 1.2)):
        cx, cy, r = W * 0.82, H * 0.12, H * rr
        d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=light + (46 - i * 12,), width=max(2, K))
    cx, cy = W * 0.5, H * focus
    light_layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(light_layer)
    rad = H * 0.62
    ld.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=light + (95,))
    light_layer = light_layer.filter(ImageFilter.GaussianBlur(H * 0.22))
    img = Image.alpha_composite(img, light_layer)

    if m["logo"]:
        logo = Image.open(m["logo"]).convert("RGBA")
        lh = int(min(W, H) * 0.66)
        logo = logo.resize((max(1, int(logo.width * lh / logo.height)), lh), Image.LANCZOS)
        lx, ly = (W - logo.width) // 2, int(H * focus - logo.height / 2)
        shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        shadow.paste((0, 0, 0, 170), (lx, ly + int(min(w, h) * 0.03 * K)), logo.split()[3])
        img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(min(w, h) * 0.05 * K)))
        top = Image.new("RGBA", img.size, (0, 0, 0, 0))
        top.paste(logo, (lx, ly))
        img = Image.alpha_composite(img, top)
        return add_sparkles(img, rng, W, H)

    glyph = m["icon"] or m["name"][:1].upper()
    size = min(w, h) * 0.5
    f = ImageFont.truetype(str(FONT_DIR / "Inter-ExtraBold.otf"), int(size * K))
    while f.getlength(glyph) > W * 0.72 and size > 12:
        size *= 0.92
        f = ImageFont.truetype(str(FONT_DIR / "Inter-ExtraBold.otf"), int(size * K))
    shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).text((W / 2, H * focus + h * 0.01 * K), glyph, font=f, fill=(0, 0, 0, 150), anchor="mm")
    shadow = shadow.filter(ImageFilter.GaussianBlur(min(w, h) * 0.04 * K))
    img = Image.alpha_composite(img, shadow)
    ImageDraw.Draw(img).text((W / 2, H * focus), glyph, font=f, fill=WHITE + (255,), anchor="mm")

    return add_sparkles(img, rng, W, H)


def add_sparkles(img, rng, W, H):
    d = ImageDraw.Draw(img, "RGBA")
    placed, spots, tries = 0, [], 0
    while placed < 9 and tries < 400:
        tries += 1
        sx, sy, sr = rng.uniform(0.05, 0.95) * W, rng.uniform(0.08, 0.92) * H, rng.uniform(1.2, 3.4) * K
        if 0.22 * W < sx < 0.78 * W and 0.2 * H < sy < 0.85 * H:
            continue  # keep the middle clear for the icon
        if sx < 0.45 * W and sy < 0.34 * H:
            continue  # the status pill sits here
        if any((sx - ox) ** 2 + (sy - oy) ** 2 < (16 * K) ** 2 for ox, oy in spots):
            continue
        spots.append((sx, sy))
        placed += 1
        al = rng.randint(70, 170)
        d.polygon([(sx, sy - sr * 2), (sx + sr * 0.5, sy - sr * 0.5), (sx + sr * 2, sy), (sx + sr * 0.5, sy + sr * 0.5),
                   (sx, sy + sr * 2), (sx - sr * 0.5, sy + sr * 0.5), (sx - sr * 2, sy), (sx - sr * 0.5, sy - sr * 0.5)],
                  fill=(255, 255, 255, al))
    return img


# ---- the pieces that change state -------------------------------------------------------------

def draw_play(img, box, active):
    """Round button on a card: a play triangle to open, a stop square (ring) to close."""
    x, y, w, h = box
    cx, cy, r = (x + w / 2) * K, (y + h / 2) * K, w / 2 * K
    mask = Image.new("L", (w * K, h * K), 0)
    ImageDraw.Draw(mask).ellipse([0, 0, w * K - 1, h * K - 1], fill=255)
    if active:
        ys = np.linspace(0, 1, h * K, dtype=np.float32)[:, None, None]
        arr = np.array((214, 84, 255), np.float32) * (1 - ys) + np.array((140, 10, 222), np.float32) * ys
        tile = Image.fromarray(np.repeat(arr, w * K, axis=1).astype(np.uint8), "RGB")
        img.paste(tile, (x * K, y * K), mask)
        d = draw_of(img)
        t = r * 0.42
        d.polygon([(cx - t * 0.62, cy - t), (cx - t * 0.62, cy + t), (cx + t * 1.05, cy)], fill=WHITE + (255,))
    else:
        d = draw_of(img)
        d.ellipse([cx - r, cy - r, cx + r - 1, cy + r - 1], fill=(26, 22, 38, 255), outline=(190, 90, 255, 255), width=int(2.2 * K))
        t = r * 0.34
        d.rounded_rectangle([cx - t, cy - t, cx + t, cy + t], radius=t * 0.22, fill=WHITE + (255,))


def draw_update(img, box, new):
    x, y, w, h = box
    if new:
        ys = np.linspace(0, 1, h * K, dtype=np.float32)[:, None, None]
        arr = np.array((206, 70, 255), np.float32) * (1 - ys) + np.array((150, 14, 226), np.float32) * ys
        tile = Image.fromarray(np.repeat(arr, w * K, axis=1).astype(np.uint8), "RGB")
        mask = Image.new("L", tile.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, tile.width - 1, tile.height - 1], radius=h / 2 * K, fill=255)
        img.paste(tile, (x * K, y * K), mask)
        text(img, x + w / 2, y + h / 2 + 0.5, "Update available", "Bold", 13, WHITE, "mm")
    else:
        rrect(img, box, h / 2, fill=(27, 20, 40, 255), outline=(96, 50, 142, 255), width=1.2)
        text(img, x + w / 2, y + h / 2 + 0.5, "Update launcher", "SemiBold", 13, (214, 190, 240), "mm")


def draw_pill(img, box, loaded):
    x, y, w, h = box
    rrect(img, box, h / 2, fill=(8, 8, 12, 205))
    dot = GREEN if loaded else SUB
    d = draw_of(img)
    r = 3.6 * K
    cx, cy = (x + 12) * K, (y + h / 2) * K
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=dot + (255,))
    text(img, x + 22, y + h / 2 + 0.5, "LOADED" if loaded else "READY", "Bold", 10, dot, "lm", spacing=0.9)


def to_out(img_k):
    return img_k.convert("RGB").resize((img_k.width * OUT_SCALE // K, img_k.height * OUT_SCALE // K), Image.LANCZOS)


def state_picture(base, box, drawer, path):
    """Cut the spot out of the finished window, draw one state on it, save. Edges match what is behind them."""
    x, y, w, h = box
    crop = base.crop((x * K, y * K, (x + w) * K, (y + h) * K))
    drawer(crop, (0, 0, w, h))
    to_out(crop).save(path)


# ---- the window -------------------------------------------------------------------------------

def build():
    macros = read_macros()
    if not macros:
        sys.exit("No macros found in " + str(MACRO_DIR))
    version = read_app_version()
    n = len(macros)
    card_w = CARD_W
    cols = min(n, MAX_COLS)
    WIN_W = max(MIN_WIN_W, PAD * 2 + cols * card_w + (cols - 1) * GAP)
    rows = (n + cols - 1) // cols
    win_h = CARDS_Y + rows * CARD_H + (rows - 1) * GAP + 28 + FOOT_H

    OUT.mkdir(exist_ok=True)
    img = new_canvas(WIN_W, win_h, BG)

    # workshop pegboard: faint dots, with soft purple light from the top and the bottom left
    glow(img, WIN_W * 0.78, -60, 520, (130, 30, 220), 0.34)
    glow(img, 160, win_h + 40, 420, (90, 20, 170), 0.20)
    glow(img, WIN_W * 0.3, 120, 300, PURPLE, 0.06)
    dots = Image.new("RGBA", img.size, (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    rr = 1.3 * K
    for gy in range(TOPBAR_H + 14, win_h, 26):
        for gx in range(PAD // 2, WIN_W, 26):
            dd.ellipse([gx * K - rr, gy * K - rr, gx * K + rr, gy * K + rr], fill=(200, 150, 255, 22))
    img = Image.alpha_composite(img, dots)

    # top bar
    rrect(img, (0, 0, WIN_W, TOPBAR_H), 0, fill=PANEL + (225,))
    draw_of(img).line([(0, TOPBAR_H * K), (WIN_W * K, TOPBAR_H * K)], fill=(34, 28, 50, 255), width=K)
    ys = np.linspace(0, 1, 36 * K, dtype=np.float32)[:, None, None]
    arr = np.array((214, 80, 255), np.float32) * (1 - ys) + np.array((120, 20, 210), np.float32) * ys
    paste_round(img, Image.fromarray(np.repeat(arr, 36 * K, axis=1).astype(np.uint8), "RGB"), PAD, 18, 11)
    text(img, PAD + 18, 36.5, "W", "ExtraBold", 19, WHITE, "mm")
    text(img, PAD + 50, 36, "WRENCH", "ExtraBold", 16, WHITE, spacing=3.2)
    text(img, PAD + 50 + text_width("WRENCH", "ExtraBold", 16) + 3.2 * 6 + 10, 36, "MACROS", "Medium", 16, PURPLE, spacing=3.2)
    upd_box = (WIN_W - PAD - 176, 18, 176, 36)
    draw_update(img, upd_box, False)

    text(img, WIN_W / 2, 112, "Your bench", "Bold", 30, WHITE, "mm")
    text(img, WIN_W / 2, 144, "Open a macro, then use the start and stop keys it shows on screen.", "Regular", 13, SUB, "mm")

    # footer
    fy = win_h - FOOT_H
    draw_of(img).line([(0, fy * K), (WIN_W * K, fy * K)], fill=(34, 28, 50, 255), width=K)
    d = draw_of(img)
    d.ellipse([(PAD + 4 - 4) * K, (fy + FOOT_H / 2 - 4) * K, (PAD + 4 + 4) * K, (fy + FOOT_H / 2 + 4) * K], fill=GREEN + (255,))
    text(img, PAD + 18, fy + FOOT_H / 2, f"{n} macro" + ("" if n == 1 else "s") + " on the bench", "SemiBold", 12, WHITE)
    text(img, WIN_W - PAD, fy + FOOT_H / 2, f"Launcher v{version}", "Regular", 12, SUB, "rm")

    # poster cards: the art fills the whole card, the text sits on a dark fade at the bottom
    layout = []
    for i, m in enumerate(macros):
        col, row = i % cols, i // cols
        in_row = min(cols, n - row * cols)
        x = (WIN_W - (in_row * card_w + (in_row - 1) * GAP)) // 2 + col * (card_w + GAP)
        y = CARDS_Y + row * (CARD_H + GAP)
        shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle([x * K, (y + 8) * K, (x + card_w) * K, (y + CARD_H + 8) * K], radius=22 * K, fill=(0, 0, 0, 120))
        img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(14 * K)))
        tile = art(m, card_w, CARD_H, focus=0.34).resize((card_w * K, CARD_H * K)).convert("RGBA")
        ramp = np.clip((np.linspace(0, 1, CARD_H * K) - 0.30) / 0.36, 0, 1) ** 1.1
        fade = np.zeros((CARD_H * K, card_w * K, 4), dtype=np.uint8)
        fade[..., 0], fade[..., 1], fade[..., 2] = 9, 8, 14
        fade[..., 3] = (ramp[:, None] * 250).astype(np.uint8)
        tile = Image.alpha_composite(tile, Image.fromarray(fade, "RGBA"))
        paste_round(img, tile, x, y, 22)
        rrect(img, (x, y, card_w, CARD_H), 22, outline=CARD_LINE + (255,), width=1.4)

        base = hexrgb(m["color"])
        label_color = mix(base, WHITE, 0.55) if sum(base) < 600 else base
        text(img, x + 18, y + CARD_H - 156, m["category"].upper(), "Bold", 10, label_color, spacing=1.3)
        tsize = 21
        while text_width(m["name"], "Bold", tsize) > card_w - 36 and tsize > 13:
            tsize -= 1
        text(img, x + 18, y + CARD_H - 132, m["name"], "Bold", tsize, WHITE)
        for li, line in enumerate(wrap(m["desc"], "Regular", 12, card_w - 36, 3)):
            text(img, x + 18, y + CARD_H - 106 + li * 16, line, "Regular", 12, (178, 176, 192))
        text(img, x + 18, y + CARD_H - 38, m["version"], "SemiBold", 12, SUB)
        layout.append({"file": m["file"], "btn": (x + card_w - 18 - 46, y + CARD_H - 18 - 46, 46, 46),
                       "pill": (x + 16, y + 16, 82, 22)})

    # every changing spot is cut from the window as it is now, then the default state is drawn onto it
    base_img = img.copy()
    for i, item in enumerate(layout, 1):
        state_picture(base_img, item["pill"], lambda c, b: draw_pill(c, b, False), OUT / f"pill_ready_{i}.png")
        state_picture(base_img, item["pill"], lambda c, b: draw_pill(c, b, True), OUT / f"pill_loaded_{i}.png")
        state_picture(base_img, item["btn"], lambda c, b: draw_play(c, b, True), OUT / f"btn_open_{i}.png")
        state_picture(base_img, item["btn"], lambda c, b: draw_play(c, b, False), OUT / f"btn_close_{i}.png")
        draw_pill(img, item["pill"], False)
        draw_play(img, item["btn"], True)
    state_picture(base_img, upd_box, lambda c, b: draw_update(c, b, False), OUT / "upd_idle.png")
    state_picture(base_img, upd_box, lambda c, b: draw_update(c, b, True), OUT / "upd_new.png")
    draw_update(img, upd_box, False)
    to_out(img).save(OUT / "ui.png")

    # exe icon
    icon = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    ys = np.linspace(0, 1, 1024, dtype=np.float32)[:, None, None]
    arr = np.array((214, 80, 255), np.float32) * (1 - ys) + np.array((110, 14, 200), np.float32) * ys
    grad = Image.fromarray(np.repeat(arr, 1024, axis=1).astype(np.uint8), "RGB")
    mask = Image.new("L", (1024, 1024), 0)
    ImageDraw.Draw(mask).rounded_rectangle([40, 40, 983, 983], radius=230, fill=255)
    icon.paste(grad, (0, 0), mask)
    f = ImageFont.truetype(str(FONT_DIR / "Inter-ExtraBold.otf"), 660)
    ImageDraw.Draw(icon).text((512, 530), "W", font=f, fill=WHITE + (255,), anchor="mm")
    icon.save(OUT / "wrench.ico", sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)])

    # where things go, in 1x units
    with open(OUT / "layout.ini", "w", encoding="ascii") as f:
        f.write(f"[window]\nw={WIN_W}\nh={win_h}\ncount={n}\n\n")
        f.write("[update]\nrect=%d,%d,%d,%d\n\n" % upd_box)
        for i, item in enumerate(layout, 1):
            f.write(f"[macro{i}]\nfile={item['file']}\n")
            f.write("btn=%d,%d,%d,%d\n" % item["btn"])
            f.write("pill=%d,%d,%d,%d\n\n" % item["pill"])
    print(f"ui written to {OUT}: window {WIN_W}x{win_h}, {n} macros, launcher v{version}")


if __name__ == "__main__":
    build()
