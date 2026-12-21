import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "assets", "textures", "clinica_raw"))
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


def make_stone_veneer() -> None:
    """Horizontal beige/taupe split-face stone strips matching Clinica Michel Beltran facade."""
    W, H = 1024, 1024
    rng = random.Random(7732)
    im = Image.new("RGB", (W, H), (146, 138, 126))
    dr = ImageDraw.Draw(im)

    rows = 32
    row_h = H // rows
    palette = [
        (182, 174, 160),
        (171, 163, 149),
        (160, 151, 138),
        (190, 181, 166),
        (150, 141, 128),
        (166, 154, 137),
        (140, 132, 121),
    ]

    for r in range(rows):
        y0 = r * row_h
        y1 = y0 + row_h - 2
        x = -(rng.randint(0, 120))
        while x < W:
            sw = rng.randint(95, 230)
            base = rng.choice(palette)
            jit = rng.randint(-7, 7)
            col = (
                max(0, min(255, base[0] + jit)),
                max(0, min(255, base[1] + jit)),
                max(0, min(255, base[2] + jit)),
            )
            x0 = max(0, x)
            x1 = min(W - 1, x + sw - 2)
            if x1 > x0:
                dr.rectangle([x0, y0 + 1, x1, y1], fill=col)
                # Top highlight & bottom mortar shadow
                hi = tuple(min(255, c + 16) for c in col)
                lo = tuple(max(0, c - 24) for c in col)
                dr.line([(x0, y0 + 1), (x1, y0 + 1)], fill=hi, width=1)
                dr.line([(x0, y1), (x1, y1)], fill=lo, width=2)
                # Subtle horizontal stone cleavage striations
                for _ in range(3):
                    sy = rng.randint(y0 + 3, max(y0 + 4, y1 - 3))
                    sc = tuple(max(0, min(255, c + rng.randint(-12, 10))) for c in col)
                    dr.line([(x0 + 3, sy), (x1 - 3, sy)], fill=sc, width=1)
            x += sw

    # Fine mineral grain
    px = im.load()
    for y in range(H):
        for x in range(0, W, 2):
            n = rng.randint(-6, 6)
            r0, g0, b0 = px[x, y]
            c = (max(0, min(255, r0 + n)), max(0, min(255, g0 + n)), max(0, min(255, b0 + n)))
            px[x, y] = c
            if x + 1 < W:
                px[x + 1, y] = c

    im.save(os.path.join(OUT_DIR, "stone_veneer.png"))


