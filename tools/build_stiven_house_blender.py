import math
import os
import bpy
import bmesh

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
TEX_DIR = os.path.join(PROJECT_ROOT, "assets", "textures", "casa_stiven_raw")
GLB_OUT = os.path.join(PROJECT_ROOT, "assets", "models", "casa_stiven.glb")

# Exact Calle 8F centerline from Peatonal Cra 79C (-66.40, +153.20) toward Cra 79 (+12.40, +94.50) in Blender XY
AX, AY = -66.40, 153.20
BX, BY = 12.40, 94.50
SEG_LEN = math.hypot(BX - AX, BY - AY)
UX, UY = (BX - AX) / SEG_LEN, (BY - AY) / SEG_LEN   # +s: NW -> SE (left -> right when facing house)
NX, NY = -UY, UX                                     # +d: into North-East block


def to_world(s: float, d: float, z: float) -> tuple[float, float, float]:
    return (AX + s * UX + d * NX, AY + s * UY + d * NY, z)


def make_tex_material(name: str, png_name: str, roughness: float = 0.72, metallic: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic

    tex = nt.nodes.new("ShaderNodeTexImage")
    img = bpy.data.images.load(os.path.join(TEX_DIR, png_name), check_existing=True)
    img.pack()
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def make_solid_material(name: str, rgb: tuple[float, float, float], roughness: float = 0.8, metallic: float = 0.0, alpha: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], alpha)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if alpha < 0.999 and "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    return mat


def add_quad_uv(bm, uv_layer, p0, p1, p2, p3, uv0=(0.0, 0.0), uv1=(1.0, 0.0), uv2=(1.0, 1.0), uv3=(0.0, 1.0)) -> None:
    v0 = bm.verts.new(p0)
    v1 = bm.verts.new(p1)
    v2 = bm.verts.new(p2)
    v3 = bm.verts.new(p3)
    f = bm.faces.new((v0, v1, v2, v3))
    for loop, uv in zip(f.loops, (uv0, uv1, uv2, uv3)):
        loop[uv_layer].uv = uv


