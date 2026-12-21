import json
import math
import os
import random
import bpy
import bmesh
from mathutils import Vector
from mathutils.geometry import tessellate_polygon

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OSM_PATH = os.path.join(PROJECT_ROOT, "assets", "references", "castilla_osm.json")
BLEND_OUT = os.path.join(PROJECT_ROOT, "assets", "references", "castilla_barrio.blend")
GLB_OUT = os.path.join(PROJECT_ROOT, "assets", "models", "castilla_barrio.glb")

ORIGIN_LAT = 4.64160
ORIGIN_LON = -74.14220
M_PER_DEG_LAT = 110574.0
M_PER_DEG_LON = 111320.0 * math.cos(math.radians(ORIGIN_LAT))

BOUNDS_X = (-460.0, 340.0)
BOUNDS_Y = (-440.0, 330.0)


def to_xy(lat: float, lon: float) -> tuple[float, float]:
    return (lon - ORIGIN_LON) * M_PER_DEG_LON, (lat - ORIGIN_LAT) * M_PER_DEG_LAT


def in_bounds(pts: list[tuple[float, float]], margin: float = 40.0) -> bool:
    if not pts:
        return False
    cx = sum(p[0] for p in pts) / len(pts)
    cy = sum(p[1] for p in pts) / len(pts)
    return (BOUNDS_X[0] - margin) <= cx <= (BOUNDS_X[1] + margin) and (BOUNDS_Y[0] - margin) <= cy <= (BOUNDS_Y[1] + margin)


def clip_segment_to_box(
    x1: float, y1: float, x2: float, y2: float,
    xmin: float, xmax: float, ymin: float, ymax: float
) -> tuple[float, float, float, float] | None:
    dx, dy = x2 - x1, y2 - y1
    t0, t1 = 0.0, 1.0
    for p, q in ((-dx, x1 - xmin), (dx, xmax - x1), (-dy, y1 - ymin), (dy, ymax - y1)):
        if abs(p) < 1e-12:
            if q < 0.0:
                return None
        else:
            r = q / p
            if p < 0.0:
                if r > t1:
                    return None
                if r > t0:
                    t0 = r
            else:
                if r < t0:
                    return None
                if r < t1:
                    t1 = r
    return (x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy)


def clip_polyline_to_box(
    pts: list[tuple[float, float]],
    xmin: float, xmax: float, ymin: float, ymax: float
) -> list[list[tuple[float, float]]]:
    chains: list[list[tuple[float, float]]] = []
    current: list[tuple[float, float]] = []
    for i in range(len(pts) - 1):
        seg = clip_segment_to_box(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], xmin, xmax, ymin, ymax)
        if seg is None:
            if len(current) >= 2:
                chains.append(current)
            current = []
            continue
        ax, ay, bx, by = seg
        if not current:
            current = [(ax, ay), (bx, by)]
        elif math.hypot(ax - current[-1][0], ay - current[-1][1]) < 0.05:
            current.append((bx, by))
        else:
            if len(current) >= 2:
                chains.append(current)
            current = [(ax, ay), (bx, by)]
    if len(current) >= 2:
        chains.append(current)
    return chains


