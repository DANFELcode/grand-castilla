import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "assets", "textures", "casa_stiven_raw"))
os.makedirs(OUT_DIR, exist_ok=True)
FONTS_DIR = r"C:\Windows\Fonts"


def load_font(candidates: list[str], size: int) -> ImageFont.FreeTypeFont:
    for name in candidates:
        p = os.path.join(FONTS_DIR, name)
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def make_white_garage_gate(filename: str, panels: int, has_yellow_sticker: bool = False) -> None:
    """White horizontal-slat garage folding gate with 8 white bars & 7 dark reflective glass strips."""
    W, H = 1024, 768
    white_base = (242, 245, 249)
    white_shadow = (202, 210, 220)
    white_line = (165, 175, 188)

    im = Image.new("RGB", (W, H), white_base)
    dr = ImageDraw.Draw(im)

    # First paint interior garage backdrop visible through the 7 horizontal glass strips
    # Subtle parked vehicle silhouette & concrete wall reflection inside carport
    for y in range(H):
        t = y / float(H)
        r = int(42 + 48 * (1.0 - t))
        g = int(52 + 56 * (1.0 - t))
        b = int(64 + 66 * (1.0 - t))
        dr.line([(0, y), (W - 1, y)], fill=(r, g, b))

    # Faint parked car/moto reflection & bright sky reflection band across the glass
    refl = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rdr = ImageDraw.Draw(refl)
    rdr.ellipse([int(W * 0.18), int(H * 0.24), int(W * 0.82), int(H * 0.72)], fill=(195, 206, 218, 95))
    rdr.ellipse([int(W * 0.25), int(H * 0.50), int(W * 0.39), int(H * 0.74)], fill=(24, 28, 34, 150))
    rdr.ellipse([int(W * 0.62), int(H * 0.50), int(W * 0.76), int(H * 0.74)], fill=(24, 28, 34, 150))
    rdr.polygon([(80, 0), (290, 0), (140, H), (0, H)], fill=(225, 238, 250, 55))
    rdr.polygon([(560, 0), (760, 0), (590, H), (410, H)], fill=(225, 238, 250, 45))
    refl = refl.filter(ImageFilter.GaussianBlur(radius=8))
    im = Image.alpha_composite(im.convert("RGBA"), refl).convert("RGB")
    dr = ImageDraw.Draw(im)

    # Outer white frame & vertical panel stiles
    pw = W // panels
    st_w = 24
    # 8 horizontal white slats alternating with 7 glass openings
    top_pad = 16
    bot_pad = 22
    usable_h = H - top_pad - bot_pad
    # 8 slats + 7 gaps = 15 bands
    band_h = usable_h / 15.0

    for b_idx in range(15):
        if b_idx % 2 == 0:
            y0 = int(top_pad + b_idx * band_h)
            y1 = int(top_pad + (b_idx + 1) * band_h) + 2
            dr.rectangle([0, y0, W - 1, y1], fill=white_base)
            dr.line([(0, y0), (W - 1, y0)], fill=(255, 255, 255), width=2)
            dr.line([(0, y1), (W - 1, y1)], fill=white_shadow, width=3)
            dr.line([(0, y1 + 1), (W - 1, y1 + 1)], fill=white_line, width=1)

    # Top and bottom heavy white rails
    dr.rectangle([0, 0, W - 1, top_pad + 6], fill=white_base)
    dr.rectangle([0, H - bot_pad - 6, W - 1, H - 1], fill=white_base, outline=white_line, width=2)

    # Vertical panel frames & hinge seams
    for p in range(panels):
        x0 = p * pw
        x1 = (W - 1) if (p == panels - 1) else ((p + 1) * pw)
        dr.rectangle([x0, 0, x0 + st_w, H - 1], fill=white_base)
        dr.rectangle([x1 - st_w, 0, x1, H - 1], fill=white_base)
        dr.line([(x0, 0), (x0, H - 1)], fill=white_line, width=3)
        dr.line([(x0 + st_w, 0), (x0 + st_w, H - 1)], fill=white_shadow, width=2)
        dr.line([(x1 - st_w, 0), (x1 - st_w, H - 1)], fill=white_shadow, width=2)

    # Silver handle on panel 1-2 seam
    hx = pw - 10
    dr.rounded_rectangle([hx - 5, H // 2 - 26, hx + 5, H // 2 + 26], radius=3, fill=(175, 182, 190), outline=(110, 118, 126), width=2)

    # Small yellow warning decal on top-right glass strip of right garage
    if has_yellow_sticker:
        gx1 = W - st_w - 18
        gy0 = int(top_pad + 1.15 * band_h)
        dr.rectangle([gx1 - 46, gy0, gx1 - 6, gy0 + 28], fill=(238, 212, 68), outline=(90, 78, 24), width=2)

    im.save(os.path.join(OUT_DIR, filename))


def make_center_pillar_meters() -> None:
    """White center pillar with 3 stacked white utility meter boxes & top-right dark address plate."""
    W, H = 384, 860
    im = Image.new("RGB", (W, H), (244, 246, 248))
    dr = ImageDraw.Draw(im)
    rng = random.Random(7904)

    # Subtle stucco grain
    px = im.load()
    for y in range(H):
        for x in range(0, W, 2):
            n = rng.randint(-3, 3)
            c = (max(0, min(255, 244 + n)), max(0, min(255, 246 + n)), max(0, min(255, 248 + n)))
            px[x, y] = c
            if x + 1 < W:
                px[x + 1, y] = c

    # Top shadow under overhanging beam
    for y in range(44):
        s = int(185 + y * 1.4)
        dr.line([(0, y), (W - 1, y)], fill=(s, s + 2, s + 5))

    # Top-right dark Bogota address plate ("79C-04")
    dr.rounded_rectangle([215, 34, 348, 82], radius=5, fill=(38, 44, 46), outline=(215, 220, 224), width=3)
    fp = load_font(["arialbd.ttf"], 28)
    dr.text((232, 42), "79C-04", font=fp, fill=(238, 242, 244))

    # 3 vertically stacked white utility meter cabinets on left half of pillar
    box_x0, box_x1 = 42, 198
    tops = [(92, 205, False), (218, 372, True), (384, 538, True), (550, 678, False)]
    for (y0, y1, has_win) in tops:
        dr.rounded_rectangle([box_x0, y0, box_x1, y1], radius=4, fill=(238, 240, 243), outline=(176, 182, 190), width=3)
        # Latch on left
        dr.rectangle([box_x0 + 12, (y0 + y1) // 2 - 14, box_x0 + 24, (y0 + y1) // 2 + 14], fill=(150, 156, 164))
        if has_win:
            # Square dark meter reader glass window
            wx0, wy0 = box_x0 + 54, y0 + 36
            dr.rectangle([wx0, wy0, wx0 + 66, wy0 + 68], fill=(58, 66, 72), outline=(145, 152, 160), width=3)
            dr.rectangle([wx0 + 10, wy0 + 16, wx0 + 54, wy0 + 34], fill=(185, 192, 198))
        else:
            dr.rectangle([box_x0 + 44, y0 + 24, box_x1 - 22, y0 + 46], fill=(168, 174, 180))

    im.save(os.path.join(OUT_DIR, "center_pillar.png"))


def make_zinc_roof() -> None:
    """Corrugated galvanized zinc carport roof with weathered rust streaks on left-center."""
    W, H = 1024, 512
    im = Image.new("RGB", (W, H), (176, 182, 188))
    px = im.load()
    rng = random.Random(806)
    ribs = 38
    for x in range(W):
        wave = math.sin((x / float(W)) * ribs * 2.0 * math.pi)
        # Rust patch around x in [180..540] matching photo
        rust_w = math.exp(-(((x - 360) / 145.0) ** 2)) * 0.72
        for y in range(H):
            n = rng.randint(-6, 6)
            shade = int(wave * 24) + n
            zr = 178 + shade
            zg = 183 + shade
            zb = 189 + shade
            # Blend galvanized zinc with warm rust
            rr, rg, rb = 152 + shade // 2, 108 + shade // 3, 78 + shade // 4
            rw = min(0.85, max(0.0, rust_w * (0.65 + 0.35 * math.sin(y * 0.03 + x * 0.02))))
            r = int(zr * (1.0 - rw) + rr * rw)
            g = int(zg * (1.0 - rw) + rg * rw)
            b = int(zb * (1.0 - rw) + rb * rw)
            px[x, y] = (max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    im.save(os.path.join(OUT_DIR, "zinc_roof.png"))


def make_upper_windows_and_neighbor() -> None:
    """2nd floor white barred windows, salmon-brick neighbor wall, blue-curtain neighbor window, and cream driveway tiles."""
    # 1) Stiven house 2nd-floor white window with white horizontal security bars
    W, H = 512, 384
    imw = Image.new("RGB", (W, H), (236, 239, 244))
    drw = ImageDraw.Draw(imw)
    drw.rectangle([0, 0, W - 1, H - 1], fill=(224, 228, 234), outline=(175, 180, 188), width=12)
    # 2 panes with bright interior curtain & subtle blue-gray shadow
    for p in range(2):
        x0 = 20 + p * ((W - 40) // 2) + 4
        x1 = 20 + (p + 1) * ((W - 40) // 2) - 4
        drw.rectangle([x0, 20, x1, H - 20], fill=(238, 242, 247), outline=(185, 192, 200), width=4)
        for by in range(48, H - 24, 38):
            drw.line([(x0, by), (x1, by)], fill=(195, 202, 210), width=3)
    imw.save(os.path.join(OUT_DIR, "stiven_win2f_left.png"))

    # Balcony back wall window/door with bluish-gray glass & white horizontal bars
    imb = Image.new("RGB", (640, 480), (242, 244, 246))
    drb = ImageDraw.Draw(imb)
    # Left sliding glass balcony door (cool slate-blue tint)
    drb.rectangle([28, 36, 265, 468], fill=(158, 178, 198), outline=(220, 226, 232), width=10)
    for by in range(66, 460, 34):
        drb.line([(36, by), (257, by)], fill=(226, 232, 238), width=3)
    # Right white barred 2-pane window
    drb.rectangle([340, 36, 596, 370], fill=(232, 236, 242), outline=(186, 192, 200), width=8)
    drb.line([(468, 36), (468, 370)], fill=(186, 192, 200), width=8)
    for by in range(68, 362, 34):
        drb.line([(348, by), (588, by)], fill=(196, 202, 210), width=3)
    imb.save(os.path.join(OUT_DIR, "stiven_balcony_back.png"))

    # 2) Right neighbor salmon/peach split-face brick texture
    rng = random.Random(808)
    ims = Image.new("RGB", (512, 512), (218, 174, 152))
    drs = ImageDraw.Draw(ims)
    bh, bw = 28, 86
    for r in range(512 // bh + 1):
        y0 = r * bh
        off = (bw // 2) if (r % 2 == 1) else 0
        for x in range(-bw, 512 + bw, bw):
            x0 = x + off
            jit = rng.randint(-12, 12)
            col = (
                max(0, min(255, 224 + jit)),
                max(0, min(255, 176 + int(jit * 0.8))),
                max(0, min(255, 154 + int(jit * 0.7))),
            )
            drs.rectangle([x0 + 2, y0 + 2, x0 + bw - 2, y0 + bh - 2], fill=col)
    ims.save(os.path.join(OUT_DIR, "salmon_brick.png"))

    # 3) Right neighbor 2nd-floor wide white-framed window with sky-blue center curtains!
    imnw = Image.new("RGB", (768, 384), (244, 246, 250))
    drnw = ImageDraw.Draw(imnw)
    drnw.rectangle([0, 0, 767, 383], fill=(244, 247, 250), outline=(195, 202, 210), width=12)
    # Center wide pane with sky-blue curtains (matching right top of photo!)
    cx0, cx1 = 188, 580
    for x in range(cx0, cx1):
        fold = int(18 * math.sin((x - cx0) * 0.14))
        col = (max(0, min(255, 118 + fold)), max(0, min(255, 184 + fold)), max(0, min(255, 228 + fold)))
        drnw.line([(x, 22), (x, 362)], fill=col)
    drnw.rectangle([cx0, 22, cx1, 362], outline=(244, 247, 250), width=10)
    # Left & right 2x3 small glass pane grids
    for side_x0 in (22, 592):
        pw2 = 72
        ph2 = 108
        for rr in range(3):
            for cc in range(2):
                px0 = side_x0 + cc * (pw2 + 8)
                py0 = 24 + rr * (ph2 + 8)
                drnw.rectangle([px0, py0, px0 + pw2, py0 + ph2], fill=(134, 166, 192), outline=(244, 247, 250), width=6)
    imnw.save(os.path.join(OUT_DIR, "neighbor_blue_curtain_win.png"))

    # 4) Warm cream/peach-sandstone square driveway tiles
    T = 512
    imt = Image.new("RGB", (T, T), (226, 206, 188))
    drt = ImageDraw.Draw(imt)
    step = 128
    for r in range(4):
        for c in range(4):
            x0, y0 = c * step, r * step
            jit = rng.randint(-7, 7)
            col = (max(0, min(255, 228 + jit)), max(0, min(255, 208 + jit)), max(0, min(255, 190 + jit)))
            drt.rectangle([x0 + 3, y0 + 3, x0 + step - 3, y0 + step - 3], fill=col)
            # Subtle warm stone vein
            vcol = (col[0] - 8, col[1] - 10, col[2] - 10)
            drt.line([(x0 + 14, y0 + 28), (x0 + step - 18, y0 + step - 34)], fill=vcol, width=2)
    imt.save(os.path.join(OUT_DIR, "cream_driveway_tiles.png"))


if __name__ == "__main__":
    make_white_garage_gate("garage_left_4p.png", panels=4, has_yellow_sticker=False)
    make_white_garage_gate("garage_right_3p.png", panels=3, has_yellow_sticker=True)
    make_center_pillar_meters()
    make_zinc_roof()
    make_upper_windows_and_neighbor()
    print(f"Generated all Stiven house textures in {OUT_DIR}")
