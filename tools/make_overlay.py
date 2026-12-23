"""Draws the background pictures of the in-game macro overlay (macros/lib/overlay.ahk).

Only shapes and the small brand line are drawn here; the macro name, the state, the key names and the
ON/OFF word are real text controls placed on top by the script. The numbers below must match overlay.ahk:
every flat area that holds a text control has the same color as that control's Background.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FONT_DIR = Path(__file__).resolve().parent / "fonts"
K = 4
W, H = 288, 296
RADIUS = 20
CARD = (0x13, 0x12, 0x1C)
PANEL = (0x1B, 0x1A, 0x28)
PANEL_EDGE = (0x2C, 0x29, 0x44)
KEY = (0x26, 0x22, 0x44)
KEY_EDGE = (0x5B, 0x4B, 0xA6)
KEY_SHADOW = (0x17, 0x14, 0x2B)
PILL = {"off": (0x3F, 0x1D, 0x24), "on": (0x14, 0x4A, 0x31)}
PILL_EDGE = {"off": (0x7A, 0x2F, 0x3D), "on": (0x2E, 0x9E, 0x66)}
ROW_Y = [108, 160, 212]
ROW_H = 44


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def draw(state):
    img = Image.new("RGB", (W * K, H * K), CARD)
    d = ImageDraw.Draw(img)
    s = lambda v: int(round(v * K))

    # header glow: purple fading into the card color
    for y in range(s(78)):
        t = y / s(78)
        d.line([(0, y), (W * K, y)], fill=lerp((0x3A, 0x16, 0x6B), CARD, t ** 0.7))
    # accent line on top
    for x in range(W * K):
        t = x / (W * K)
        col = lerp((0xBF, 0x00, 0xFF), (0x22, 0xD3, 0xEE), t)
        d.line([(x, 0), (x, s(3) - 1)], fill=col)

    brand = ImageFont.truetype(str(FONT_DIR / "Inter-ExtraBold.otf"), s(8.5))
    d.text((s(20), s(15)), "W R E N C H   M A C R O S", font=brand, fill=(0xC4, 0xA8, 0xFF))

    # ON / OFF pill
    d.rounded_rectangle([s(196), s(31), s(268), s(57)], radius=s(13), fill=PILL[state], outline=PILL_EDGE[state], width=s(1.2))
    dot = (0x4A, 0xDE, 0x80) if state == "on" else (0xFF, 0x6B, 0x7A)
    d.ellipse([s(206), s(41), s(212), s(47)], fill=dot)

    # state line
    d.rounded_rectangle([s(20), s(70), s(268), s(96)], radius=s(9), fill=PANEL, outline=PANEL_EDGE, width=s(1))

    # one panel + key cap per action
    for y in ROW_Y:
        d.rounded_rectangle([s(20), s(y), s(268), s(y + ROW_H)], radius=s(11), fill=PANEL, outline=PANEL_EDGE, width=s(1))
        d.rounded_rectangle([s(172), s(y + 7), s(256), s(y + 38)], radius=s(8), fill=KEY_SHADOW)
        d.rounded_rectangle([s(172), s(y + 6), s(256), s(y + 36)], radius=s(8), fill=KEY, outline=KEY_EDGE, width=s(1.2))

    # soft border around the whole card
    d.rounded_rectangle([0, 0, W * K - 1, H * K - 1], radius=s(RADIUS), outline=(0x6A, 0x2C, 0xB8), width=s(1.5))
    out = Image.new("RGB", (W * K, H * K), (0, 0, 0))
    mask = Image.new("L", (W * K, H * K), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, W * K - 1, H * K - 1], radius=s(RADIUS), fill=255)
    out.paste(img, (0, 0), mask)
    return out.resize((W * 2, H * 2), Image.LANCZOS)


def build(out_dir):
    for state in ("off", "on"):
        draw(state).save(Path(out_dir) / f"overlay_{state}.png")


if __name__ == "__main__":
    build(Path(__file__).resolve().parent.parent / "ui")
