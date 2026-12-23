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
import math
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
             "color": "5B1FBF", "icon": "", "order": "100", "focus": "0.5", "game": "", "image": None, "logo": None}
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
            if hit and hit.group(1).lower() in ("name", "category", "desc", "version", "color", "icon", "order", "focus", "game"):
                m[hit.group(1).lower()] = hit.group(2)
        if not m["game"]:
            m["game"] = m["category"].split()[0] if m["category"].split() else "Other"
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


UPD_PAD_X, UPD_PAD_Y = 18, 14
UPD_FRAMES = 8


def draw_update(img, box, new, phase=0.0):
    """The Update button. new=True: purple, glowing, says NEW VERSION; phase (0..1) is the point in the pulse."""
    x, y, w, h = box
    if new:
        strength = 0.5 - 0.5 * math.cos(phase * 2 * math.pi)
        glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        grow = (3 + 3 * strength) * K
        ImageDraw.Draw(glow).rounded_rectangle([x * K - grow, y * K - grow, (x + w) * K + grow, (y + h) * K + grow],
                                               radius=h / 2 * K + grow, fill=(214, 80, 255, int(120 + 135 * strength)))
        img.alpha_composite(glow.filter(ImageFilter.GaussianBlur((6 + 3 * strength) * K)))
        ys = np.linspace(0, 1, h * K, dtype=np.float32)[:, None, None]
        arr = np.array((218, 92, 255), np.float32) * (1 - ys) + np.array((150, 14, 226), np.float32) * ys
        tile = Image.fromarray(np.repeat(arr, w * K, axis=1).astype(np.uint8), "RGB")
        mask = Image.new("L", tile.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, tile.width - 1, tile.height - 1], radius=h / 2 * K, fill=255)
        img.paste(tile, (x * K, y * K), mask)
        rrect(img, box, h / 2, outline=(255, 255, 255, int(70 + 120 * strength)), width=1.4)
        text(img, x + w / 2, y + h / 2 + 0.5, "NEW VERSION", "ExtraBold", 12.5, WHITE, "mm", spacing=1.2)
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

def draw_arrow(img, box):
    """Round 'go' button on a game card."""
    x, y, w, h = box
    cx, cy, r = (x + w / 2) * K, (y + h / 2) * K, w / 2 * K
    mask = Image.new("L", (w * K, h * K), 0)
    ImageDraw.Draw(mask).ellipse([0, 0, w * K - 1, h * K - 1], fill=255)
    ys = np.linspace(0, 1, h * K, dtype=np.float32)[:, None, None]
    arr = np.array((214, 84, 255), np.float32) * (1 - ys) + np.array((140, 10, 222), np.float32) * ys
    img.paste(Image.fromarray(np.repeat(arr, w * K, axis=1).astype(np.uint8), "RGB"), (x * K, y * K), mask)
    t = r * 0.34
    draw_of(img).line([(cx - t * 0.5, cy - t), (cx + t * 0.6, cy), (cx - t * 0.5, cy + t)],
                      fill=WHITE + (255,), width=int(2.6 * K), joint="curve")


def draw_back(img, box):
    x, y, w, h = box
    rrect(img, box, h / 2, fill=(27, 20, 40, 255), outline=(96, 50, 142, 255), width=1.2)
    cx, cy, t = (x + 18) * K, (y + h / 2) * K, 4.5 * K
    draw_of(img).line([(cx + t * 0.5, cy - t), (cx - t * 0.6, cy), (cx + t * 0.5, cy + t)],
                      fill=(214, 190, 240, 255), width=int(2.2 * K), joint="curve")
    text(img, x + 32, y + h / 2 + 0.5, "All games", "SemiBold", 13, (214, 190, 240))


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-") or "x"


def page_size(count):
    cols = min(max(count, 1), MAX_COLS)
    w = max(MIN_WIN_W, PAD * 2 + cols * CARD_W + (cols - 1) * GAP)
    rows = (count + cols - 1) // cols
    h = CARDS_Y + rows * CARD_H + (rows - 1) * GAP + 28 + FOOT_H
    return w, h


