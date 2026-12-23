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
WIN_W = 1100
SIDEBAR = 220
PAD = 36
GAP = 16
CARD_H = 270
HERO_Y, HERO_H = 140, 214
GRID_Y = 410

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
             "color": "5B1FBF", "icon": "", "order": "100", "image": None, "logo": None}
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
            if hit and hit.group(1).lower() in ("name", "category", "desc", "version", "color", "icon", "order"):
                m[hit.group(1).lower()] = hit.group(2)
        if not re.fullmatch(r"(?i)[0-9a-f]{6}", m["color"]):
            m["color"] = "5B1FBF"
        m["order"] = int(m["order"]) if m["order"].lstrip("-").isdigit() else 100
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

def art(m, w, h):
    """Banner picture for a macro: its own picture if there is one, otherwise drawn from its color and icon."""
    W, H = w * K, h * K
    if m["image"]:
        src = Image.open(m["image"]).convert("RGB")
        scale = max(W / src.width, H / src.height)
        src = src.resize((int(src.width * scale) + 1, int(src.height * scale) + 1), Image.LANCZOS)
        left, top = (src.width - W) // 2, (src.height - H) // 2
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
    cx, cy = W * 0.5, H * 0.52
    light_layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(light_layer)
    rad = H * 0.62
    ld.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=light + (95,))
    light_layer = light_layer.filter(ImageFilter.GaussianBlur(H * 0.22))
    img = Image.alpha_composite(img, light_layer)

    if m["logo"]:
        logo = Image.open(m["logo"]).convert("RGBA")
        lh = int(H * 0.74)
        logo = logo.resize((max(1, int(logo.width * lh / logo.height)), lh), Image.LANCZOS)
        lx, ly = (W - logo.width) // 2, (H - logo.height) // 2
        shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
        shadow.paste((0, 0, 0, 170), (lx, ly + int(h * 0.04 * K)), logo.split()[3])
        img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(h * 0.06 * K)))
        top = Image.new("RGBA", img.size, (0, 0, 0, 0))
        top.paste(logo, (lx, ly))
        img = Image.alpha_composite(img, top)
        return add_sparkles(img, rng, W, H)

    glyph = m["icon"] or m["name"][:1].upper()
    size = h * 0.5
    f = ImageFont.truetype(str(FONT_DIR / "Inter-ExtraBold.otf"), int(size * K))
    while f.getlength(glyph) > W * 0.72 and size > 12:
        size *= 0.92
        f = ImageFont.truetype(str(FONT_DIR / "Inter-ExtraBold.otf"), int(size * K))
    shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).text((W / 2, H * 0.53 + h * 0.03 * K), glyph, font=f, fill=(0, 0, 0, 150), anchor="mm")
    shadow = shadow.filter(ImageFilter.GaussianBlur(h * 0.05 * K))
    img = Image.alpha_composite(img, shadow)
    ImageDraw.Draw(img).text((W / 2, H * 0.53), glyph, font=f, fill=WHITE + (255,), anchor="mm")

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

def draw_button(img, box, label, active):
    x, y, w, h = box
    if active:
        top, bot = (206, 70, 255), (150, 14, 226)
        ys = np.linspace(0, 1, h * K, dtype=np.float32)[:, None, None]
        arr = np.array(top, np.float32) * (1 - ys) + np.array(bot, np.float32) * ys
        arr = np.repeat(arr, w * K, axis=1)
        tile = Image.fromarray(arr.astype(np.uint8), "RGB")
        paste_round(img, tile, x, y, 10)
        text(img, x + w / 2, y + h / 2 + 0.5, label, "Bold", 14, WHITE, "mm")
    else:
        rrect(img, box, 10, fill=(36, 32, 50, 255), outline=(98, 66, 142, 255), width=1.2)
        text(img, x + w / 2, y + h / 2 + 0.5, label, "SemiBold", 14, (222, 210, 240), "mm")


def draw_update(img, box, new):
    x, y, w, h = box
    if new:
        draw_button(img, box, "Update available", True)
    else:
        rrect(img, box, 10, fill=(27, 20, 40, 255), outline=(86, 44, 128, 255), width=1.2)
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


def save_crop(img_k, box, path):
    x, y, w, h = box
    crop = img_k.crop((x * K, y * K, (x + w) * K, (y + h) * K))
    to_out(crop).save(path, optimize=False)


# ---- the window -------------------------------------------------------------------------------