def point_in_poly(x: float, y: float, poly: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / ((yj - yi) + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def dist_point_to_seg_sq(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    c1 = vx * wx + vy * wy
    if c1 <= 0.0:
        return wx * wx + wy * wy
    c2 = vx * vx + vy * vy
    if c2 <= c1:
        dx, dy = px - bx, py - by
        return dx * dx + dy * dy
    t = c1 / c2
    proj_x, proj_y = ax + t * vx, ay + t * vy
    dx, dy = px - proj_x, py - proj_y
    return dx * dx + dy * dy


def make_material(name: str, color: tuple[float, float, float], roughness: float = 0.85, metallic: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.diffuse_color = (color[0], color[1], color[2], 1.0)
    bsdf = mat.node_tree.nodes.get("Principled BSDF") if mat.node_tree else None
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = metallic
    return mat


def add_box(bm: bmesh.types.BMesh, cx: float, cy: float, z0: float, z1: float, w: float, d: float, angle: float = 0.0) -> None:
    ca, sa = math.cos(angle), math.sin(angle)
    hw, hd = w * 0.5, d * 0.5
    local = [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
    bot = []
    top = []
    for lx, ly in local:
        wx = cx + lx * ca - ly * sa
        wy = cy + lx * sa + ly * ca
        bot.append(bm.verts.new((wx, wy, z0)))
        top.append(bm.verts.new((wx, wy, z1)))
    bm.faces.new((bot[3], bot[2], bot[1], bot[0]))
    bm.faces.new((top[0], top[1], top[2], top[3]))
    for i in range(4):
        ni = (i + 1) % 4
        bm.faces.new((bot[i], bot[ni], top[ni], top[i]))


def clean_polygon(pts: list[tuple[float, float]]) -> list[tuple[float, float]]:
    clean = []
    for p in pts:
        if not clean or math.hypot(p[0] - clean[-1][0], p[1] - clean[-1][1]) > 0.05:
            clean.append(p)
    if len(clean) >= 2 and math.hypot(clean[0][0] - clean[-1][0], clean[0][1] - clean[-1][1]) < 0.05:
        clean.pop()
    return clean


def add_flat_polygon(bm: bmesh.types.BMesh, pts: list[tuple[float, float]], z: float) -> None:
    clean = clean_polygon(pts)
    if len(clean) < 3:
        return
    vecs = [Vector((p[0], p[1], z)) for p in clean]
    tris = tessellate_polygon([vecs])
    bverts = [bm.verts.new(v) for v in vecs]
    for i0, i1, i2 in tris:
        if i0 != i1 and i1 != i2 and i0 != i2:
            v0, v1, v2 = bverts[i0], bverts[i1], bverts[i2]
            cross_z = (v1.co.x - v0.co.x) * (v2.co.y - v0.co.y) - (v1.co.y - v0.co.y) * (v2.co.x - v0.co.x)
            try:
                if cross_z >= 0:
                    bm.faces.new((v0, v1, v2))
                else:
                    bm.faces.new((v0, v2, v1))
            except ValueError:
                pass


def add_extruded_polygon(bm: bmesh.types.BMesh, pts: list[tuple[float, float]], z0: float, z1: float) -> None:
    clean = clean_polygon(pts)
    if len(clean) < 3:
        return

    area2 = 0.0
    for i in range(len(clean)):
        x1, y1 = clean[i]
        x2, y2 = clean[(i + 1) % len(clean)]
        area2 += (x1 * y2 - x2 * y1)
    if area2 < 0:
        clean.reverse()

    bot = [bm.verts.new((p[0], p[1], z0)) for p in clean]
    top = [bm.verts.new((p[0], p[1], z1)) for p in clean]

    for i in range(len(clean)):
        ni = (i + 1) % len(clean)
        try:
            bm.faces.new((bot[i], bot[ni], top[ni], top[i]))
        except ValueError:
            pass

    vecs = [Vector((p[0], p[1], z1)) for p in clean]
    for i0, i1, i2 in tessellate_polygon([vecs]):
        if i0 != i1 and i1 != i2 and i0 != i2:
            v0, v1, v2 = top[i0], top[i1], top[i2]
            cross_z = (v1.co.x - v0.co.x) * (v2.co.y - v0.co.y) - (v1.co.y - v0.co.y) * (v2.co.x - v0.co.x)
            try:
                if cross_z >= 0:
                    bm.faces.new((v0, v1, v2))
                else:
                    bm.faces.new((v0, v2, v1))
            except ValueError:
                pass


def add_polygon_windows(bm_win: bmesh.types.BMesh, pts: list[tuple[float, float]], floors: int, floor_h: float = 3.0) -> None:
    clean = clean_polygon(pts)
    if len(clean) < 3:
        return
    area2 = sum(clean[i][0] * clean[(i + 1) % len(clean)][1] - clean[(i + 1) % len(clean)][0] * clean[i][1] for i in range(len(clean)))
    if area2 < 0:
        clean.reverse()

    for i in range(len(clean)):
        x1, y1 = clean[i]
        x2, y2 = clean[(i + 1) % len(clean)]
        seg_len = math.hypot(x2 - x1, y2 - y1)
        if seg_len < 3.8:
            continue
        ux, uy = (x2 - x1) / seg_len, (y2 - y1) / seg_len
        # Outward normal for CCW polygon is (uy, -ux)
        nx, ny = uy, -ux
        ang = math.atan2(uy, ux)
        mx = (x1 + x2) * 0.5 + nx * 0.05
        my = (y1 + y2) * 0.5 + ny * 0.05
        win_w = min(seg_len * 0.72, max(2.2, seg_len - 1.8))
        for fl in range(1, floors):
            wz0 = fl * floor_h + 0.9
            add_box(bm_win, mx, my, wz0, wz0 + 1.2, win_w, 0.08, angle=ang)


def add_disc(bm: bmesh.types.BMesh, cx: float, cy: float, radius: float, z: float, segments: int = 12) -> None:
    center = bm.verts.new((cx, cy, z))
    ring = []
    for i in range(segments):
        ang = (2.0 * math.pi * i) / segments
        ring.append(bm.verts.new((cx + math.cos(ang) * radius, cy + math.sin(ang) * radius, z)))
    for i in range(segments):
        ni = (i + 1) % segments
        bm.faces.new((center, ring[i], ring[ni]))


def add_polyline_ribbon(bm: bmesh.types.BMesh, pts: list[tuple[float, float]], width: float, z: float, add_caps: bool = True) -> None:
    if len(pts) < 2:
        return
    hw = width * 0.5
    for i in range(len(pts) - 1):
        x1, y1 = pts[i]
        x2, y2 = pts[i + 1]
        dx, dy = x2 - x1, y2 - y1
        seg_len = math.hypot(dx, dy)
        if seg_len < 0.05:
            continue
        nx, ny = -dy / seg_len * hw, dx / seg_len * hw
        v0 = bm.verts.new((x1 - nx, y1 - ny, z))
        v1 = bm.verts.new((x2 - nx, y2 - ny, z))
        v2 = bm.verts.new((x2 + nx, y2 + ny, z))
        v3 = bm.verts.new((x1 + nx, y1 + ny, z))
        bm.faces.new((v0, v1, v2, v3))

    if add_caps:
        for idx in range(len(pts)):
            if idx == 0 or idx == len(pts) - 1 or len(pts) > 2:
                add_disc(bm, pts[idx][0], pts[idx][1], hw, z, segments=10)


def finish_object(name: str, bm: bmesh.types.BMesh, mat: bpy.types.Material, collection: bpy.types.Collection) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    collection.objects.link(obj)
    return obj


def get_road_width(tags: dict) -> float:
    hw = tags.get("highway", "")
    try:
        lanes = int(tags.get("lanes", "0"))
    except ValueError:
        lanes = 0

    if hw in ("footway", "path", "pedestrian", "cycleway", "steps"):
        return 2.6
    if hw == "service":
        return 5.0
    if hw in ("primary", "secondary", "tertiary"):
        if lanes >= 4:
            return 13.0
        if lanes == 3:
            return 10.5
        return 8.5
    if lanes >= 3:
        return 10.0
    return 7.4


def build() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.display.shading.color_type = "MATERIAL"

    col_vias = bpy.data.collections.new("01_Vias_Y_Suelo")
    col_parques = bpy.data.collections.new("02_Parques_Y_Canchas")
    col_hitos = bpy.data.collections.new("03_Hitos_Castilla")
    col_manzanas = bpy.data.collections.new("04_Manzanas_Residenciales")
    col_urbano = bpy.data.collections.new("05_Mobiliario_SITP_Y_Arboles")
    for c in (col_vias, col_parques, col_hitos, col_manzanas, col_urbano):
        bpy.context.scene.collection.children.link(c)

    mat_ground = make_material("Concreto_Urbano", (0.44, 0.43, 0.41), roughness=0.92)
    mat_asphalt = make_material("Asfalto_Bogota", (0.13, 0.14, 0.16), roughness=0.86)
    mat_parking = make_material("Asfalto_Parqueadero", (0.19, 0.20, 0.22), roughness=0.88)
    mat_lines = make_material("Pintura_Vial_Amarilla", (0.90, 0.70, 0.14), roughness=0.6)
    mat_sidewalk = make_material("Anden_Tableta", (0.58, 0.56, 0.53), roughness=0.88)
    mat_footpath = make_material("Sendero_Adoquin", (0.56, 0.38, 0.29), roughness=0.88)
    mat_grass = make_material("Pasto_Parque", (0.17, 0.36, 0.14), roughness=0.95)
    mat_court = make_material("Cancha_Azul", (0.15, 0.33, 0.52), roughness=0.78)
    mat_brick_red = make_material("Ladrillo_Bogotano", (0.56, 0.23, 0.15), roughness=0.85)
    mat_brick_ochre = make_material("Ladrillo_Ocre", (0.63, 0.42, 0.25), roughness=0.85)
    mat_plaster = make_material("Fachada_Crema", (0.77, 0.75, 0.70), roughness=0.82)
    mat_window = make_material("Vidrio_Oscuro", (0.07, 0.11, 0.16), roughness=0.18, metallic=0.35)
    mat_shutter = make_material("Reja_Comercial", (0.24, 0.26, 0.30), roughness=0.55, metallic=0.6)
    mat_cai_green = make_material("Policia_Verde", (0.05, 0.36, 0.18), roughness=0.5)
    mat_cai_white = make_material("Policia_Blanco", (0.90, 0.92, 0.90), roughness=0.65)
    mat_market = make_material("Supermercado_Verde", (0.09, 0.42, 0.22), roughness=0.6)
    mat_sitp_blue = make_material("SITP_Azul", (0.06, 0.28, 0.62), roughness=0.45)
    mat_trunk = make_material("Tronco_Arbol", (0.28, 0.19, 0.12), roughness=0.92)
    mat_leaves = make_material("Copa_Arbol", (0.13, 0.32, 0.11), roughness=0.9)
    mat_pole = make_material("Poste_Concreto", (0.42, 0.43, 0.45), roughness=0.7, metallic=0.3)

    with open(OSM_PATH, "r", encoding="utf-8") as f:
        osm = json.load(f)

    elements = osm["elements"]
    nodes = {e["id"]: to_xy(e["lat"], e["lon"]) for e in elements if e["type"] == "node"}

    bm_ground = bmesh.new()
    w_total = (BOUNDS_X[1] - BOUNDS_X[0]) + 140.0
    h_total = (BOUNDS_Y[1] - BOUNDS_Y[0]) + 140.0
    cx_total = (BOUNDS_X[0] + BOUNDS_X[1]) * 0.5
    cy_total = (BOUNDS_Y[0] + BOUNDS_Y[1]) * 0.5
    add_box(bm_ground, cx_total, cy_total, -0.7, -0.10, w_total, h_total)
    finish_object("Terreno_Base-col", bm_ground, mat_ground, col_vias)

    bm_roads = bmesh.new()
    bm_lines = bmesh.new()
    bm_paths = bmesh.new()
    bm_grass = bmesh.new()
    bm_courts = bmesh.new()
    bm_parking = bmesh.new()
    bm_sidewalks = bmesh.new()

    bm_cai_green = bmesh.new()
    bm_cai_white = bmesh.new()
    bm_markets = bmesh.new()
    bm_school = bmesh.new()
    bm_brick_red = bmesh.new()
    bm_brick_ochre = bmesh.new()
    bm_plaster = bmesh.new()
    bm_windows = bmesh.new()
    bm_shutters = bmesh.new()

    bm_sitp = bmesh.new()
    bm_trunks = bmesh.new()
    bm_leaves = bmesh.new()
    bm_poles = bmesh.new()

    road_segments: list[tuple[float, float, float, float, float, str, dict]] = []
    exclusion_polys: list[list[tuple[float, float]]] = []
    park_polys: list[list[tuple[float, float]]] = []

    for e in elements:
        if e["type"] != "way" or "tags" not in e:
            continue
        pts = [nodes[nid] for nid in e.get("nodes", []) if nid in nodes]
        if len(pts) < 2 or not in_bounds(pts):
            continue
        tags = e["tags"]

        if "highway" in tags:
            hw = tags["highway"]
            w = get_road_width(tags)
            chains = clip_polyline_to_box(
                pts,
                BOUNDS_X[0] - 40.0, BOUNDS_X[1] + 40.0,
                BOUNDS_Y[0] - 40.0, BOUNDS_Y[1] + 40.0,
            )
            for chain in chains:
                if hw in ("footway", "path", "pedestrian", "cycleway", "steps"):
                    add_polyline_ribbon(bm_paths, chain, w, 0.03, add_caps=True)
                else:
                    add_polyline_ribbon(bm_roads, chain, w, 0.0, add_caps=True)
                    if hw in ("primary", "secondary", "tertiary") and w >= 8.4:
                        add_polyline_ribbon(bm_lines, chain, 0.16, 0.02, add_caps=False)
                for i in range(len(chain) - 1):
                    road_segments.append((chain[i][0], chain[i][1], chain[i + 1][0], chain[i + 1][1], w * 0.5, hw, tags))
            continue

        if len(pts) < 3:
            continue

        if tags.get("amenity") == "police" or "cai" in tags.get("name", "").lower():
            exclusion_polys.append(pts)
            cx = sum(p[0] for p in pts) / len(pts)
            cy = sum(p[1] for p in pts) / len(pts)
            add_box(bm_sidewalks, cx, cy, -0.10, 0.16, 17.0, 17.0)
            add_extruded_polygon(bm_cai_white, pts, 0.16, 1.35)
            add_extruded_polygon(bm_windows, pts, 1.35, 2.85)
            add_extruded_polygon(bm_cai_green, pts, 2.85, 3.95)
            add_box(bm_cai_white, cx, cy, 3.95, 4.25, 13.0, 13.0)
            continue

        if tags.get("shop") == "supermarket" or tags.get("building") == "commercial":
            exclusion_polys.append(pts)
            add_extruded_polygon(bm_plaster, pts, -0.10, 5.4)
            add_extruded_polygon(bm_markets, pts, 5.4, 7.2)
            add_polygon_windows(bm_windows, pts, 2, floor_h=2.7)
            continue

        if tags.get("amenity") == "school" or tags.get("building") == "school":
            exclusion_polys.append(pts)
            if "building" in tags:
                add_extruded_polygon(bm_school, pts, 0.10, 10.2)
                add_polygon_windows(bm_windows, pts, 3, floor_h=3.2)
            else:
                add_extruded_polygon(bm_sidewalks, pts, -0.10, 0.08)
                cx = sum(p[0] for p in pts) / len(pts)
                cy = sum(p[1] for p in pts) / len(pts)
                sch_ang = math.radians(-28.0)
                add_box(bm_school, cx - 8.0, cy - 22.0, 0.08, 10.0, 54.0, 11.5, angle=sch_ang)
                add_box(bm_school, cx + 16.0, cy + 12.0, 0.08, 10.0, 48.0, 11.5, angle=sch_ang)
                add_box(bm_courts, cx + 2.0, cy - 5.0, 0.08, 0.12, 28.0, 16.0, angle=sch_ang)
            continue

        if tags.get("leisure") == "pitch":
            exclusion_polys.append(pts)
            add_extruded_polygon(bm_courts, pts, -0.10, 0.04)
            continue

        if tags.get("leisure") in ("park", "playground", "garden") or tags.get("landuse") in ("grass", "recreation_ground"):
            exclusion_polys.append(pts)
            park_polys.append(pts)
            add_extruded_polygon(bm_grass, pts, -0.10, -0.02)
            continue

        if tags.get("amenity") in ("parking", "parking_space"):
            exclusion_polys.append(pts)
            add_extruded_polygon(bm_parking, pts, -0.10, -0.01)
            continue

        if "building" in tags:
            exclusion_polys.append(pts)
            try:
                levels = int(tags.get("building:levels", "0"))
            except ValueError:
                levels = 0
            if levels <= 0:
                levels = 3 if ("shop" in tags or "amenity" in tags) else 2
            h = max(3.4, levels * 3.0)
            target_bm = bm_brick_red if levels >= 6 or (hash(e["id"]) % 2 == 0) else bm_brick_ochre
            add_extruded_polygon(target_bm, pts, -0.10, h)
            add_polygon_windows(bm_windows, pts, min(levels, 15), floor_h=3.0)

    # Reserva exacta del frente norte de Calle 8B entre Cra 78 y # 77-32 para Clinica Michel Beltran y locales vecinos reales.
    _c8b_ax, _c8b_ay = 173.180, -139.590
    _c8b_bx, _c8b_by = 226.390, -165.960
    _c8b_len = math.hypot(_c8b_bx - _c8b_ax, _c8b_by - _c8b_ay)
    _ux, _uy = (_c8b_bx - _c8b_ax) / _c8b_len, (_c8b_by - _c8b_ay) / _c8b_len
    _nx, _ny = -_uy, _ux
    exclusion_polys.append([
        (_c8b_ax + _ux * 8.70 + _nx * 4.20, _c8b_ay + _uy * 8.70 + _ny * 4.20),
        (_c8b_ax + _ux * 31.45 + _nx * 4.20, _c8b_ay + _uy * 31.45 + _ny * 4.20),
        (_c8b_ax + _ux * 31.45 + _nx * 13.45, _c8b_ay + _uy * 31.45 + _ny * 13.45),
        (_c8b_ax + _ux * 8.70 + _nx * 13.45, _c8b_ay + _uy * 8.70 + _ny * 13.45),
    ])

    # Reserva exacta en Calle 8F esquina oriental con Peatonal Cra 79C para la casa de arriendo de Stiven y su vecino derecho real.
    _c8f_ax, _c8f_ay = -66.40, 153.20
    _c8f_bx, _c8f_by = 12.40, 94.50
    _c8f_len = math.hypot(_c8f_bx - _c8f_ax, _c8f_by - _c8f_ay)
    _fux, _fuy = (_c8f_bx - _c8f_ax) / _c8f_len, (_c8f_by - _c8f_ay) / _c8f_len
    _fnx, _fny = -_fuy, _fux
    exclusion_polys.append([
        (_c8f_ax + _fux * 3.10 + _fnx * 4.00, _c8f_ay + _fuy * 3.10 + _fny * 4.00),
        (_c8f_ax + _fux * 20.55 + _fnx * 4.00, _c8f_ay + _fuy * 20.55 + _fny * 4.00),
        (_c8f_ax + _fux * 20.55 + _fnx * 16.60, _c8f_ay + _fuy * 20.55 + _fny * 16.60),
        (_c8f_ax + _fux * 3.10 + _fnx * 16.60, _c8f_ay + _fuy * 3.10 + _fny * 16.60),
    ])

    CELL = 20.0
    road_grid: dict[tuple[int, int], list[tuple[float, float, float, float, float]]] = {}
    for ax, ay, bx, by, hrw, _hw, _t in road_segments:
        ix0, ix1 = int(math.floor((min(ax, bx) - 18.0) / CELL)), int(math.floor((max(ax, bx) + 18.0) / CELL))
        iy0, iy1 = int(math.floor((min(ay, by) - 18.0) / CELL)), int(math.floor((max(ay, by) + 18.0) / CELL))
        for gx in range(ix0, ix1 + 1):
            for gy in range(iy0, iy1 + 1):
                road_grid.setdefault((gx, gy), []).append((ax, ay, bx, by, hrw))

    def is_clear_of_roads(px: float, py: float, extra_margin: float) -> bool:
        bucket = road_grid.get((int(math.floor(px / CELL)), int(math.floor(py / CELL))), ())
        for ax, ay, bx, by, hrw in bucket:
            req = hrw + extra_margin
            if dist_point_to_seg_sq(px, py, ax, ay, bx, by) < req * req:
                return False
        return True

    def in_any_exclusion(px: float, py: float) -> bool:
        for poly in exclusion_polys:
            if point_in_poly(px, py, poly):
                return True
        return False

    rng = random.Random(20261108)
    placed_houses: list[tuple[float, float, float]] = []

    for ax, ay, bx, by, hrw, hw, tags in road_segments:
        if hw not in ("residential", "tertiary"):
            continue
        dx, dy = bx - ax, by - ay
        seg_len = math.hypot(dx, dy)
        if seg_len < 10.0:
            continue
        ux, uy = dx / seg_len, dy / seg_len
        nx, ny = -uy, ux
        angle = math.atan2(uy, ux)

        lot_w = 6.4
        lot_d = 10.5
        steps = int(seg_len // 6.8)
        for s in range(steps):
            t_pos = 3.6 + s * 6.8
            if t_pos > seg_len - 3.6:
                continue
            bx_base = ax + ux * t_pos
            by_base = ay + uy * t_pos

            for side in (-1.0, 1.0):
                offset = hrw + 2.3 + lot_d * 0.5
                hcx = bx_base + nx * side * offset
                hcy = by_base + ny * side * offset
                if not (BOUNDS_X[0] <= hcx <= BOUNDS_X[1] and BOUNDS_Y[0] <= hcy <= BOUNDS_Y[1]):
                    continue

                ca, sa = math.cos(angle), math.sin(angle)
                corners_ok = True
                for lx in (-lot_w * 0.48, 0.0, lot_w * 0.48):
                    for ly in (-lot_d * 0.48, 0.0, lot_d * 0.48):
                        wx = hcx + lx * ca - ly * sa
                        wy = hcy + lx * sa + ly * ca
                        if not is_clear_of_roads(wx, wy, 1.9) or in_any_exclusion(wx, wy):
                            corners_ok = False
                            break
                    if not corners_ok:
                        break
                if not corners_ok:
                    continue

                too_close = False
                for ox, oy, min_d in placed_houses:
                    if (hcx - ox) ** 2 + (hcy - oy) ** 2 < min_d * min_d:
                        too_close = True
                        break
                if too_close:
                    continue

                placed_houses.append((hcx, hcy, 6.1))

                scx = bx_base + nx * side * (hrw + 1.15)
                scy = by_base + ny * side * (hrw + 1.15)
                add_box(bm_sidewalks, scx, scy, -0.10, 0.14, lot_w + 0.5, 2.3, angle=angle)
                add_box(bm_sidewalks, hcx, hcy, -0.10, 0.14, lot_w + 0.4, lot_d + 0.4, angle=angle)

                floors = rng.choices([2, 3, 4], weights=[35, 50, 15])[0]
                height = floors * 2.95
                style = rng.random()
                wall_bm = bm_brick_red if style < 0.52 else (bm_brick_ochre if style < 0.82 else bm_plaster)
                add_box(wall_bm, hcx, hcy, 0.14, height, lot_w, lot_d, angle=angle)
                add_box(wall_bm, hcx, hcy, height, height + 0.75, lot_w + 0.12, lot_d + 0.12, angle=angle)

                front_dist = lot_d * 0.5 + 0.04
                fx = hcx - nx * side * front_dist
                fy = hcy - ny * side * front_dist
                add_box(bm_shutters, fx, fy, 0.18, 2.45, lot_w * 0.62, 0.10, angle=angle)
                for fl in range(1, floors):
                    wz0 = fl * 2.95 + 0.85
                    add_box(bm_windows, fx, fy, wz0, wz0 + 1.25, lot_w * 0.72, 0.10, angle=angle)

    for e in elements:
        if e["type"] != "node" or "tags" not in e:
            continue
        t = e["tags"]
        if t.get("highway") == "bus_stop" or t.get("public_transport") == "platform":
            sx, sy = to_xy(e["lat"], e["lon"])
            if BOUNDS_X[0] <= sx <= BOUNDS_X[1] and BOUNDS_Y[0] <= sy <= BOUNDS_Y[1]:
                add_box(bm_sitp, sx, sy, -0.10, 2.85, 0.42, 0.16)
                add_box(bm_cai_white, sx, sy, 2.35, 2.80, 0.45, 0.18)

    placed_poles: list[tuple[float, float]] = []
    for ax, ay, bx, by, hrw, hw, tags in road_segments:
        if hw not in ("tertiary", "residential"):
            continue
        spacing = 28.0 if hw == "tertiary" else 36.0
        seg_len = math.hypot(bx - ax, by - ay)
        if seg_len < 18.0:
            continue
        ux, uy = (bx - ax) / seg_len, (by - ay) / seg_len
        nx, ny = -uy, ux
        steps = int(seg_len // spacing) + 1
        for s in range(steps):
            d = 7.0 + s * spacing
            if d > seg_len - 4.0:
                continue
            px = ax + ux * d + nx * (hrw + 0.9)
            py = ay + uy * d + ny * (hrw + 0.9)
            if not is_clear_of_roads(px, py, 0.4) or in_any_exclusion(px, py):
                continue
            if any((px - ox) ** 2 + (py - oy) ** 2 < 484.0 for ox, oy in placed_poles):
                continue
            placed_poles.append((px, py))
            add_box(bm_poles, px, py, -0.10, 7.2, 0.22, 0.22)
            arm_x = px - nx * 0.9
            arm_y = py - ny * 0.9
            add_box(bm_poles, arm_x, arm_y, 7.0, 7.22, 1.8, 0.18, angle=math.atan2(ny, nx))

    for poly in park_polys:
        xs = [p[0] for p in poly]
        ys = [p[1] for p in poly]
        min_x, max_x, min_y, max_y = min(xs), max(xs), min(ys), max(ys)
        area_est = (max_x - min_x) * (max_y - min_y)
        count = min(90, max(4, int(area_est / 260.0)))
        for _ in range(count * 2):
            if count <= 0:
                break
            tx = rng.uniform(min_x, max_x)
            ty = rng.uniform(min_y, max_y)
            if point_in_poly(tx, ty, poly) and is_clear_of_roads(tx, ty, 2.4):
                th = rng.uniform(4.2, 6.8)
                cw = rng.uniform(2.8, 4.4)
                add_box(bm_trunks, tx, ty, -0.10, th * 0.48, 0.36, 0.36)
                add_box(bm_leaves, tx, ty, th * 0.40, th, cw, cw, angle=rng.uniform(0.0, 1.5))
                count -= 1

    finish_object("Asfalto_Vias-col", bm_roads, mat_asphalt, col_vias)
    finish_object("Lineas_Viales", bm_lines, mat_lines, col_vias)
    finish_object("Senderos_Peatonales-col", bm_paths, mat_footpath, col_parques)
    finish_object("Zonas_Verdes-col", bm_grass, mat_grass, col_parques)
    finish_object("Canchas_Deportivas-col", bm_courts, mat_court, col_parques)
    finish_object("Parqueaderos-col", bm_parking, mat_parking, col_vias)
    finish_object("Andenes-col", bm_sidewalks, mat_sidewalk, col_vias)

    finish_object("CAI_Castilla_Verde-col", bm_cai_green, mat_cai_green, col_hitos)
    finish_object("CAI_Castilla_Base-col", bm_cai_white, mat_cai_white, col_hitos)
    finish_object("Supermercados_Carulla_Zapatoca-col", bm_markets, mat_market, col_hitos)
    finish_object("Colegio_Castilla-col", bm_school, mat_brick_ochre, col_hitos)

    finish_object("Casas_Ladrillo_Rojo-col", bm_brick_red, mat_brick_red, col_manzanas)
    finish_object("Casas_Ladrillo_Ocre-col", bm_brick_ochre, mat_brick_ochre, col_manzanas)
    finish_object("Edificios_Fachada_Clara-col", bm_plaster, mat_plaster, col_manzanas)
    finish_object("Ventanas_Edificios", bm_windows, mat_window, col_manzanas)
    finish_object("Rejas_Y_Garajes", bm_shutters, mat_shutter, col_manzanas)

    finish_object("Paraderos_SITP-col", bm_sitp, mat_sitp_blue, col_urbano)
    finish_object("Troncos_Arboles-col", bm_trunks, mat_trunk, col_urbano)
    finish_object("Copas_Arboles", bm_leaves, mat_leaves, col_urbano)
    finish_object("Postes_Alumbrado-col", bm_poles, mat_pole, col_urbano)

    os.makedirs(os.path.dirname(BLEND_OUT), exist_ok=True)
    os.makedirs(os.path.dirname(GLB_OUT), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_OUT)
    bpy.ops.export_scene.gltf(filepath=GLB_OUT, export_format="GLB", export_apply=True)
    print(f"SUCCESS: Houses={len(placed_houses)} | Saved {BLEND_OUT} and {GLB_OUT}")


if __name__ == "__main__":
    build()