def chrome(win_w, win_h, footer_left, version):
    """Background, top bar and footer shared by every page. Returns the canvas and the update button box."""
    img = new_canvas(win_w, win_h, BG)
    glow(img, win_w * 0.78, -60, 520, (130, 30, 220), 0.34)
    glow(img, 160, win_h + 40, 420, (90, 20, 170), 0.20)
    glow(img, win_w * 0.3, 120, 300, PURPLE, 0.06)
    dots = Image.new("RGBA", img.size, (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    rr = 1.3 * K
    for gy in range(TOPBAR_H + 14, win_h, 26):
        for gx in range(PAD // 2, win_w, 26):
            dd.ellipse([gx * K - rr, gy * K - rr, gx * K + rr, gy * K + rr], fill=(200, 150, 255, 22))
    img = Image.alpha_composite(img, dots)

    rrect(img, (0, 0, win_w, TOPBAR_H), 0, fill=PANEL + (225,))
    draw_of(img).line([(0, TOPBAR_H * K), (win_w * K, TOPBAR_H * K)], fill=(34, 28, 50, 255), width=K)
    ys = np.linspace(0, 1, 36 * K, dtype=np.float32)[:, None, None]
    arr = np.array((214, 80, 255), np.float32) * (1 - ys) + np.array((120, 20, 210), np.float32) * ys
    paste_round(img, Image.fromarray(np.repeat(arr, 36 * K, axis=1).astype(np.uint8), "RGB"), PAD, 18, 11)
    text(img, PAD + 18, 36.5, "W", "ExtraBold", 19, WHITE, "mm")
    text(img, PAD + 50, 36, "WRENCH", "ExtraBold", 16, WHITE, spacing=3.2)
    text(img, PAD + 50 + text_width("WRENCH", "ExtraBold", 16) + 3.2 * 6 + 10, 36, "MACROS", "Medium", 16, PURPLE, spacing=3.2)
    upd_box = (win_w - PAD - 176, 18, 176, 36)
    draw_update(img, upd_box, False)

    fy = win_h - FOOT_H
    draw_of(img).line([(0, fy * K), (win_w * K, fy * K)], fill=(34, 28, 50, 255), width=K)
    d = draw_of(img)
    d.ellipse([(PAD + 4 - 4) * K, (fy + FOOT_H / 2 - 4) * K, (PAD + 4 + 4) * K, (fy + FOOT_H / 2 + 4) * K], fill=GREEN + (255,))
    text(img, PAD + 18, fy + FOOT_H / 2, footer_left, "SemiBold", 12, WHITE)
    text(img, win_w - PAD, fy + FOOT_H / 2, f"Launcher v{version}", "Regular", 12, SUB, "rm")
    return img, upd_box


def poster(img, x, y, tile_art):
    """A tall card: shadow, art filling the whole card, dark fade at the bottom, thin outline."""
    shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x * K, (y + 8) * K, (x + CARD_W) * K, (y + CARD_H + 8) * K],
                                             radius=22 * K, fill=(0, 0, 0, 120))
    img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(14 * K)))
    tile = tile_art.resize((CARD_W * K, CARD_H * K)).convert("RGBA")
    ramp = np.clip((np.linspace(0, 1, CARD_H * K) - 0.30) / 0.36, 0, 1) ** 1.1
    fade = np.zeros((CARD_H * K, CARD_W * K, 4), dtype=np.uint8)
    fade[..., 0], fade[..., 1], fade[..., 2] = 9, 8, 14
    fade[..., 3] = (ramp[:, None] * 250).astype(np.uint8)
    tile = Image.alpha_composite(tile, Image.fromarray(fade, "RGBA"))
    paste_round(img, tile, x, y, 22)
    rrect(img, (x, y, CARD_W, CARD_H), 22, outline=CARD_LINE + (255,), width=1.4)
    return img