def make_sign_clinica() -> None:
    """Sky-blue signboard: Clinica Michel Beltran / Su Servicio Medico Familiar / 601 9080164."""
    W, H = 1280, 384
    im = Image.new("RGB", (W, H), (235, 240, 245))
    dr = ImageDraw.Draw(im)

    # Sky-blue gradient panel inside thin white/silver frame
    margin = 10
    for y in range(margin, H - margin):
        t = (y - margin) / float(H - 2 * margin)
        # Subtle sheen in upper-middle like real acrylic/banner sign
        sheen = math.exp(-((t - 0.32) ** 2) / 0.045) * 22.0
        r = int(max(0, min(255, 26 + sheen * 0.7 - t * 8)))
        g = int(max(0, min(255, 148 + sheen * 0.85 - t * 18)))
        b = int(max(0, min(255, 218 + sheen * 0.65 - t * 14)))
        dr.line([(margin, y), (W - margin - 1, y)], fill=(r, g, b))

    # Thin inner bezel shadow
    dr.rectangle([margin, margin, W - margin - 1, H - margin - 1], outline=(195, 225, 245), width=3)
    dr.rectangle([0, 0, W - 1, H - 1], outline=(170, 178, 186), width=4)

    f_script_top = load_font(["VLADIMIR.TTF", "PRISTINA.TTF", "segoesc.ttf"], 108)
    f_script_main = load_font(["VLADIMIR.TTF", "PRISTINA.TTF", "segoesc.ttf"], 144)
    f_sub = load_font(["arialbd.ttf", "segoeuib.ttf", "calibrib.ttf"], 42)
    f_phone = load_font(["arialbd.ttf", "segoeuib.ttf"], 38)

    # "Clínica"
    txt_top = "Clínica"
    bb_top = dr.textbbox((0, 0), txt_top, font=f_script_top)
    tw_top = bb_top[2] - bb_top[0]
    tx_top = (W - tw_top) // 2 - 10
    ty_top = 8
    dr.text((tx_top + 3, ty_top + 3), txt_top, font=f_script_top, fill=(14, 92, 148))
    dr.text((tx_top, ty_top), txt_top, font=f_script_top, fill=(246, 250, 255))

    # "Michel Beltrán"
    txt_main = "Michel Beltrán"
    bb_main = dr.textbbox((0, 0), txt_main, font=f_script_main)
    tw_main = bb_main[2] - bb_main[0]
    tx_main = (W - tw_main) // 2
    ty_main = 104
    dr.text((tx_main + 3, ty_main + 4), txt_main, font=f_script_main, fill=(12, 86, 140))
    dr.text((tx_main, ty_main), txt_main, font=f_script_main, fill=(248, 252, 255))

    # "Su Servicio Médico Familiar"
    txt_sub = "Su Servicio Médico Familiar"
    bb_sub = dr.textbbox((0, 0), txt_sub, font=f_sub)
    tw_sub = bb_sub[2] - bb_sub[0]
    tx_sub = (W - tw_sub) // 2
    ty_sub = 258
    dr.text((tx_sub + 2, ty_sub + 2), txt_sub, font=f_sub, fill=(12, 82, 134))
    dr.text((tx_sub, ty_sub), txt_sub, font=f_sub, fill=(244, 249, 255))

    # Dark navy phone pill at bottom center: "601 9080164"
    txt_ph = "601 9080164"
    bb_ph = dr.textbbox((0, 0), txt_ph, font=f_phone)
    tw_ph = bb_ph[2] - bb_ph[0]
    pill_w = tw_ph + 54
    pill_x0 = (W - pill_w) // 2
    pill_y0 = 312
    pill_y1 = 362
    dr.rounded_rectangle([pill_x0, pill_y0, pill_x0 + pill_w, pill_y1], radius=6, fill=(16, 36, 62), outline=(185, 224, 248), width=2)
    dr.text(((W - tw_ph) // 2, pill_y0 + 4), txt_ph, font=f_phone, fill=(250, 253, 255))

    im.save(os.path.join(OUT_DIR, "sign_clinica.png"))


def make_sign_bigboys() -> None:
    """Left dark-navy signboard with embossed silver-white 3D script 'BigBoy's' + striped emblem."""
    W, H = 640, 320
    im = Image.new("RGB", (W, H), (22, 42, 82))
    dr = ImageDraw.Draw(im)

    for y in range(H):
        t = y / float(H)
        sheen = math.exp(-((t - 0.28) ** 2) / 0.05) * 24.0
        r = int(min(255, 24 + sheen * 0.6))
        g = int(min(255, 48 + sheen * 0.8))
        b = int(min(255, 96 + sheen))
        dr.line([(0, y), (W - 1, y)], fill=(r, g, b))

    dr.rectangle([4, 4, W - 5, H - 5], outline=(15, 26, 52), width=6)
    dr.rectangle([10, 10, W - 11, H - 11], outline=(58, 88, 145), width=2)

    # Left round striped paddle/emblem with 3D shadow
    cx, cy = 112, 142
    dr.ellipse([cx - 62 + 6, cy - 72 + 8, cx + 62 + 6, cy + 72 + 8], fill=(10, 18, 36))
    dr.ellipse([cx - 62, cy - 72, cx + 62, cy + 72], fill=(224, 230, 240), outline=(155, 165, 182), width=5)
    for k in range(-4, 5):
        yk = cy + k * 14
        dr.line([(cx - 46, yk - 14), (cx + 46, yk + 14)], fill=(72, 92, 128), width=5)
    # Handle bottom-right of emblem
    dr.polygon([(cx + 25, cy + 52), (cx + 46, cy + 40), (cx + 76, cy + 96), (cx + 52, cy + 106)], fill=(215, 222, 235), outline=(90, 105, 132))

    # 3D extruded script "BigBoy's"
    f_bb = load_font(["SCRIPTBL.TTF", "BRUSHSCI.TTF", "segoescb.ttf"], 118)
    txt = "BigBoy's"
    tx, ty = 176, 92
    for d in range(12, 0, -1):
        shade = (10, 18, 38) if d > 6 else (120, 132, 154)
        dr.text((tx + d, ty + d), txt, font=f_bb, fill=shade)
    dr.text((tx, ty), txt, font=f_bb, fill=(242, 246, 252))

    im.save(os.path.join(OUT_DIR, "sign_bigboys.png"))


def make_brown_doors() -> None:
    """Dark espresso-brown steel doors with upper square window panes & lower molded panels."""
    W, H = 512, 1024
    base = (46, 36, 31)
    hi = (72, 58, 50)
    lo = (24, 18, 15)
    glass_dark = (15, 20, 27)
    glass_hi = (36, 48, 62)

    im = Image.new("RGB", (W, H), base)
    dr = ImageDraw.Draw(im)
    dr.rectangle([0, 0, W - 1, H - 1], outline=lo, width=8)
    dr.rectangle([8, 8, W - 9, H - 9], outline=hi, width=3)

    # Upper 3x4 grid of square window panes ("cuadritos")
    cols, rows = 3, 4
    pad_x, top_y, grid_h = 34, 44, 470
    cell_w = (W - 2 * pad_x) // cols
    cell_h = grid_h // rows
    for r in range(rows):
        for c in range(cols):
            x0 = pad_x + c * cell_w + 7
            y0 = top_y + r * cell_h + 7
            x1 = pad_x + (c + 1) * cell_w - 7
            y1 = top_y + (r + 1) * cell_h - 7
            dr.rectangle([x0 - 3, y0 - 3, x1 + 3, y1 + 3], fill=lo)
            dr.rectangle([x0, y0, x1, y1], fill=glass_dark)
            # Subtle diagonal sky reflection on glass pane
            dr.polygon([(x0 + 4, y0 + 4), (x0 + 26, y0 + 4), (x0 + 8, y1 - 6), (x0 + 4, y1 - 6)], fill=glass_hi)
            dr.rectangle([x0, y0, x1, y1], outline=hi, width=1)

    # Middle lock rail + silver handle
    dr.rectangle([18, 528, W - 19, 578], fill=(52, 41, 35), outline=lo, width=2)
    dr.rounded_rectangle([W - 44, 532, W - 26, 582], radius=4, fill=(175, 180, 186), outline=(60, 62, 66), width=2)

    # Lower 2x2 raised molded steel panels
    p_top = 594
    p_bot = H - 40
    pw = (W - 2 * pad_x) // 2
    ph = (p_bot - p_top) // 2
    for r in range(2):
        for c in range(2):
            x0 = pad_x + c * pw + 8
            y0 = p_top + r * ph + 8
            x1 = pad_x + (c + 1) * pw - 8
            y1 = p_top + (r + 1) * ph - 8
            dr.rectangle([x0, y0, x1, y1], fill=(40, 31, 27), outline=lo, width=4)
            dr.rectangle([x0 + 10, y0 + 10, x1 - 10, y1 - 10], fill=(54, 43, 37))
            dr.line([(x0 + 10, y0 + 10), (x1 - 10, y0 + 10)], fill=hi, width=3)
            dr.line([(x0 + 10, y0 + 10), (x0 + 10, y1 - 10)], fill=hi, width=3)
            dr.line([(x0 + 10, y1 - 10), (x1 - 10, y1 - 10)], fill=lo, width=3)
            dr.line([(x1 - 10, y0 + 10), (x1 - 10, y1 - 10)], fill=lo, width=3)

    im.save(os.path.join(OUT_DIR, "brown_door_leaf.png"))

    # Right pedestrian door (all solid molded 2x4 panels + top small glass slots)
    im2 = Image.new("RGB", (W, H), base)
    dr2 = ImageDraw.Draw(im2)
    dr2.rectangle([0, 0, W - 1, H - 1], outline=lo, width=10)
    # Top 4 small rectangular glass panes
    sw = (W - 68) // 4
    for c in range(4):
        x0 = 34 + c * sw + 6
        x1 = 34 + (c + 1) * sw - 6
        dr2.rectangle([x0, 36, x1, 132], fill=glass_dark, outline=hi, width=2)
    # 2x4 molded panels
    ph2 = (H - 210) // 4
    pw2 = (W - 76) // 2
    for r in range(4):
        for c in range(2):
            x0 = 38 + c * pw2 + 8
            y0 = 165 + r * ph2 + 8
            x1 = 38 + (c + 1) * pw2 - 8
            y1 = 165 + (r + 1) * ph2 - 8
            dr2.rectangle([x0, y0, x1, y1], fill=(40, 31, 27), outline=lo, width=4)
            dr2.rectangle([x0 + 10, y0 + 10, x1 - 10, y1 - 10], fill=(55, 43, 37))
            dr2.line([(x0 + 10, y0 + 10), (x1 - 10, y0 + 10)], fill=hi, width=3)
            dr2.line([(x0 + 10, y0 + 10), (x0 + 10, y1 - 10)], fill=hi, width=3)
    # Lock plate on left stile
    dr2.rectangle([22, 540, 56, 620], fill=(28, 24, 22), outline=(95, 88, 78), width=2)
    dr2.ellipse([33, 566, 45, 578], fill=(175, 155, 110))
    im2.save(os.path.join(OUT_DIR, "brown_right_door.png"))


def make_clinic_entrance_glass() -> None:
    """Recessed smoked-glass panels with vertical MEDICO & LABORATORIO CLINICO lettering."""
    W, H = 960, 860
    im = Image.new("RGB", (W, H), (14, 19, 26))
    dr = ImageDraw.Draw(im)

    # Subtle glass reflection gradient
    for y in range(H):
        t = y / float(H)
        c = int(14 + 12 * (1.0 - t))
        dr.line([(0, y), (W - 1, y)], fill=(c, c + 5, c + 12))

    # Diagonal soft glass reflection band
    poly = [(80, 0), (230, 0), (70, H), (0, H)]
    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    odr = ImageDraw.Draw(overlay)
    odr.polygon(poly, fill=(140, 175, 215, 24))
    odr.polygon([(420, 0), (530, 0), (350, H), (260, H)], fill=(140, 175, 215, 18))
    im = Image.alpha_composite(im.convert("RGBA"), overlay).convert("RGB")

    glow_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gdr = ImageDraw.Draw(glow_layer)

    f_med = load_font(["georgiab.ttf", "arialbd.ttf"], 82)
    f_lab = load_font(["georgiab.ttf", "arialbd.ttf"], 54)

    # Left panel (x: 0..320): vertical M E D I C O
    med_letters = list("MEDICO")
    for idx, ch in enumerate(med_letters):
        bb = gdr.textbbox((0, 0), ch, font=f_med)
        cw = bb[2] - bb[0]
        cx = 162 - cw // 2
        cy = 105 + idx * 108
        gdr.text((cx, cy), ch, font=f_med, fill=(110, 185, 255, 220))

    # Center panel (x: 320..650): vertical LABORATORIO (left col) + CLINICO (right col)
    lab_letters = list("LABORATORIO")
    for idx, ch in enumerate(lab_letters):
        bb = gdr.textbbox((0, 0), ch, font=f_lab)
        cw = bb[2] - bb[0]
        cx = 445 - cw // 2
        cy = 72 + idx * 65
        gdr.text((cx, cy), ch, font=f_lab, fill=(110, 185, 255, 220))

    cli_letters = list("CLINICO")
    for idx, ch in enumerate(cli_letters):
        bb = gdr.textbbox((0, 0), ch, font=f_lab)
        cw = bb[2] - bb[0]
        cx = 515 - cw // 2
        cy = 135 + idx * 68
        gdr.text((cx, cy), ch, font=f_lab, fill=(110, 185, 255, 220))

    glow_blurred = glow_layer.filter(ImageFilter.GaussianBlur(radius=6))
    rgba = Image.alpha_composite(im.convert("RGBA"), glow_blurred)
    tdr = ImageDraw.Draw(rgba)

    for idx, ch in enumerate(med_letters):
        bb = tdr.textbbox((0, 0), ch, font=f_med)
        cw = bb[2] - bb[0]
        tdr.text((162 - cw // 2, 105 + idx * 108), ch, font=f_med, fill=(238, 246, 255, 255))

    for idx, ch in enumerate(lab_letters):
        bb = tdr.textbbox((0, 0), ch, font=f_lab)
        cw = bb[2] - bb[0]
        tdr.text((445 - cw // 2, 72 + idx * 65), ch, font=f_lab, fill=(238, 246, 255, 255))

    for idx, ch in enumerate(cli_letters):
        bb = tdr.textbbox((0, 0), ch, font=f_lab)
        cw = bb[2] - bb[0]
        tdr.text((515 - cw // 2, 135 + idx * 68), ch, font=f_lab, fill=(238, 246, 255, 255))

    # Small cyan/white medical sticker in center pane
    tdr.rectangle([365, 315, 405, 378], fill=(35, 165, 218, 235), outline=(240, 248, 255, 255), width=2)

    # Right pane (x: 650..960): slightly lighter interior reception glimpse + aluminum horizontal bar
    tdr.rectangle([660, 16, 946, H - 16], fill=(22, 26, 32, 220))
    tdr.rectangle([672, 430, 938, 452], fill=(95, 88, 82, 255))

    # Dark brown-bronze aluminum frames & vertical mullions
    frame_col = (44, 35, 30, 255)
    tdr.rectangle([0, 0, W - 1, H - 1], outline=frame_col, width=18)
    tdr.rectangle([312, 0, 330, H], fill=frame_col)
    tdr.rectangle([644, 0, 664, H], fill=frame_col)

    rgba.convert("RGB").save(os.path.join(OUT_DIR, "clinic_entrance_glass.png"))


def make_upper_window(filename: str, panes: int) -> None:
    """2nd floor black-framed sliding glass window with cloudy Bogota sky reflection & interior bars."""
    W, H = 1024, 512
    im = Image.new("RGB", (W, H), (38, 44, 52))
    dr = ImageDraw.Draw(im)

    # Soft tinted Bogota sky + cloud reflection
    rng = random.Random(panes * 101)
    for y in range(H):
        t = y / float(H)
        r = int(52 + 34 * (1.0 - t))
        g = int(60 + 38 * (1.0 - t))
        b = int(72 + 44 * (1.0 - t))
        dr.line([(0, y), (W - 1, y)], fill=(r, g, b))

    cloud = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cdr = ImageDraw.Draw(cloud)
    for _ in range(14):
        cx = rng.randint(60, W - 60)
        cy = rng.randint(90, H - 80)
        rx = rng.randint(70, 170)
        ry = rng.randint(40, 95)
        cdr.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(185, 180, 172, 34))
    # Subtle cream interior curtain/blind on bottom right
    cdr.rectangle([int(W * 0.45), int(H * 0.55), int(W * 0.72), H - 18], fill=(195, 186, 168, 48))
    cloud = cloud.filter(ImageFilter.GaussianBlur(radius=16))
    im = Image.alpha_composite(im.convert("RGBA"), cloud).convert("RGB")
    dr = ImageDraw.Draw(im)

    # Subtle interior vertical security grille lines
    step = W // (panes * 5)
    for x in range(step, W - 16, step):
        dr.line([(x, 18), (x, H - 18)], fill=(26, 30, 36), width=2)
    for y in (int(H * 0.34), int(H * 0.68)):
        dr.line([(18, y), (W - 18, y)], fill=(28, 32, 38), width=2)

    # Black aluminum outer frame & sliding pane mullions
    frame = (22, 23, 26)
    hi = (64, 68, 74)
    dr.rectangle([0, 0, W - 1, H - 1], outline=frame, width=20)
    dr.rectangle([18, 18, W - 19, H - 19], outline=hi, width=2)
    pw = (W - 36) // panes
    for p in range(1, panes):
        mx = 18 + p * pw
        dr.rectangle([mx - 7, 14, mx + 7, H - 14], fill=frame)
        dr.line([(mx - 7, 14), (mx - 7, H - 14)], fill=hi, width=1)

    im.save(os.path.join(OUT_DIR, filename))


def make_tiles_and_neighbors() -> None:
    """Bogota red/gray diagonal diamond sidewalk tiles, blue/white entrance tiles, address plate & neighbor signs."""
    # 1) Bogota red & gray diagonal diamond sidewalk
    S = 512
    im = Image.new("RGB", (S, S), (164, 158, 148))
    px = im.load()
    rng = random.Random(88)
    tile_step = 128
    for y in range(S):
        for x in range(S):
            u = (x + y) / float(tile_step)
            v = (x - y + S * 4) / float(tile_step)
            fu = abs(u - math.floor(u) - 0.5)
            fv = abs(v - math.floor(v) - 0.5)
            iu = int(math.floor(u))
            iv = int(math.floor(v))
            # Mortar joint at edges
            if fu > 0.465 or fv > 0.465:
                c = (112, 106, 98)
            else:
                is_red = ((iu + iv) % 2 == 0)
                base = (162, 92, 80) if is_red else (172, 166, 156)
                # Subtle inner square groove pattern of Bogota hydraulic tile
                groove = -10 if (abs(fu - 0.25) < 0.025 or abs(fv - 0.25) < 0.025) else 0
                n = rng.randint(-5, 5) + groove
                c = tuple(max(0, min(255, b + n)) for b in base)
            px[x, y] = c
    im.save(os.path.join(OUT_DIR, "sidewalk_bogota.png"))

    # 2) Recessed clinic vestibule blue & white diagonal checkered floor
    V = 256
    imv = Image.new("RGB", (V, V), (235, 238, 244))
    pxv = imv.load()
    vstep = 64
    for y in range(V):
        for x in range(V):
            u = (x + y) / float(vstep)
            v = (x - y + V * 4) / float(vstep)
            fu = abs(u - math.floor(u) - 0.5)
            fv = abs(v - math.floor(v) - 0.5)
            if fu > 0.47 or fv > 0.47:
                pxv[x, y] = (150, 158, 172)
            else:
                is_blue = ((int(math.floor(u)) + int(math.floor(v))) % 2 == 0)
                pxv[x, y] = (116, 136, 186) if is_blue else (234, 238, 245)
    imv.save(os.path.join(OUT_DIR, "vestibule_tiles.png"))

    # 3) Bogota house address plate "77-32"
    imp = Image.new("RGB", (256, 96), (22, 42, 32))
    drp = ImageDraw.Draw(imp)
    drp.rounded_rectangle([4, 4, 251, 91], radius=10, fill=(24, 48, 36), outline=(228, 234, 230), width=5)
    fp = load_font(["arialbd.ttf", "segoeuib.ttf"], 56)
    bb = drp.textbbox((0, 0), "77-32", font=fp)
    drp.text(((256 - (bb[2] - bb[0])) // 2, 14), "77-32", font=fp, fill=(242, 246, 242))
    imp.save(os.path.join(OUT_DIR, "placa_77_32.png"))

    # 4) Left neighbor brick wall + green/yellow neighborhood tienda signs + PARE sign
    imb = Image.new("RGB", (512, 512), (138, 68, 52))
    drb = ImageDraw.Draw(imb)
    bh = 32
    bw = 96
    for r in range(512 // bh):
        y0 = r * bh
        off = (bw // 2) if (r % 2 == 1) else 0
        for x in range(-bw, 512 + bw, bw):
            x0 = x + off
            jit = rng.randint(-14, 14)
            col = (max(0, min(255, 146 + jit)), max(0, min(255, 72 + jit // 2)), max(0, min(255, 54 + jit // 2)))
            drb.rectangle([x0 + 2, y0 + 2, x0 + bw - 3, y0 + bh - 3], fill=col)
    imb.save(os.path.join(OUT_DIR, "tienda_brick.png"))

    # Green/yellow weathered store signboards for the brick tienda next door
    ims = Image.new("RGB", (512, 192), (198, 214, 142))
    drs = ImageDraw.Draw(ims)
    drs.rectangle([0, 0, 511, 191], fill=(58, 92, 54), outline=(220, 210, 140), width=8)
    drs.rectangle([16, 16, 495, 175], fill=(216, 206, 138), outline=(44, 72, 42), width=4)
    fs1 = load_font(["arialbd.ttf"], 36)
    fs2 = load_font(["arialbd.ttf"], 48)
    drs.text((62, 28), "CIGARRERÍA Y TIENDA", font=fs1, fill=(38, 76, 40))
    drs.text((105, 86), "EL VECINO", font=fs2, fill=(156, 46, 32))
    ims.save(os.path.join(OUT_DIR, "tienda_sign.png"))

    # Octagonal PARE stop sign
    im_pare = Image.new("RGB", (256, 256), (196, 28, 28))
    dr_pare = ImageDraw.Draw(im_pare)
    pts_out = []
    pts_in = []
    for k in range(8):
        ang = math.radians(22.5 + k * 45.0)
        pts_out.append((128 + math.cos(ang) * 120, 128 + math.sin(ang) * 120))
        pts_in.append((128 + math.cos(ang) * 108, 128 + math.sin(ang) * 108))
    dr_pare.polygon(pts_out, fill=(242, 244, 246))
    dr_pare.polygon(pts_in, fill=(198, 26, 26))
    fpare = load_font(["arialbd.ttf"], 68)
    bbp = dr_pare.textbbox((0, 0), "PARE", font=fpare)
    dr_pare.text(((256 - (bbp[2] - bbp[0])) // 2, 86), "PARE", font=fpare, fill=(248, 250, 252))
    im_pare.save(os.path.join(OUT_DIR, "pare_sign.png"))

    # Warm neighborhood Tienda interior (shelves, snacks, counter, fridge)
    imi = Image.new("RGB", (512, 320), (32, 26, 22))
    dri = ImageDraw.Draw(imi)
    # Warm ceiling bulb glow
    for y in range(320):
        g = int(max(0, 38 - abs(y - 70) * 0.16))
        dri.line([(0, y), (511, y)], fill=(28 + g, 24 + int(g * 0.8), 18 + int(g * 0.5)))
    # Beverage cooler on right
    dri.rectangle([380, 42, 482, 295], fill=(42, 68, 92), outline=(170, 180, 190), width=4)
    for sy in range(72, 275, 42):
        dri.line([(386, sy), (476, sy)], fill=(190, 205, 220), width=2)
        for sx in range(394, 470, 16):
            ccol = rng.choice([(210, 45, 40), (230, 175, 35), (45, 155, 75), (40, 125, 210)])
            dri.rectangle([sx, sy - 24, sx + 10, sy - 2], fill=ccol)
    # Back shelves with colorful products
    for sy in range(64, 215, 38):
        dri.rectangle([30, sy, 355, sy + 5], fill=(96, 72, 48))
        x = 36
        while x < 342:
            pw = rng.randint(14, 28)
            ph = rng.randint(16, 28)
            pcol = rng.choice([(195, 58, 42), (218, 168, 44), (56, 132, 186), (74, 152, 68), (215, 210, 195)])
            dri.rectangle([x, sy - ph, x + pw, sy - 1], fill=pcol)
            x += pw + 4
    # Front glass/wood counter display
    dri.rectangle([24, 210, 366, 315], fill=(88, 58, 38), outline=(130, 96, 66), width=3)
    dri.rectangle([34, 220, 356, 268], fill=(64, 82, 92), outline=(155, 162, 168), width=2)
    imi.save(os.path.join(OUT_DIR, "tienda_interior.png"))


if __name__ == "__main__":
    make_stone_veneer()
    make_sign_clinica()
    make_sign_bigboys()
    make_brown_doors()
    make_clinic_entrance_glass()
    make_upper_window("upper_window_3p.png", 3)
    make_upper_window("upper_window_4p.png", 4)
    make_tiles_and_neighbors()
    print(f"Generated all Clinica Michel Beltran textures in {OUT_DIR}")