def build():
    macros = read_macros()
    if not macros:
        sys.exit("No macros found in " + str(MACRO_DIR))
    version = read_app_version()
    n = len(macros)
    cols = 3
    content_w = WIN_W - SIDEBAR - PAD * 2
    card_w = (content_w - GAP * (cols - 1)) // cols
    rows = (n + cols - 1) // cols
    win_h = max(700, GRID_Y + rows * CARD_H + (rows - 1) * GAP + 28)
    gx0 = SIDEBAR + PAD

    OUT.mkdir(exist_ok=True)
    img = new_canvas(WIN_W, win_h, BG)

    # background light, a faint web in the top right corner
    glow(img, WIN_W - 120, -30, 560, (130, 30, 220), 0.40)
    glow(img, WIN_W - 430, 40, 280, PURPLE, 0.10)
    glow(img, 300, win_h + 60, 460, (90, 20, 170), 0.22)
    web = Image.new("RGBA", img.size, (0, 0, 0, 0))
    wd = ImageDraw.Draw(web)
    ox, oy = (WIN_W - 60) * K, -40 * K
    for i in range(11):
        ang = np.radians(100 + i * 8.5)
        wd.line([(ox, oy), (ox + np.cos(ang) * 900 * K, oy + np.sin(ang) * 900 * K)], fill=(190, 80, 255, 26), width=K)
    for rr in (120, 210, 300, 400, 510):
        wd.arc([ox - rr * K, oy - rr * K, ox + rr * K, oy + rr * K], 95, 195, fill=(190, 80, 255, 24), width=K)
    img = Image.alpha_composite(img, web)

    # sidebar
    rrect(img, (0, 0, SIDEBAR, win_h), 0, fill=PANEL + (238,))
    draw_of(img).line([(SIDEBAR * K, 0), (SIDEBAR * K, win_h * K)], fill=(32, 28, 46, 255), width=K)
    badge = Image.new("RGB", (36 * K, 36 * K), PURPLE_DIM)
    ys = np.linspace(0, 1, 36 * K, dtype=np.float32)[:, None, None]
    arr = np.array((214, 80, 255), np.float32) * (1 - ys) + np.array((120, 20, 210), np.float32) * ys
    badge = Image.fromarray(np.repeat(arr, 36 * K, axis=1).astype(np.uint8), "RGB")
    paste_round(img, badge, 20, 18, 10)
    text(img, 38, 36.5, "W", "ExtraBold", 19, WHITE, "mm")
    text(img, 66, 36, "Wrench Macros", "Bold", 15, WHITE)
    text(img, 24, 88, "LIBRARY", "Bold", 10, SUB, spacing=1.3)
    rrect(img, (14, 106, SIDEBAR - 28, 42), 11, fill=(28, 20, 42, 255), outline=(92, 46, 136, 255), width=1.2)
    d = draw_of(img)
    d.ellipse([(30 - 4) * K, (127 - 4) * K, (30 + 4) * K, (127 + 4) * K], fill=PURPLE + (255,))
    text(img, 46, 127, "Home", "SemiBold", 14, WHITE)

    upd_box = (14, win_h - 128, SIDEBAR - 28, 40)
    draw_update(img, upd_box, False)
    draw_of(img).line([(14 * K, (win_h - 70) * K), ((SIDEBAR - 14) * K, (win_h - 70) * K)], fill=(32, 28, 46, 255), width=K)
    d = draw_of(img)
    d.ellipse([(26 - 4) * K, (win_h - 44 - 4) * K, (26 + 4) * K, (win_h - 44 + 4) * K], fill=GREEN + (255,))
    text(img, 40, win_h - 44, f"{n} macro" + ("" if n == 1 else "s"), "SemiBold", 12, WHITE)
    text(img, 40, win_h - 26, f"Launcher v{version}", "Regular", 11, SUB)

    # header
    text(img, gx0, 44, "DISCOVER", "Bold", 10, PURPLE, spacing=1.4)
    text(img, gx0, 76, "Macro Library", "Bold", 34, WHITE)
    text(img, gx0, 112, "Your macros, ready to open. Each one keeps its own hotkeys.", "Regular", 13, SUB)

    # featured card
    feat = macros[0]
    hero_box = (gx0, HERO_Y, content_w, HERO_H)
    rrect(img, hero_box, 20, fill=CARD + (255,), outline=CARD_LINE + (255,), width=1.2)
    glow(img, gx0 + content_w - 140, HERO_Y + HERO_H / 2, 300, mix(hexrgb(feat["color"]), PURPLE, 0.5), 0.30)
    rrect(img, hero_box, 20, outline=CARD_LINE + (255,), width=1.2)
    tx = gx0 + 32
    text(img, tx, HERO_Y + 30, "FEATURED MACRO", "Bold", 10, PURPLE, spacing=1.4)
    text(img, tx, HERO_Y + 62, feat["name"], "Bold", 28, WHITE)
    for i, line in enumerate(wrap(feat["desc"], "Regular", 13, 380, 3)):
        text(img, tx, HERO_Y + 92 + i * 19, line, "Regular", 13, SUB)
    hero_btn = (tx, HERO_Y + HERO_H - 26 - 38, 140, 38)
    ver_label = feat["category"] + ("   |   " + feat["version"] if feat["version"] else "")
    text(img, hero_btn[0] + hero_btn[2] + 18, hero_btn[1] + 19, ver_label, "Regular", 12, SUB)
    art_w, art_h = 340, HERO_H - 32
    paste_round(img, art(feat, art_w, art_h).resize((art_w * K, art_h * K)), gx0 + content_w - 16 - art_w, HERO_Y + 16, 14)
    draw_button(img, hero_btn, "Open", True)

    # grid
    text(img, gx0, GRID_Y - 24, "All macros", "Bold", 17, WHITE)
    text(img, gx0 + content_w, GRID_Y - 24, f"{n} shown", "Regular", 12, SUB, "rm")
    layout = []
    pill_states = []
    for i, m in enumerate(macros):
        col, row = i % cols, i // cols
        x = gx0 + col * (card_w + GAP)
        y = GRID_Y + row * (CARD_H + GAP)
        rrect(img, (x, y, card_w, CARD_H), 18, fill=CARD + (255,), outline=CARD_LINE + (255,), width=1.2)
        aw, ah = card_w - 24, 104
        paste_round(img, art(m, aw, ah).resize((aw * K, ah * K)), x + 12, y + 12, 12)
        text(img, x + 16, y + 134, m["name"], "Bold", 16, WHITE)
        text(img, x + 16, y + 156, m["category"], "Regular", 12, SUB)
        for li, line in enumerate(wrap(m["desc"], "Regular", 12, card_w - 32, 3)):
            text(img, x + 16, y + 180 + li * 16, line, "Regular", 12, (160, 160, 174))
        text(img, x + 16, y + CARD_H - 29, m["version"], "Regular", 12, SUB)
        btn = (x + card_w - 12 - 96, y + CARD_H - 12 - 34, 96, 34)
        draw_button(img, btn, "Open", True)
        pill = (x + 22, y + 22, 82, 22)
        pill_states.append(pill)
        layout.append({"file": m["file"], "btn": btn, "hero": hero_btn if i == 0 else None, "pill": pill})

    # state pictures: each is cut from the finished window so its edges match what is behind it
    base_no_pill = img
    for i, m in enumerate(macros):
        pill = pill_states[i]
        for loaded, name in ((False, "ready"), (True, "loaded")):
            tmp = base_no_pill.copy()
            draw_pill(tmp, pill, loaded)
            save_crop(tmp, pill, OUT / f"pill_{name}_{i + 1}.png")
    for i in range(n):
        draw_pill(img, pill_states[i], False)

    card_btn = layout[0]["btn"]
    for label, active, fname in (("Open", True, "btn_open"), ("Close", False, "btn_close")):
        tmp = new_canvas(card_btn[2], card_btn[3], CARD)
        sample = img.crop((card_btn[0] * K, card_btn[1] * K, (card_btn[0] + card_btn[2]) * K, (card_btn[1] + card_btn[3]) * K))
        # blank the button area back to the card color, then draw the wanted state on a fresh crop
        tmp = Image.new("RGBA", sample.size, CARD + (255,))
        draw_button(tmp, (0, 0, card_btn[2], card_btn[3]), label, active)
        to_out(tmp).save(OUT / f"{fname}.png")
    for label, active, fname in (("Open", True, "hero_open"), ("Close", False, "hero_close")):
        tmp = Image.new("RGBA", (hero_btn[2] * K, hero_btn[3] * K), CARD + (255,))
        draw_button(tmp, (0, 0, hero_btn[2], hero_btn[3]), label, active)
        to_out(tmp).save(OUT / f"{fname}.png")
    for new, fname in ((False, "upd_idle"), (True, "upd_new")):
        tmp = Image.new("RGBA", (upd_box[2] * K, upd_box[3] * K), PANEL + (255,))
        draw_update(tmp, (0, 0, upd_box[2], upd_box[3]), new)
        to_out(tmp).save(OUT / f"{fname}.png")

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
            f.write("pill=%d,%d,%d,%d\n" % item["pill"])
            if item["hero"]:
                f.write("hero=%d,%d,%d,%d\n" % item["hero"])
            f.write("\n")
    print(f"ui written to {OUT}: window {WIN_W}x{win_h}, {n} macros, launcher v{version}")


if __name__ == "__main__":
    build()