def card_positions(count, win_w, top):
    cols = min(count, MAX_COLS)
    out = []
    for i in range(count):
        col, row = i % cols, i // cols
        in_row = min(cols, count - row * cols)
        x = (win_w - (in_row * CARD_W + (in_row - 1) * GAP)) // 2 + col * (CARD_W + GAP)
        out.append((x, top + row * (CARD_H + GAP)))
    return out


def label_color(hex_color):
    base = hexrgb(hex_color)
    return mix(base, WHITE, 0.55) if sum(base) < 600 else base


def game_look(gname, ms):
    """Poster look for a game: macros/<slug>.game.png on a gradient in the color from macros/games.ini."""
    import configparser
    look = dict(ms[0])
    look["name"] = gname
    logo = MACRO_DIR / f"{slug(gname)}.game.png"
    if logo.exists():
        look["logo"] = str(logo)
        look["image"] = None
    cp = configparser.ConfigParser()
    cp.read(MACRO_DIR / "games.ini", encoding="utf-8")
    if cp.has_section(gname) and cp.has_option(gname, "color"):
        look["color"] = cp.get(gname, "color")
    return look


def build():
    macros = read_macros()
    if not macros:
        sys.exit("No macros found in " + str(MACRO_DIR))
    version = read_app_version()
    n = len(macros)

    games = {}
    for m in macros:
        games.setdefault(m["game"], []).append(m)
    game_list = sorted(games.items(), key=lambda kv: min(m["order"] for m in kv[1]))
    ng = len(game_list)

    sizes = [page_size(ng)] + [page_size(len(ms)) for _, ms in game_list]
    win_w = max(w for w, _ in sizes)
    win_h = max(h for _, h in sizes)
    footer = f"{ng} game" + ("" if ng == 1 else "s") + f"  |  {n} macro" + ("" if n == 1 else "s")

    OUT.mkdir(exist_ok=True)
    ini = []

    # ---- home page: one poster per game
    img, upd_box = chrome(win_w, win_h, footer, version)
    text(img, win_w / 2, 112, "Pick a game", "Bold", 30, WHITE, "mm")
    text(img, win_w / 2, 144, "Your macros are sorted by game. Choose one to see its macros.", "Regular", 13, SUB, "mm")
    game_cards = []
    for (gname, ms), (x, y) in zip(game_list, card_positions(ng, win_w, CARDS_Y)):
        lead = game_look(gname, ms)
        img = poster(img, x, y, art(lead, CARD_W, CARD_H, focus=0.34))
        text(img, x + 18, y + CARD_H - 156, f"{len(ms)} MACRO" + ("" if len(ms) == 1 else "S"), "Bold", 10,
             label_color(lead["color"]), spacing=1.3)
        tsize = 27
        while text_width(gname, "ExtraBold", tsize) > CARD_W - 36 and tsize > 14:
            tsize -= 1
        text(img, x + 18, y + CARD_H - 128, gname, "ExtraBold", tsize, WHITE)
        names = "  /  ".join(m["name"] for m in ms)
        for li, line in enumerate(wrap(names, "Regular", 12, CARD_W - 36, 3)):
            text(img, x + 18, y + CARD_H - 100 + li * 16, line, "Regular", 12, (178, 176, 192))
        draw_arrow(img, (x + CARD_W - 18 - 46, y + CARD_H - 18 - 46, 46, 46))
        game_cards.append((gname, (x, y, CARD_W, CARD_H)))
    to_out(img).save(OUT / "page_home.png")
    for gname, box in game_cards:
        state_picture(img, box, lambda c, b: None, OUT / f"game_{slug(gname)}.png")

    # ---- one page per game
    back_box = (PAD, 95, 128, 34)
    for gi, (gname, ms) in enumerate(game_list, 1):
        img, _ = chrome(win_w, win_h, footer, version)
        text(img, win_w / 2, 112, gname, "Bold", 30, WHITE, "mm")
        text(img, win_w / 2, 144, f"{len(ms)} macro" + ("" if len(ms) == 1 else "s")
             + "  |  open one, then use the keys it shows on screen", "Regular", 13, SUB, "mm")
        layout = []
        for m, (x, y) in zip(ms, card_positions(len(ms), win_w, CARDS_Y)):
            img = poster(img, x, y, art(m, CARD_W, CARD_H, focus=0.34))
            text(img, x + 18, y + CARD_H - 156, m["category"].upper(), "Bold", 10, label_color(m["color"]), spacing=1.3)
            tsize = 21
            while text_width(m["name"], "Bold", tsize) > CARD_W - 36 and tsize > 13:
                tsize -= 1
            text(img, x + 18, y + CARD_H - 132, m["name"], "Bold", tsize, WHITE)
            for li, line in enumerate(wrap(m["desc"], "Regular", 12, CARD_W - 36, 3)):
                text(img, x + 18, y + CARD_H - 106 + li * 16, line, "Regular", 12, (178, 176, 192))
            text(img, x + 18, y + CARD_H - 38, m["version"], "SemiBold", 12, SUB)
            layout.append((m, (x + CARD_W - 18 - 46, y + CARD_H - 18 - 46, 46, 46), (x + 16, y + 16, 82, 22)))

        base_img = img.copy()
        if gi == 1:
            state_picture(base_img, back_box, lambda c, b: draw_back(c, b), OUT / "back.png")
            ux, uy, uw, uh = upd_box
            upd_rect = (ux - UPD_PAD_X, uy - UPD_PAD_Y, uw + 2 * UPD_PAD_X, uh + 2 * UPD_PAD_Y)
            inner = (UPD_PAD_X, UPD_PAD_Y, uw, uh)
            state_picture(base_img, upd_rect, lambda c, b: draw_update(c, inner, False), OUT / "upd_idle.png")
            for fi in range(UPD_FRAMES):
                state_picture(base_img, upd_rect, lambda c, b, t=fi / UPD_FRAMES: draw_update(c, inner, True, t),
                              OUT / f"upd_new_{fi}.png")
        draw_back(img, back_box)

        ini.append(f"[game{gi}]\nname={gname}\nbg=page_game_{slug(gname)}.png\ncard_img=game_{slug(gname)}.png\n"
                   + "card=%d,%d,%d,%d\n" % game_cards[gi - 1][1] + "back=%d,%d,%d,%d\n" % back_box
                   + f"count={len(ms)}\n\n")
        for mi, (m, btn, pill) in enumerate(layout, 1):
            stem = slug(Path(m["file"]).stem)
            state_picture(base_img, pill, lambda c, b: draw_pill(c, b, False), OUT / f"pill_ready_{stem}.png")
            state_picture(base_img, pill, lambda c, b: draw_pill(c, b, True), OUT / f"pill_loaded_{stem}.png")
            state_picture(base_img, btn, lambda c, b: draw_play(c, b, True), OUT / f"btn_open_{stem}.png")
            state_picture(base_img, btn, lambda c, b: draw_play(c, b, False), OUT / f"btn_close_{stem}.png")
            draw_pill(img, pill, False)
            draw_play(img, btn, True)
            ini.append(f"[game{gi}_m{mi}]\nfile={m['file']}\n" + "btn=%d,%d,%d,%d\n" % btn + "pill=%d,%d,%d,%d\n" % pill
                       + f"btn_off=btn_open_{stem}.png\nbtn_on=btn_close_{stem}.png\n"
                       + f"pill_off=pill_ready_{stem}.png\npill_on=pill_loaded_{stem}.png\n\n")
        to_out(img).save(OUT / f"page_game_{slug(gname)}.png")

    import make_overlay
    make_overlay.build(OUT)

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

    head = f"[window]\nw={win_w}\nh={win_h}\ngames={ng}\n\n[home]\nbg=page_home.png\n\n"
    head += "[update]\nrect=%d,%d,%d,%d\nframes=%d\n\n" % (upd_rect + (UPD_FRAMES,))
    (OUT / "layout.ini").write_text(head + "".join(ini), encoding="ascii")
    print(f"ui written to {OUT}: window {win_w}x{win_h}, {ng} games, {n} macros, launcher v{version}")


if __name__ == "__main__":
    build()