def add_sd_box(bm, uv_layer, s0, s1, d0, d1, z0, z1, tile_m: float | None = None, front_only_fit: bool = False) -> None:
    c000 = to_world(s0, d0, z0)
    c100 = to_world(s1, d0, z0)
    c110 = to_world(s1, d1, z0)
    c010 = to_world(s0, d1, z0)
    c001 = to_world(s0, d0, z1)
    c101 = to_world(s1, d0, z1)
    c111 = to_world(s1, d1, z1)
    c011 = to_world(s0, d1, z1)

    def uvs_for(ua, ub, va, vb, fit=False):
        if fit or tile_m is None:
            return (0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)
        return (ua / tile_m, va / tile_m), (ub / tile_m, va / tile_m), (ub / tile_m, vb / tile_m), (ua / tile_m, vb / tile_m)

    uv0, uv1, uv2, uv3 = uvs_for(s0, s1, z0, z1, fit=front_only_fit)
    add_quad_uv(bm, uv_layer, c000, c100, c101, c001, uv0, uv1, uv2, uv3)
    uv0, uv1, uv2, uv3 = uvs_for(s0, s1, z0, z1, fit=False)
    add_quad_uv(bm, uv_layer, c110, c010, c011, c111, uv0, uv1, uv2, uv3)
    uv0, uv1, uv2, uv3 = uvs_for(d0, d1, z0, z1, fit=False)
    add_quad_uv(bm, uv_layer, c010, c000, c001, c011, uv0, uv1, uv2, uv3)
    uv0, uv1, uv2, uv3 = uvs_for(d0, d1, z0, z1, fit=False)
    add_quad_uv(bm, uv_layer, c100, c110, c111, c101, uv0, uv1, uv2, uv3)
    uv0, uv1, uv2, uv3 = uvs_for(s0, s1, d0, d1, fit=False)
    add_quad_uv(bm, uv_layer, c001, c101, c111, c011, uv0, uv1, uv2, uv3)
    add_quad_uv(bm, uv_layer, c010, c110, c100, c000, uv0, uv1, uv2, uv3)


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
    col = bpy.data.collections.new("Casa_Stiven_Calle8F")
    bpy.context.scene.collection.children.link(col)

    mat_gate_l = make_tex_material("Reja_Garaje_Izq_4P", "garage_left_4p.png", roughness=0.34, metallic=0.18)
    mat_gate_r = make_tex_material("Reja_Garaje_Der_3P", "garage_right_3p.png", roughness=0.34, metallic=0.18)
    mat_pillar = make_tex_material("Columna_Contadores", "center_pillar.png", roughness=0.78)
    mat_zinc = make_tex_material("Teja_Zinc_Garaje", "zinc_roof.png", roughness=0.52, metallic=0.45)
    mat_win2_l = make_tex_material("Ventana_2P_Blanca", "stiven_win2f_left.png", roughness=0.42)
    mat_balc_back = make_tex_material("Balcon_Fondo_2P", "stiven_balcony_back.png", roughness=0.42)
    mat_salmon = make_tex_material("Ladrillo_Salmon_Vecino", "salmon_brick.png", roughness=0.84)
    mat_nb_win = make_tex_material("Ventana_Cortina_Azul", "neighbor_blue_curtain_win.png", roughness=0.32)
    mat_driveway = make_tex_material("Tableta_Crema_Garaje", "cream_driveway_tiles.png", roughness=0.76)

    mat_white_wall = make_solid_material("Estuco_Blanco_Casa", (0.91, 0.92, 0.93), roughness=0.82)
    mat_grass = make_solid_material("Zona_Verde_Callejon", (0.18, 0.38, 0.14), roughness=0.95)
    mat_curb = make_solid_material("Sardinel_Rampa", (0.50, 0.49, 0.47), roughness=0.88)
    mat_iron_lid = make_solid_material("Tapa_Medidor_Agua", (0.19, 0.18, 0.17), roughness=0.7, metallic=0.5)
    mat_glass_rail = make_solid_material("Vidrio_Balcon_2P", (0.56, 0.72, 0.82), roughness=0.15, metallic=0.25, alpha=0.55)
    mat_silver = make_solid_material("Pasamanos_Aluminio", (0.68, 0.71, 0.74), roughness=0.35, metallic=0.75)
    mat_eternit = make_solid_material("Teja_Eternit_2P", (0.24, 0.25, 0.27), roughness=0.88)
    mat_terra_sw = make_solid_material("Anden_Terracota_Vecino", (0.66, 0.39, 0.31), roughness=0.86)

    def new_bm():
        b = bmesh.new()
        uv = b.loops.layers.uv.new("UVMap")
        return b, uv

    # 1) LEFT GREEN GRASS VERGE ALONG PEATONAL CARRERA 79C + CREAM DRIVEWAY APRON & RAMP
    bm_gr, uv_gr = new_bm()
    add_sd_box(bm_gr, uv_gr, 1.35, 3.40, 3.85, 16.45, -0.10, 0.08)
    finish_mesh("CasaStiven_ZonaVerde-col", bm_gr, mat_grass, col)

    bm_dw, uv_dw = new_bm()
    add_sd_box(bm_dw, uv_dw, 3.40, 13.85, 3.88, 6.05, -0.10, 0.135, tile_m=1.65)
    finish_mesh("CasaStiven_Rampa_Tableta-col", bm_dw, mat_driveway, col)

    bm_cb, uv_cb = new_bm()
    add_sd_box(bm_cb, uv_cb, 1.35, 20.68, 3.68, 3.88, -0.10, 0.125)
    finish_mesh("CasaStiven_Sardinel-col", bm_cb, mat_curb, col)

    bm_lid, uv_lid = new_bm()
    add_sd_box(bm_lid, uv_lid, 11.88, 12.38, 4.10, 4.68, 0.132, 0.145)
    finish_mesh("CasaStiven_Tapa_Agua", bm_lid, mat_iron_lid, col)

    # 2) GROUND FLOOR WHITE PILLARS, OVERHANGING FASCIA BEAM & SIDE WALLS (s: 3.40 .. 13.85)
    bm_ww, uv_ww = new_bm()
    # Left white pillar & full left garage side wall along Peatonal Cra 79C
    add_sd_box(bm_ww, uv_ww, 3.40, 3.85, 5.98, 6.30, 0.13, 2.50)
    add_sd_box(bm_ww, uv_ww, 3.40, 3.68, 6.00, 16.45, 0.13, 2.75)
    # Right white pillar
    add_sd_box(bm_ww, uv_ww, 13.35, 13.85, 5.98, 6.30, 0.13, 2.50)
    # Continuous overhanging crisp white front fascia beam (projecting forward to d = 5.64!)
    add_sd_box(bm_ww, uv_ww, 3.22, 13.98, 5.64, 6.22, 2.48, 2.84)
    # Rear ground-floor apartment volume behind carport (s: 3.68 .. 13.85, d: 8.65 .. 16.45)
    add_sd_box(bm_ww, uv_ww, 3.68, 13.85, 8.65, 16.45, 0.13, 2.80)
    # Set-back 2nd-floor white apartment volume (s: 7.30 .. 13.85, d: 8.65 .. 16.45, z: 2.80 .. 5.86)
    add_sd_box(bm_ww, uv_ww, 7.30, 10.26, 8.65, 16.45, 2.80, 5.86)        # left half of 2nd floor
    add_sd_box(bm_ww, uv_ww, 10.26, 13.85, 9.75, 16.45, 2.80, 5.86)       # behind recessed balcony
    add_sd_box(bm_ww, uv_ww, 13.58, 13.85, 8.65, 9.75, 2.80, 5.86)        # right balcony pier
    add_sd_box(bm_ww, uv_ww, 10.26, 13.60, 8.62, 9.75, 2.80, 3.06)        # balcony floor slab
    add_sd_box(bm_ww, uv_ww, 7.30, 13.85, 8.60, 9.75, 5.52, 5.86)         # 2nd floor top fascia lintel
    # Right neighbor ground-floor white utility box on bottom-left of salmon brick wall
    add_sd_box(bm_ww, uv_ww, 13.92, 14.64, 5.88, 6.00, 0.14, 0.74)
    finish_mesh("CasaStiven_Muros_Blancos-col", bm_ww, mat_white_wall, col)

    # Center white pillar with 3 stacked utility meter boxes & address plate
    bm_cp, uv_cp = new_bm()
    add_sd_box(bm_cp, uv_cp, 7.85, 8.75, 5.96, 6.26, 0.13, 2.50, front_only_fit=True)
    finish_mesh("CasaStiven_Columna_Contadores-col", bm_cp, mat_pillar, col)

    # 3) DOUBLE WHITE HORIZONTAL-SLAT GARAGE GATES
    bm_gl, uv_gl = new_bm()
    add_sd_box(bm_gl, uv_gl, 3.85, 7.85, 6.02, 6.10, 0.135, 2.48, front_only_fit=True)
    finish_mesh("CasaStiven_Garaje_Izq-col", bm_gl, mat_gate_l, col)

    bm_grt, uv_grt = new_bm()
    add_sd_box(bm_grt, uv_grt, 8.75, 13.35, 6.02, 6.10, 0.135, 2.48, front_only_fit=True)
    finish_mesh("CasaStiven_Garaje_Der-col", bm_grt, mat_gate_r, col)

    # Security sensor/lamp bracket on upper-right white pillar + balcony top handrail
    bm_sv, uv_sv = new_bm()
    add_sd_box(bm_sv, uv_sv, 13.32, 13.80, 5.74, 5.98, 2.34, 2.46)
    add_sd_box(bm_sv, uv_sv, 10.26, 13.58, 8.66, 8.73, 3.92, 3.97)
    finish_mesh("CasaStiven_Herrajes", bm_sv, mat_silver, col)

    # 4) SLOPED CORRUGATED GALVANIZED ZINC CARPORT ROOF (d: 6.05 .. 8.70, z: 2.74 -> 2.98, 4cm thick so zero coplanar faces)
    bm_zn, uv_zn = new_bm()
    z_f0 = to_world(3.40, 6.05, 2.76)
    z_f1 = to_world(13.85, 6.05, 2.76)
    z_b1 = to_world(13.85, 8.70, 2.98)
    z_b0 = to_world(3.40, 8.70, 2.98)
    z_f0b = to_world(3.40, 6.05, 2.71)
    z_f1b = to_world(13.85, 6.05, 2.71)
    z_b1b = to_world(13.85, 8.70, 2.93)
    z_b0b = to_world(3.40, 8.70, 2.93)
    add_quad_uv(bm_zn, uv_zn, z_f0, z_f1, z_b1, z_b0, (0, 0), (2.2, 0), (2.2, 1.0), (0, 1.0))
    add_quad_uv(bm_zn, uv_zn, z_b0b, z_b1b, z_f1b, z_f0b, (0, 0), (2.2, 0), (2.2, 1.0), (0, 1.0))
    finish_mesh("CasaStiven_Techo_Zinc-col", bm_zn, mat_zinc, col)

    # 5) 2ND FLOOR WINDOWS, RECESSED BALCONY & CORRUGATED ETERNIT ROOF
    bm_w2, uv_w2 = new_bm()
    add_sd_box(bm_w2, uv_w2, 7.82, 9.95, 8.59, 8.66, 3.82, 5.16, front_only_fit=True)
    finish_mesh("CasaStiven_Ventana_2P", bm_w2, mat_win2_l, col)

    bm_bb, uv_bb = new_bm()
    add_sd_box(bm_bb, uv_bb, 10.30, 13.56, 9.68, 9.76, 3.06, 5.48, front_only_fit=True)
    finish_mesh("CasaStiven_Balcon_Fondo", bm_bb, mat_balc_back, col)

    bm_glr, uv_glr = new_bm()
    add_sd_box(bm_glr, uv_glr, 10.28, 13.56, 8.67, 8.72, 3.06, 3.92)
    finish_mesh("CasaStiven_Balcon_Vidrio", bm_glr, mat_glass_rail, col)

    bm_et, uv_et = new_bm()
    add_sd_box(bm_et, uv_et, 7.05, 13.88, 8.15, 16.55, 5.86, 5.96)
    finish_mesh("CasaStiven_Cubierta_2P", bm_et, mat_eternit, col)

    # 6) RIGHT NEIGHBOR (2-story salmon/peach split-brick house with sky-blue curtains window, s: 13.85 .. 20.72)
    bm_nb, uv_nb = new_bm()
    add_sd_box(bm_nb, uv_nb, 13.85, 20.72, 6.00, 16.45, 0.14, 2.82, tile_m=2.0)
    add_sd_box(bm_nb, uv_nb, 13.85, 20.72, 8.05, 16.45, 2.82, 6.18, tile_m=2.0)
    finish_mesh("VecinoStiven_Ladrillo_Salmon-col", bm_nb, mat_salmon, col)

    bm_nw, uv_nw = new_bm()
    add_sd_box(bm_nw, uv_nw, 14.35, 18.75, 7.98, 8.06, 3.74, 5.32, front_only_fit=True)
    finish_mesh("VecinoStiven_Ventana_CortinaAzul", bm_nw, mat_nb_win, col)

    bm_tsw, uv_tsw = new_bm()
    add_sd_box(bm_tsw, uv_tsw, 13.85, 20.72, 3.88, 6.02, -0.10, 0.135)
    finish_mesh("VecinoStiven_Anden-col", bm_tsw, mat_terra_sw, col)

    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=GLB_OUT,
        export_format="GLB",
        export_apply=True,
        export_image_format="AUTO",
    )
    h_front = to_world(8.60, 4.70, 0.35)
    m_stop = to_world(9.20, 1.45, 0.45)
    m_start = to_world(-76.0, -1.45, 0.45)
    print(f"SUCCESS: Exported {GLB_OUT}")
    print(f"GODOT HOUSE_FRONT = ({h_front[0]:.2f}, {h_front[2]:.2f}, {-h_front[1]:.2f})")
    print(f"GODOT MOTO_ARRIVE = ({m_stop[0]:.2f}, {m_stop[2]:.2f}, {-m_stop[1]:.2f})")
    print(f"GODOT MOTO_START  = ({m_start[0]:.2f}, {m_start[2]:.2f}, {-m_start[1]:.2f})")


if __name__ == "__main__":
    build()
