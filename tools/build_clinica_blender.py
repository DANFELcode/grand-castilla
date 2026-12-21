import math
import os
import bpy
import bmesh

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
TEX_DIR = os.path.join(PROJECT_ROOT, "assets", "textures", "clinica_raw")
GLB_OUT = os.path.join(PROJECT_ROOT, "assets", "models", "clinica_michel_beltran.glb")

# Exact Calle 8B centerline between Carrera 78 and Carrera 77 (matching build_castilla_blender.py)
AX, AY = 173.180, -139.590
BX, BY = 226.390, -165.960
SEG_LEN = math.hypot(BX - AX, BY - AY)
UX, UY = (BX - AX) / SEG_LEN, (BY - AY) / SEG_LEN   # +s: Cra 78 -> Cra 77 (left -> right when facing clinic)
NX, NY = -UY, UX                                     # +d: into North block (away from Calle 8B asphalt)


def to_world(s: float, d: float, z: float) -> tuple[float, float, float]:
    return (AX + s * UX + d * NX, AY + s * UY + d * NY, z)


def make_tex_material(name: str, png_name: str, roughness: float = 0.78, metallic: float = 0.0, emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic

    tex = nt.nodes.new("ShaderNodeTexImage")
    img_path = os.path.join(TEX_DIR, png_name)
    img = bpy.data.images.load(img_path, check_existing=True)
    img.pack()
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])

    if emission_strength > 0.0 and "Emission Color" in bsdf.inputs:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def make_solid_material(name: str, rgb: tuple[float, float, float], roughness: float = 0.8, metallic: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_quad_uv(
    bm: bmesh.types.BMesh,
    uv_layer,
    p0: tuple[float, float, float],
    p1: tuple[float, float, float],
    p2: tuple[float, float, float],
    p3: tuple[float, float, float],
    uv0=(0.0, 0.0),
    uv1=(1.0, 0.0),
    uv2=(1.0, 1.0),
    uv3=(0.0, 1.0),
) -> None:
    v0 = bm.verts.new(p0)
    v1 = bm.verts.new(p1)
    v2 = bm.verts.new(p2)
    v3 = bm.verts.new(p3)
    f = bm.faces.new((v0, v1, v2, v3))
    uvs = (uv0, uv1, uv2, uv3)
    for loop, uv in zip(f.loops, uvs):
        loop[uv_layer].uv = uv


def add_sd_box(
    bm: bmesh.types.BMesh,
    uv_layer,
    s0: float, s1: float,
    d0: float, d1: float,
    z0: float, z1: float,
    tile_m: float | None = None,
    front_only_fit: bool = False,
) -> None:
    """Axis-aligned box in local (s, d, z) coordinates with outward normals & clean UVs."""
    # 8 corners
    c000 = to_world(s0, d0, z0)
    c100 = to_world(s1, d0, z0)
    c110 = to_world(s1, d1, z0)
    c010 = to_world(s0, d1, z0)
    c001 = to_world(s0, d0, z1)
    c101 = to_world(s1, d0, z1)
    c111 = to_world(s1, d1, z1)
    c011 = to_world(s0, d1, z1)

    def uvs_for(u_a: float, u_b: float, v_a: float, v_b: float, fit: bool = False):
        if fit or tile_m is None:
            return (0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)
        return (
            (u_a / tile_m, v_a / tile_m),
            (u_b / tile_m, v_a / tile_m),
            (u_b / tile_m, v_b / tile_m),
            (u_a / tile_m, v_b / tile_m),
        )

    # Front (-d, facing Calle 8B): s0 -> s1, z0 -> z1
    uv0, uv1, uv2, uv3 = uvs_for(s0, s1, z0, z1, fit=front_only_fit)
    add_quad_uv(bm, uv_layer, c000, c100, c101, c001, uv0, uv1, uv2, uv3)
    # Back (+d): s1 -> s0, z0 -> z1
    uv0, uv1, uv2, uv3 = uvs_for(s0, s1, z0, z1, fit=False)
    add_quad_uv(bm, uv_layer, c110, c010, c011, c111, uv0, uv1, uv2, uv3)
    # Left (-s): d1 -> d0, z0 -> z1
    uv0, uv1, uv2, uv3 = uvs_for(d0, d1, z0, z1, fit=False)
    add_quad_uv(bm, uv_layer, c010, c000, c001, c011, uv0, uv1, uv2, uv3)
    # Right (+s): d0 -> d1, z0 -> z1
    uv0, uv1, uv2, uv3 = uvs_for(d0, d1, z0, z1, fit=False)
    add_quad_uv(bm, uv_layer, c100, c110, c111, c101, uv0, uv1, uv2, uv3)
    # Top (+z): s0 -> s1, d0 -> d1
    uv0, uv1, uv2, uv3 = uvs_for(s0, s1, d0, d1, fit=False)
    add_quad_uv(bm, uv_layer, c001, c101, c111, c011, uv0, uv1, uv2, uv3)
    # Bottom (-z)
    add_quad_uv(bm, uv_layer, c010, c110, c100, c000, uv0, uv1, uv2, uv3)


def add_hinged_door_leaf(
    bm: bmesh.types.BMesh,
    uv_layer,
    hinge_s: float,
    hinge_d: float,
    width: float,
    thickness: float,
    z0: float,
    z1: float,
    angle_from_s_deg: float,
) -> None:
    """3D door leaf rotated in the (s, d) plane around (hinge_s, hinge_d)."""
    ang = math.radians(angle_from_s_deg)
    cs, sn = math.cos(ang), math.sin(ang)
    # Local leaf axes: along width = (cs, sn), thickness normal = (-sn, cs)
    ht = thickness * 0.5
    pts_sd = [
        (hinge_s - (-sn) * ht, hinge_d - cs * ht),
        (hinge_s + cs * width - (-sn) * ht, hinge_d + sn * width - cs * ht),
        (hinge_s + cs * width + (-sn) * ht, hinge_d + sn * width + cs * ht),
        (hinge_s + (-sn) * ht, hinge_d + cs * ht),
    ]
    b = [to_world(p[0], p[1], z0) for p in pts_sd]
    t = [to_world(p[0], p[1], z1) for p in pts_sd]
    # Front & back faces get full [0..1] door texture
    add_quad_uv(bm, uv_layer, b[0], b[1], t[1], t[0])
    add_quad_uv(bm, uv_layer, b[2], b[3], t[3], t[2])
    # Thin edges
    add_quad_uv(bm, uv_layer, b[1], b[2], t[2], t[1], (0, 0), (0.04, 0), (0.04, 1), (0, 1))
    add_quad_uv(bm, uv_layer, b[3], b[0], t[0], t[3], (0, 0), (0.04, 0), (0.04, 1), (0, 1))
    add_quad_uv(bm, uv_layer, t[0], t[1], t[2], t[3], (0, 0), (0.1, 0), (0.1, 0.1), (0, 0.1))


def finish_mesh(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, col: bpy.types.Collection) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    col.objects.link(obj)
    return obj


def build() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    col = bpy.data.collections.new("Clinica_Michel_Beltran_Block")
    bpy.context.scene.collection.children.link(col)

    mat_stone = make_tex_material("Piedra_Clinica", "stone_veneer.png", roughness=0.82)
    mat_sign_cli = make_tex_material("Aviso_Clinica_Michel_Beltran", "sign_clinica.png", roughness=0.36, emission_strength=0.18)
    mat_sign_bb = make_tex_material("Aviso_BigBoys", "sign_bigboys.png", roughness=0.32, metallic=0.15, emission_strength=0.10)
    mat_door_leaf = make_tex_material("Puerta_Cafe_Cuadritos", "brown_door_leaf.png", roughness=0.52, metallic=0.25)
    mat_door_right = make_tex_material("Puerta_Cafe_Derecha", "brown_right_door.png", roughness=0.52, metallic=0.25)
    mat_glass_ent = make_tex_material("Vidrio_Entrada_Clinica", "clinic_entrance_glass.png", roughness=0.16, metallic=0.30, emission_strength=0.14)
    mat_win_3p = make_tex_material("Ventana_Piso2_Izq", "upper_window_3p.png", roughness=0.20, metallic=0.32)
    mat_win_4p = make_tex_material("Ventana_Piso2_Der", "upper_window_4p.png", roughness=0.20, metallic=0.32)
    mat_sidewalk = make_tex_material("Anden_Tableta_Bogota", "sidewalk_bogota.png", roughness=0.86)
    mat_vestibule = make_tex_material("Piso_Ajedrez_Clinica", "vestibule_tiles.png", roughness=0.38)
    mat_placa = make_tex_material("Placa_77_32", "placa_77_32.png", roughness=0.45)
    mat_brick = make_tex_material("Ladrillo_Tienda", "tienda_brick.png", roughness=0.88)
    mat_tienda_sign = make_tex_material("Aviso_Tienda", "tienda_sign.png", roughness=0.65)
    mat_tienda_int = make_tex_material("Interior_Tienda_Tex", "tienda_interior.png", roughness=0.75, emission_strength=0.12)
    mat_pare = make_tex_material("Senal_PARE", "pare_sign.png", roughness=0.45)

    mat_brown_metal = make_solid_material("Metal_Cafe_Oscuro", (0.09, 0.065, 0.055), roughness=0.5, metallic=0.35)
    mat_dark_metal = make_solid_material("Metal_Negro", (0.04, 0.042, 0.048), roughness=0.45, metallic=0.5)
    mat_curb = make_solid_material("Sardinel_Concreto", (0.48, 0.47, 0.45), roughness=0.9)
    mat_plaster_white = make_solid_material("Estuco_Blanco", (0.84, 0.84, 0.82), roughness=0.85)
    mat_plaster_gray = make_solid_material("Concreto_Vecino_Gris", (0.55, 0.55, 0.54), roughness=0.88)
    mat_roof_slab = make_solid_material("Placa_Cubierta_Gris", (0.43, 0.43, 0.42), roughness=0.92)
    mat_corner_red = make_solid_material("Fachada_Esquina_Roja", (0.58, 0.19, 0.17), roughness=0.84)
    mat_awning = make_solid_material("Toldo_Lona_Oscura", (0.11, 0.11, 0.115), roughness=0.92)
    mat_lime_post = make_solid_material("Poste_Verde_Tienda", (0.36, 0.58, 0.18), roughness=0.7)
    mat_road_paint = make_solid_material("Pintura_Flecha_Blanca", (0.82, 0.83, 0.84), roughness=0.75)

    def new_bm():
        b = bmesh.new()
        uv = b.loops.layers.uv.new("UVMap")
        return b, uv

    # 1) SIDEWALK, CURB & VESTIBULE FLOOR (with -col collision)
    bm_sw, uv_sw = new_bm()
    # Left sidewalk up to clinic vestibule
    add_sd_box(bm_sw, uv_sw, 8.85, 23.70, 3.88, 6.02, -0.10, 0.145, tile_m=1.15)
    # Sidewalk in front of clinic vestibule (d: 3.88..6.00)
    add_sd_box(bm_sw, uv_sw, 23.70, 26.75, 3.88, 6.00, -0.10, 0.145, tile_m=1.15)
    # Right sidewalk past clinic vestibule
    add_sd_box(bm_sw, uv_sw, 26.75, 31.68, 3.88, 6.02, -0.10, 0.145, tile_m=1.15)
    finish_mesh("Clinica_Anden_Tableta-col", bm_sw, mat_sidewalk, col)

    bm_curb, uv_curb = new_bm()
    add_sd_box(bm_curb, uv_curb, 8.85, 31.68, 3.70, 3.88, -0.10, 0.155, tile_m=2.0)
    finish_mesh("Clinica_Sardinel-col", bm_curb, mat_curb, col)

    bm_vf, uv_vf = new_bm()
    add_sd_box(bm_vf, uv_vf, 23.70, 26.75, 6.00, 7.12, -0.10, 0.148, tile_m=0.85)
    finish_mesh("Clinica_Piso_Entrada-col", bm_vf, mat_vestibule, col)

    # White directional pavement arrow on Calle 8B approaching Cra 78 (as in Street View foreground)
    bm_arr, uv_arr = new_bm()
    add_sd_box(bm_arr, uv_arr, 15.8, 19.6, 2.05, 2.38, 0.014, 0.018)
    add_sd_box(bm_arr, uv_arr, 15.0, 15.8, 1.82, 2.60, 0.014, 0.018)
    add_sd_box(bm_arr, uv_arr, 17.0, 17.5, 2.38, 3.05, 0.014, 0.018)
    finish_mesh("Calle8B_Flecha_Vial", bm_arr, mat_road_paint, col)

    # 2) CLINICA MICHEL BELTRAN 2-STORY STONE BUILDING (s: 20.80 .. 29.00, d: 6.00 .. 16.40, z: 0.14 .. 6.38)
    bm_stone, uv_stone = new_bm()
    TILE_STONE = 2.35
    # Main rear building walls (z: 0.14 .. 6.18) + perimeter stone parapet (z: 6.18 .. 6.40)
    add_sd_box(bm_stone, uv_stone, 20.80, 29.00, 7.12, 16.40, 0.14, 6.18, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 20.80, 21.05, 6.00, 16.40, 6.18, 6.40, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 28.75, 29.00, 6.00, 16.40, 6.18, 6.40, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 21.05, 28.75, 16.15, 16.40, 6.18, 6.40, tile_m=TILE_STONE)
    # Left & right building depth wings (d: 6.00 .. 7.12) flanking the recessed entrance
    add_sd_box(bm_stone, uv_stone, 20.80, 21.12, 6.00, 7.12, 0.14, 2.74, tile_m=TILE_STONE)   # far-left pier
    add_sd_box(bm_stone, uv_stone, 23.42, 23.70, 6.00, 7.12, 0.14, 2.74, tile_m=TILE_STONE)   # center-left pier
    add_sd_box(bm_stone, uv_stone, 26.75, 27.14, 6.00, 7.12, 0.14, 2.74, tile_m=TILE_STONE)   # center-right pier
    add_sd_box(bm_stone, uv_stone, 28.64, 29.00, 6.00, 7.12, 0.14, 2.74, tile_m=TILE_STONE)   # far-right pier
    # Backing wall behind BigBoy's doors & right pedestrian door
    add_sd_box(bm_stone, uv_stone, 21.12, 23.42, 6.12, 7.12, 0.14, 2.74, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 27.14, 28.64, 6.12, 7.12, 0.14, 2.74, tile_m=TILE_STONE)
    # Continuous middle stone fascia beam (z: 2.74 .. 4.30, d: 6.00 .. 7.12)
    add_sd_box(bm_stone, uv_stone, 20.80, 29.00, 6.00, 7.12, 2.74, 4.30, tile_m=TILE_STONE)
    # 2nd floor stone piers flanking the two sliding windows (z: 4.30 .. 5.92)
    add_sd_box(bm_stone, uv_stone, 20.80, 21.34, 6.00, 7.12, 4.30, 5.92, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 23.56, 24.12, 6.00, 7.12, 4.30, 5.92, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 28.32, 29.00, 6.00, 7.12, 4.30, 5.92, tile_m=TILE_STONE)
    # Backing behind recessed 2nd-floor windows (d: 6.12 .. 7.12)
    add_sd_box(bm_stone, uv_stone, 21.34, 23.56, 6.12, 7.12, 4.30, 5.92, tile_m=TILE_STONE)
    add_sd_box(bm_stone, uv_stone, 24.12, 28.32, 6.12, 7.12, 4.30, 5.92, tile_m=TILE_STONE)
    # Top stone parapet beam (z: 5.92 .. 6.40)
    add_sd_box(bm_stone, uv_stone, 20.80, 29.00, 6.00, 7.12, 5.92, 6.40, tile_m=TILE_STONE)
    finish_mesh("Clinica_Fachada_Piedra-col", bm_stone, mat_stone, col)

    bm_rf, uv_rf = new_bm()
    add_sd_box(bm_rf, uv_rf, 21.05, 28.75, 7.12, 16.15, 6.16, 6.23)
    finish_mesh("Clinica_Cubierta_Concreto", bm_rf, mat_roof_slab, col)

    # White plastered inner walls & ceiling of the recessed clinic vestibule
    bm_vw, uv_vw = new_bm()
    add_sd_box(bm_vw, uv_vw, 23.69, 23.74, 6.02, 7.08, 0.15, 2.68)
    add_sd_box(bm_vw, uv_vw, 26.70, 26.75, 6.02, 7.08, 0.15, 2.68)
    add_sd_box(bm_vw, uv_vw, 23.70, 26.75, 6.02, 7.10, 2.66, 2.73)
    finish_mesh("Clinica_Zaguan_Paredes", bm_vw, mat_plaster_white, col)

    # 3) SIGNBOARDS & ADDRESS PLATE
    bm_sc, uv_sc = new_bm()
    add_sd_box(bm_sc, uv_sc, 23.74, 28.48, 5.88, 6.00, 2.98, 4.18, front_only_fit=True)
    finish_mesh("Clinica_Aviso_Principal", bm_sc, mat_sign_cli, col)

    bm_sb, uv_sb = new_bm()
    add_sd_box(bm_sb, uv_sb, 20.96, 23.36, 5.89, 6.00, 2.98, 3.92, front_only_fit=True)
    finish_mesh("Clinica_Aviso_BigBoys", bm_sb, mat_sign_bb, col)

    bm_pl, uv_pl = new_bm()
    add_sd_box(bm_pl, uv_pl, 25.06, 25.44, 5.96, 6.00, 2.78, 2.93, front_only_fit=True)
    finish_mesh("Clinica_Placa_77_32", bm_pl, mat_placa, col)

    # 4) GROUND FLOOR BROWN FOLDING DOORS, TRANSOM GRILLES & RECESSED GLASS ENTRANCE
    bm_dl, uv_dl = new_bm()
    # Left bay (BigBoy's): 3 closed folding leaves (s: 21.12 .. 22.86) + 1 outward-opened leaf at s=23.40
    leaf_w = (22.86 - 21.12) / 3.0
    for k in range(3):
        ls0 = 21.12 + k * leaf_w
        add_sd_box(bm_dl, uv_dl, ls0 + 0.005, ls0 + leaf_w - 0.005, 6.03, 6.09, 0.145, 2.44, front_only_fit=True)
    # Outward-opened 4th leaf of BigBoy's bay (projecting onto sidewalk threshold at -82 deg)
    add_hinged_door_leaf(bm_dl, uv_dl, hinge_s=23.38, hinge_d=6.02, width=0.62, thickness=0.05, z0=0.145, z1=2.44, angle_from_s_deg=-96.0)
    # Center clinic entrance right outward-opened gridded brown door leaf (standing open as in both photos!)
    add_hinged_door_leaf(bm_dl, uv_dl, hinge_s=26.70, hinge_d=6.02, width=0.68, thickness=0.05, z0=0.145, z1=2.44, angle_from_s_deg=-84.0)
    finish_mesh("Clinica_Puertas_Plegables-col", bm_dl, mat_door_leaf, col)

    # Right pedestrian brown molded steel door
    bm_dr, uv_dr = new_bm()
    add_sd_box(bm_dr, uv_dr, 27.14, 28.64, 6.03, 6.10, 0.145, 2.42, front_only_fit=True)
    finish_mesh("Clinica_Puerta_Derecha", bm_dr, mat_door_right, col)

    # Brown metal top transom frames & bars above all 3 ground-floor bays
    bm_tr, uv_tr = new_bm()
    for (ts0, ts1) in ((21.12, 23.42), (23.70, 26.75), (27.14, 28.64)):
        add_sd_box(bm_tr, uv_tr, ts0, ts1, 5.99, 6.07, 2.42, 2.48)
        add_sd_box(bm_tr, uv_tr, ts0, ts1, 5.99, 6.07, 2.68, 2.74)
        bars = max(4, int((ts1 - ts0) / 0.24))
        step = (ts1 - ts0) / bars
        for b_i in range(bars + 1):
            bs = ts0 + b_i * step
            add_sd_box(bm_tr, uv_tr, bs - 0.02, bs + 0.02, 6.00, 6.06, 2.46, 2.70)
    finish_mesh("Clinica_Montantes_Cafe", bm_tr, mat_brown_metal, col)

    # Recessed dark glass clinic entrance ("MEDICO | LABORATORIO CLINICO") at d = 7.04
    bm_ge, uv_ge = new_bm()
    add_sd_box(bm_ge, uv_ge, 23.74, 26.70, 7.03, 7.10, 0.15, 2.66, front_only_fit=True)
    finish_mesh("Clinica_Vidrio_Entrada-col", bm_ge, mat_glass_ent, col)

    # 5) 2ND FLOOR SLIDING ALUMINUM WINDOWS & UTILITY METER BOXES
    bm_w3, uv_w3 = new_bm()
    add_sd_box(bm_w3, uv_w3, 21.34, 23.56, 6.05, 6.12, 4.30, 5.92, front_only_fit=True)
    finish_mesh("Clinica_Ventana_2P_Izq", bm_w3, mat_win_3p, col)

    bm_w4, uv_w4 = new_bm()
    add_sd_box(bm_w4, uv_w4, 24.12, 28.32, 6.05, 6.12, 4.30, 5.92, front_only_fit=True)
    finish_mesh("Clinica_Ventana_2P_Der", bm_w4, mat_win_4p, col)

    # Black gooseneck lamp over BigBoy's + electrical meter boxes ("contadores") on right stone pillar
    bm_dm, uv_dm = new_bm()
    add_sd_box(bm_dm, uv_dm, 22.05, 22.12, 5.45, 6.00, 4.02, 4.07)   # lamp arm
    add_sd_box(bm_dm, uv_dm, 28.68, 28.96, 5.92, 6.00, 2.34, 2.74)   # electric meter box
    add_sd_box(bm_dm, uv_dm, 26.86, 27.02, 5.95, 6.00, 1.38, 1.62)   # intercom / citofono
    finish_mesh("Clinica_Detalles_Metal", bm_dm, mat_dark_metal, col)

    # 6) REAL NEIGHBORING BUILDINGS COMPLETING THE EXACT STREET VIEW BLOCK (s: 8.95 .. 20.80 & 29.00 .. 31.68)
    # Left Neighbor #2: 1-story exposed red-brick Tienda/Cigarreria with sloped dark canvas awning (s: 14.30 .. 20.80)
    bm_tb, uv_tb = new_bm()
    add_sd_box(bm_tb, uv_tb, 14.30, 20.80, 6.75, 13.55, 0.14, 3.85, tile_m=1.6)
    add_sd_box(bm_tb, uv_tb, 14.30, 14.78, 6.00, 6.75, 0.14, 2.72, tile_m=1.6)
    add_sd_box(bm_tb, uv_tb, 20.32, 20.80, 6.00, 6.75, 0.14, 2.72, tile_m=1.6)
    add_sd_box(bm_tb, uv_tb, 14.30, 20.80, 6.00, 6.75, 2.68, 3.85, tile_m=1.6)
    finish_mesh("Vecino_Tienda_Ladrillo-col", bm_tb, mat_brick, col)

    # Lime-green left storefront jamb & dark recessed tienda interior
    bm_lp, uv_lp = new_bm()
    add_sd_box(bm_lp, uv_lp, 14.32, 14.76, 5.97, 6.04, 0.14, 2.62)
    finish_mesh("Vecino_Tienda_Marco_Verde", bm_lp, mat_lime_post, col)

    bm_si, uv_si = new_bm()
    add_sd_box(bm_si, uv_si, 14.78, 20.32, 6.68, 6.76, 0.14, 2.68, front_only_fit=True)
    finish_mesh("Vecino_Tienda_Interior", bm_si, mat_tienda_int, col)

    # Two store signboards on the brick parapet
    bm_ts, uv_ts = new_bm()
    add_sd_box(bm_ts, uv_ts, 14.55, 16.85, 5.90, 6.00, 2.95, 3.62, front_only_fit=True)
    add_sd_box(bm_ts, uv_ts, 17.25, 20.42, 5.90, 6.00, 2.95, 3.72, front_only_fit=True)
    finish_mesh("Vecino_Tienda_Avisos", bm_ts, mat_tienda_sign, col)

    # Sloped dark-charcoal canvas awning ("toldo oscuro") projecting out over sidewalk (d: 4.65 .. 6.02)
    bm_aw, uv_aw = new_bm()
    a_b0 = to_world(14.35, 6.02, 2.66)
    a_b1 = to_world(20.72, 6.02, 2.66)
    a_f1 = to_world(20.72, 4.68, 2.22)
    a_f0 = to_world(14.35, 4.68, 2.22)
    a_v0 = to_world(14.35, 4.68, 2.04)
    a_v1 = to_world(20.72, 4.68, 2.04)
    # Top & underside of sloped awning + front hanging valance
    add_quad_uv(bm_aw, uv_aw, a_f0, a_f1, a_b1, a_b0)
    add_quad_uv(bm_aw, uv_aw, a_b0, a_b1, a_f1, a_f0)
    add_quad_uv(bm_aw, uv_aw, a_v0, a_v1, a_f1, a_f0)
    add_quad_uv(bm_aw, uv_aw, a_f0, a_f1, a_v1, a_v0)
    finish_mesh("Vecino_Tienda_Toldo", bm_aw, mat_awning, col)

    # Far-left Corner Local #1 at Carrera 78 & Calle 8B (s: 8.95 .. 14.30) + octagonal PARE sign
    bm_cr, uv_cr = new_bm()
    add_sd_box(bm_cr, uv_cr, 8.95, 14.30, 6.00, 13.55, 0.14, 3.60)
    add_sd_box(bm_cr, uv_cr, 8.75, 10.45, 5.75, 6.00, 2.62, 3.32)   # corner projecting red signbox
    finish_mesh("Vecino_Esquina_Cra78-col", bm_cr, mat_corner_red, col)

    # White trim pilasters on red corner shop + PARE sign post
    bm_wt, uv_wt = new_bm()
    add_sd_box(bm_wt, uv_wt, 8.93, 9.18, 5.98, 6.20, 0.14, 3.55)
    add_sd_box(bm_wt, uv_wt, 11.55, 11.78, 5.97, 6.02, 0.14, 2.65)
    add_sd_box(bm_wt, uv_wt, 9.42, 9.50, 4.18, 4.26, 0.14, 2.25)     # PARE steel post
    finish_mesh("Vecino_Esquina_Pilastras", bm_wt, mat_plaster_white, col)

    bm_ps, uv_ps = new_bm()
    # Octagonal PARE sign facing incoming Calle 8B traffic (+s direction: looking from +s toward -s, left is d=3.92, right is d=4.56!)
    p_s = 9.52
    add_quad_uv(
        bm_ps, uv_ps,
        to_world(p_s, 4.56, 1.95),
        to_world(p_s, 3.92, 1.95),
        to_world(p_s, 3.92, 2.59),
        to_world(p_s, 4.56, 2.59),
        uv0=(1.0, 0.0), uv1=(0.0, 0.0), uv2=(0.0, 1.0), uv3=(1.0, 1.0),
    )
    add_quad_uv(
        bm_ps, uv_ps,
        to_world(p_s - 0.03, 3.92, 1.95),
        to_world(p_s - 0.03, 4.56, 1.95),
        to_world(p_s - 0.03, 4.56, 2.59),
        to_world(p_s - 0.03, 3.92, 2.59),
        uv0=(1.0, 0.0), uv1=(0.0, 0.0), uv2=(0.0, 1.0), uv3=(1.0, 1.0),
    )
    finish_mesh("Esquina_Cra78_PARE", bm_ps, mat_pare, col)

    # Right Neighbor (# 77-26, weathered light-gray 2-story concrete house flush between clinic s=29.00 and s=31.68)
    bm_rn, uv_rn = new_bm()
    add_sd_box(bm_rn, uv_rn, 29.00, 31.68, 6.00, 16.40, 0.14, 6.50)
    finish_mesh("Vecino_Derecho_Gris-col", bm_rn, mat_plaster_gray, col)

    bm_rw, uv_rw = new_bm()
    add_sd_box(bm_rw, uv_rw, 29.45, 31.25, 5.96, 6.02, 0.18, 2.45)
    add_sd_box(bm_rw, uv_rw, 29.40, 31.30, 5.96, 6.02, 4.15, 5.55)
    finish_mesh("Vecino_Derecho_Reja", bm_rw, mat_dark_metal, col)

    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format="GLB",
        export_apply=True,
        export_image_format="AUTO",
    )
    c_ent = to_world(25.22, 6.00, 0.15)
    c_spw = to_world(25.22, 4.75, 0.35)
    print(f"SUCCESS: Exported {GLB_OUT}")
    print(f"GODOT CLINIC_POS = ({c_ent[0]:.2f}, {-c_ent[1]:.2f})")
    print(f"GODOT RESPAWN_POS = ({c_spw[0]:.2f}, {c_spw[2]:.2f}, {-c_spw[1]:.2f})")


if __name__ == "__main__":
    build()
