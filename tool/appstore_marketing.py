"""Marketing App Store screenshots: each plain capture inside an iPhone or
iPad frame, on the app's navy and gold, with a short headline above it.

Slides 1-3 share one continuous background, so in App Store search results
(which show the first three side by side) they read as one wide banner.

Input:  docs/app_store_screenshots/<device>/NN_<screen>.png
        (made by tool/appstore_screenshots_finish.py)
Output: docs/app_store_screenshots_framed/<device>/NN_<screen>.png, same
        pixel sizes as the input, RGB, no alpha, ready to upload.
        docs/app_store_screenshots_framed/_previews/ shows how the first
        three look in search results. Do not upload the previews.

Needs Pillow:  python3 -m pip install pillow
Usage:         python3 tool/appstore_marketing.py
"""
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "docs/app_store_screenshots"
OUT = ROOT / "docs/app_store_screenshots_framed"
FONTS = ROOT / "assets/google_fonts"

# App colours (lib/core/design/app_colors.dart): navy and gold only.
NAVY = (0x0B, 0x1F, 0x3A)
NAVY_LIGHT = (0x16, 0x32, 0x5C)
NAVY_GLOW = (0x2B, 0x4F, 0x8A)
GOLD = (0xC9, 0xA2, 0x4B)
GOLD_LIGHT = (0xE9, 0xCB, 0x7F)
WHITE = (0xFF, 0xFF, 0xFF)
MUTED = (0xC9, 0xD3, 0xE3)

# Headline per screen: lines of (text, gold?) pieces, then a subline.
# Short on purpose: search results show the slides small.
CAPTIONS = {
    "home": ([[("Earn ", 0), ("points", 1)], [("on every bill", 0)]],
             "Your points, tier and rank in one place"),
    "catalogs": ([[("Browse every", 0)], [("catalog", 1)]],
                 "Laminates, doors, plywood and hardware"),
    "wallet": ([[("Track", 0)], [("every bill", 1)]],
               "Approved, pending and points earned"),
    "catalog_viewer": ([[("Zoom into", 0)], [("every page", 1)]],
                       "Read product catalogs on your phone"),
    "home_leaderboard": ([[("Win the ", 0), ("daily", 1)], [("lucky draw", 1)]],
                         "And climb your branch leaderboard"),
    "add_bill": ([[("Add a bill", 0)], [("in seconds", 1)]],
                 "Snap a photo, your branch checks it"),
    "notifications": ([[("Never miss", 0)], [("an update", 1)]],
                      "Approvals, winners and new offers"),
    "admin_dashboard": ([[("Built for", 0)], [("store teams", 1)]],
                        "Approve bills and see the day at a glance"),
    "admin_member_search": ([[("Find any", 0)], [("member fast", 1)]],
                            "Points, tier and contact in one place"),
    "branches": ([[("Find a ", 0), ("store", 1)], [("near you", 0)]],
                 "Address, call and directions"),
    "guest_home": ([[("Explore", 0), (" without", 0)], [("signing in", 1)]],
                   "Catalogs, branches and services for everyone"),
    "profile": ([[("Your account", 0)], [("in one place", 1)]],
                "Points, tier, branch and support"),
}

PANORAMA = 3  # slides 1..3 share one background


def font(weight, size):
    return ImageFont.truetype(str(FONTS / f"Nunito-{weight}.ttf"), int(size))


def lerp(a, b, t):
    return tuple(int(x + (y - x) * t) for x, y in zip(a, b))


# ── Background ──────────────────────────────────────────────────────────────

def background(w, h, phase):
    """Navy gradient with a gold wave and arcs. [phase] shifts the wave so
    slides cut from one wide strip line up exactly at their edges."""
    ss = 2  # supersample for smooth lines
    W, H = w * ss, h * ss
    img = Image.new("RGB", (w, h))
    px = ImageDraw.Draw(img)
    for y in range(h):
        px.line([(0, y), (w, y)], fill=lerp(NAVY, NAVY_LIGHT, y / h))

    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    unit = 1.6  # wave length in slide widths

    def wave_y(x, off=0.0, amp=0.075):
        gx = phase + x / W  # position in slide widths, continuous
        return H * (0.70 + off + amp * math.sin(2 * math.pi * gx / unit))

    steps = 120
    xs = [W * i / steps for i in range(steps + 1)]
    band = 0.045 * H
    top = [(x, wave_y(x) - band) for x in xs]
    bot = [(x, wave_y(x) + band) for x in reversed(xs)]
    d.polygon(top + bot, fill=GOLD + (64,))
    for off, alpha, width in ((0.0, 255, 0.008), (0.055, 150, 0.004),
                              (-0.06, 110, 0.003)):
        d.line([(x, wave_y(x, off)) for x in xs], fill=GOLD_LIGHT + (alpha,),
               width=max(2, int(width * W)), joint="curve")
    # A soft glow around the lines.
    layer = Image.alpha_composite(
        layer.filter(ImageFilter.GaussianBlur(W * 0.012)), layer)
    d = ImageDraw.Draw(layer)

    # Concentric arcs, like the app's points card. They sit at a fixed
    # place on the long strip, so they also cross slide edges.
    for cx_slides, cy in ((0.05, 0.02), (2.95, 0.98), (1.5, -0.25)):
        cx = (cx_slides - phase) * W
        for k, r in enumerate((0.42, 0.54, 0.66)):
            rr = r * W
            d.ellipse((cx - rr, cy * H - rr, cx + rr, cy * H + rr),
                      outline=GOLD + (70 - k * 18,),
                      width=max(2, int(0.003 * W)))

    layer = layer.resize((w, h), Image.LANCZOS)
    img.paste(layer, (0, 0), layer)
    return img


def glow(img, box):
    """Soft light behind the device so it lifts off the navy."""
    w, h = img.size
    g = Image.new("L", (w, h), 0)
    x0, y0, x1, y1 = box
    pad_x, pad_y = (x1 - x0) * 0.15, (y1 - y0) * 0.1
    ImageDraw.Draw(g).ellipse((x0 - pad_x, y0 + pad_y, x1 + pad_x, y1 - pad_y),
                              fill=110)
    g = g.filter(ImageFilter.GaussianBlur(w * 0.08))
    img.paste(Image.new("RGB", (w, h), NAVY_GLOW), (0, 0), g)


# ── Device frames ───────────────────────────────────────────────────────────

def rounded_mask(size, radius, ss=4):
    w, h = size
    m = Image.new("L", (w * ss, h * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w * ss - 1, h * ss - 1),
                                        radius * ss, fill=255)
    return m.resize(size, Image.LANCZOS)


def device(shot, screen_w, ipad):
    """[shot] scaled to [screen_w] inside a frame. Returns an RGBA image."""
    sw = int(screen_w)
    sh = int(round(shot.height * sw / shot.width))
    screen = shot.convert("RGB").resize((sw, sh), Image.LANCZOS)
    if ipad:
        bezel, edge, radius = 0.040 * sw, 0.007 * sw, 0.034 * sw
    else:
        bezel, edge, radius = 0.038 * sw, 0.014 * sw, 0.142 * sw
    side = (0 if ipad else 0.010 * sw)  # room for buttons
    b = int(bezel + edge)
    fw, fh = sw + 2 * b, sh + 2 * b
    W, H = int(fw + 2 * side), fh
    ss = 3
    frame = Image.new("RGBA", (W * ss, H * ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(frame)
    ox = side * ss
    outer_r = (radius + bezel + edge) * ss
    # Side buttons (iPhone): action + volume on the left, power on the right.
    if not ipad:
        bw = side * ss * 1.4
        for y0, y1 in ((0.17, 0.21), (0.25, 0.32), (0.34, 0.41)):
            d.rounded_rectangle((ox - bw * 0.7, y0 * H * ss, ox + bw,
                                 y1 * H * ss), bw * 0.5, fill=(58, 61, 67, 255))
        d.rounded_rectangle((ox + fw * ss - bw, 0.27 * H * ss,
                             ox + fw * ss + bw * 0.7, 0.38 * H * ss),
                            bw * 0.5, fill=(58, 61, 67, 255))
    # Metal edge, a thin highlight, then the black glass bezel.
    d.rounded_rectangle((ox, 0, ox + fw * ss - 1, fh * ss - 1), outer_r,
                        fill=(52, 55, 61, 255))
    hi = max(2, int(edge * ss * 0.35))
    d.rounded_rectangle((ox + hi, hi, ox + fw * ss - 1 - hi, fh * ss - 1 - hi),
                        outer_r - hi, fill=(96, 101, 110, 255))
    e = edge * ss
    d.rounded_rectangle((ox + e, e, ox + fw * ss - 1 - e, fh * ss - 1 - e),
                        outer_r - e, fill=(6, 6, 8, 255))
    if ipad:  # front camera on the long edge (the right side in portrait)
        cr = bezel * ss * 0.16
        cx, cy = ox + fw * ss - (edge + bezel / 2) * ss, fh * ss / 2
        d.ellipse((cx - cr, cy - cr, cx + cr, cy + cr), fill=(28, 30, 36, 255))
    frame = frame.resize((W, H), Image.LANCZOS)
    frame.paste(screen, (int(side) + b, b), rounded_mask((sw, sh), radius))
    return frame


def shadow_under(canvas, dev, pos):
    w, h = canvas.size
    a = dev.split()[3].point(lambda v: int(v * 0.55))
    s = Image.new("L", (w, h), 0)
    s.paste(a, (pos[0], pos[1] + int(h * 0.012)))
    s = s.filter(ImageFilter.GaussianBlur(w * 0.022))
    canvas.paste(Image.new("RGB", (w, h), (2, 8, 18)), (0, 0), s)


# ── Text ────────────────────────────────────────────────────────────────────

def headline(canvas, lines, sub, ipad):
    w, h = canvas.size
    d = ImageDraw.Draw(canvas)
    size = w * (0.072 if ipad else 0.098)
    # Shrink until the widest line fits.
    while True:
        f = font("Black", size)
        widest = max(sum(d.textlength(t, font=f) for t, _ in ln) for ln in lines)
        if widest <= w * 0.88:
            break
        size *= 0.95
    y = h * (0.055 if ipad else 0.06)
    line_h = size * 1.12
    for ln in lines:
        total = sum(d.textlength(t, font=f) for t, _ in ln)
        x = (w - total) / 2
        for text, gold in ln:
            d.text((x, y), text, font=f, fill=GOLD_LIGHT if gold else WHITE)
            x += d.textlength(text, font=f)
        y += line_h
    sf = font("SemiBold", w * (0.030 if ipad else 0.042))
    y += size * 0.18
    tw = d.textlength(sub, font=sf)
    d.text(((w - tw) / 2, y), sub, font=sf, fill=MUTED)
    return y + w * (0.030 if ipad else 0.042) * 1.3


# ── Slides ──────────────────────────────────────────────────────────────────

def slide(shot_path, index, ipad):
    shot = Image.open(shot_path)
    w, h = shot.size
    name = shot_path.stem.split("_", 1)[1]
    lines, sub = CAPTIONS[name]
    # Slides 1-3: neighbouring cuts of one strip. Others: their own phase.
    phase = index if index < PANORAMA else 0.35 * index
    canvas = background(w, h, phase)

    # Same device position on every slide, whatever the headline length.
    size = w * (0.072 if ipad else 0.098)
    sub_size = w * (0.030 if ipad else 0.042)
    text_bottom = (h * (0.055 if ipad else 0.06) + 2 * size * 1.12
                   + size * 0.18 + sub_size * 1.3)
    top = text_bottom + h * 0.03
    room_h = h - top - h * 0.035
    # Frame adds about 2 x 5% (iPhone) / 2 x 4.7% (iPad) of screen width.
    k = 1.104 if not ipad else 1.094
    screen_w = min(w * (0.80 if ipad else 0.74) / k,
                   room_h / (h / w + (k - 1)))
    dev = device(shot, screen_w, ipad)
    x = (w - dev.width) // 2
    y = int(top + (room_h - dev.height) / 2)
    glow(canvas, (x, y, x + dev.width, y + dev.height))
    shadow_under(canvas, dev, (x, y))
    canvas.paste(dev, (x, y), dev)
    headline(canvas, lines, sub, ipad)
    return canvas.convert("RGB")


def search_preview(slides, out):
    """How App Store search shows the first three: side by side, small."""
    th = 900
    ims = [s.resize((int(s.width * th / s.height), th), Image.LANCZOS)
           for s in slides[:PANORAMA]]
    gap = 24
    sheet = Image.new("RGB", (sum(i.width for i in ims) + gap * 4, th + gap * 2),
                      (242, 242, 247))
    x = gap
    for im in ims:
        sheet.paste(im, (x, gap))
        x += im.width + gap
    sheet.save(out, optimize=True)


def main():
    if not SRC.is_dir():
        print(f"No {SRC}: run tool/appstore_screenshots_finish.py first")
        return 1
    (OUT / "_previews").mkdir(parents=True, exist_ok=True)
    for folder in sorted(p for p in SRC.iterdir() if p.is_dir()):
        ipad = folder.name.startswith("ipad")
        dst = OUT / folder.name
        dst.mkdir(parents=True, exist_ok=True)
        for old in dst.glob("*.png"):
            old.unlink()
        made = []
        for i, shot in enumerate(sorted(folder.glob("*.png"))):
            img = slide(shot, i, ipad)
            assert img.size == Image.open(shot).size and img.mode == "RGB"
            img.save(dst / shot.name, optimize=True)
            made.append(img)
        search_preview(made, OUT / "_previews" / f"{folder.name}_search.png")
        print(f"{folder.name}: {len(made)} framed, {made[0].size[0]}x"
              f"{made[0].size[1]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
