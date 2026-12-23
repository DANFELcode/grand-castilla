import json
import math
import os

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OSM_PATH = os.path.join(PROJECT_ROOT, "assets", "references", "castilla_osm.json")
OUT_PATH = os.path.join(PROJECT_ROOT, "data", "castilla_roads.json")

ORIGIN_LAT = 4.64160
ORIGIN_LON = -74.14220
M_PER_DEG_LAT = 110574.0
M_PER_DEG_LON = 111320.0 * math.cos(math.radians(ORIGIN_LAT))

# Coincide con el area asfaltada real de build_castilla_blender.py (sin salirse a los muros perimetrales).
BOUNDS_X = (-490.0, 370.0)
BOUNDS_Z = (-360.0, 470.0)


def to_godot_xz(lat: float, lon: float) -> tuple[float, float]:
    bx = (lon - ORIGIN_LON) * M_PER_DEG_LON
    by = (lat - ORIGIN_LAT) * M_PER_DEG_LAT
    return round(bx, 2), round(-by, 2)


def get_road_width(tags: dict) -> float:
    hw = tags.get("highway", "")
    try:
        lanes = int(tags.get("lanes", "0"))
    except ValueError:
        lanes = 0
    if hw in ("primary", "secondary", "tertiary"):
        if lanes >= 4:
            return 13.0
        if lanes == 3:
            return 10.5
        return 8.5
    if lanes >= 3:
        return 10.0
    return 7.4


def prune_graph(adj: dict[int, set[int]]) -> set[int]:
    """Elimina recursivamente callejones sin salida (grado <= 1), pozos sin salida y fuentes aisladas."""
    active = set(adj.keys())
    changed = True
    while changed:
        changed = False
        in_map: dict[int, set[int]] = {u: set() for u in active}
        for u in active:
            for v in adj.get(u, ()):
                if v in active and v != u:
                    in_map[v].add(u)

        to_remove = set()
        for u in active:
            outs = {v for v in adj.get(u, ()) if v in active and v != u}
            ins = in_map[u]
            undir = outs | ins
            # Sin salida hacia adelante, sin entrada, o callejon cerrado donde la unica salida es devolverse 180° en U:
            if len(outs) == 0 or len(ins) == 0 or len(undir) <= 1:
                to_remove.add(u)
            elif len(outs) == 1 and outs == ins:
                # Nodo punta de callejon bidireccional: entrar obliga a giro en U de 180° contra las casas.
                to_remove.add(u)

        if to_remove:
            active -= to_remove
            changed = True
    return active


def main() -> None:
    with open(OSM_PATH, "r", encoding="utf-8") as f:
        osm = json.load(f)

    elements = osm["elements"]
    raw_nodes = {e["id"]: to_godot_xz(e["lat"], e["lon"]) for e in elements if e["type"] == "node"}

    used_nodes: dict[int, list[float]] = {}
    adj: dict[int, set[int]] = {}
    edge_meta: dict[tuple[int, int], tuple[float, bool, bool]] = {}
    next_synth_id = -1

    drivable_types = {"primary", "secondary", "tertiary", "residential"}
    avenue_types = {"primary", "secondary", "tertiary"}
    minimap_types = {"primary", "secondary", "tertiary", "residential", "unclassified", "service", "living_street"}
    footpath_types = {"footway", "path", "pedestrian", "cycleway"}
    minimap_segments: list[list[float]] = []

    # Red peatonal dedicada de senderos de parques y alamedas/peatonales + poligonos reales de parques (sin separadores viales).
    ped_coords: list[list[float]] = []
    ped_adj: dict[int, set[int]] = {}
    ped_grid: dict[tuple[int, int], list[int]] = {}
    park_zones: list[dict] = []

    def get_or_add_ped_node(px: float, pz: float) -> int:
        gx, gz = int(round(px / 2.5)), int(round(pz / 2.5))
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                for idx in ped_grid.get((gx + dx, gz + dz), ()):
                    ox, oz = ped_coords[idx]
                    if (ox - px) ** 2 + (oz - pz) ** 2 <= 3.24:  # Snap <= 1.8m para unir cruces de senderos del parque
                        return idx
        new_idx = len(ped_coords)
        ped_coords.append([round(px, 2), round(pz, 2)])
        ped_grid.setdefault((gx, gz), []).append(new_idx)
        ped_adj.setdefault(new_idx, set())
        return new_idx

    def add_directed_edge(a: int, b: int, width: float, is_oneway: bool, is_avenue: bool) -> None:
        adj.setdefault(a, set()).add(b)
        adj.setdefault(b, set())
        prev = edge_meta.get((a, b))
        if prev is None or width > prev[0]:
            edge_meta[(a, b)] = (width, is_oneway, is_avenue)

    for e in elements:
        if e["type"] != "way" or "tags" not in e:
            continue
        tags = e["tags"]
        hw = tags.get("highway", "")
        nids = [nid for nid in e.get("nodes", []) if nid in raw_nodes]
        if len(nids) < 2:
            continue

        # 0a) Poligonos reales de parques (excluye separadores viales angostos con landuse=grass).
        if len(nids) >= 3 and (
            tags.get("leisure") in ("park", "playground", "garden")
            or tags.get("landuse") == "recreation_ground"
        ):
            pts = [raw_nodes[nid] for nid in nids]
            cx = sum(p[0] for p in pts) / len(pts)
            cz = sum(p[1] for p in pts) / len(pts)
            if BOUNDS_X[0] <= cx <= BOUNDS_X[1] and BOUNDS_Z[0] <= cz <= BOUNDS_Z[1]:
                area = 0.5 * abs(
                    sum(
                        pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1]
                        for i in range(len(pts))
                    )
                )
                cxx = sum((p[0] - cx) ** 2 for p in pts) / len(pts)
                czz = sum((p[1] - cz) ** 2 for p in pts) / len(pts)
                cxz = sum((p[0] - cx) * (p[1] - cz) for p in pts) / len(pts)
                tr = cxx + czz
                disc = math.sqrt(max(0.0, (tr * tr) * 0.25 - max(0.0, cxx * czz - cxz * cxz)))
                minor_span = 2.0 * math.sqrt(max(0.0, tr * 0.5 - disc))
                if area >= 280.0 and minor_span >= 13.0:
                    xs = [p[0] for p in pts]
                    zs = [p[1] for p in pts]
                    park_zones.append(
                        {
                            "center": [round(cx, 2), round(cz, 2)],
                            "bbox": [round(min(xs), 2), round(min(zs), 2), round(max(xs), 2), round(max(zs), 2)],
                            "poly": [[round(p[0], 2), round(p[1], 2)] for p in pts],
                        }
                    )

        # 0b) Senderos peatonales reales de parques y alamedas (Senderos_Peatonales-col).
        if hw in footpath_types:
            for i in range(len(nids) - 1):
                ax, az = raw_nodes[nids[i]]
                bx, bz = raw_nodes[nids[i + 1]]
                if not (BOUNDS_X[0] <= ax <= BOUNDS_X[1] and BOUNDS_Z[0] <= az <= BOUNDS_Z[1]):
                    continue
                if not (BOUNDS_X[0] <= bx <= BOUNDS_X[1] and BOUNDS_Z[0] <= bz <= BOUNDS_Z[1]):
                    continue
                slen = math.hypot(bx - ax, bz - az)
                if slen < 1.8:
                    continue
                pieces_p = max(1, int(slen // 22.0))
                prev_pi = get_or_add_ped_node(ax, az)
                for k in range(1, pieces_p + 1):
                    t_p = k / pieces_p
                    cur_pi = get_or_add_ped_node(ax + (bx - ax) * t_p, az + (bz - az) * t_p)
                    if cur_pi != prev_pi:
                        ped_adj[prev_pi].add(cur_pi)
                        ped_adj[cur_pi].add(prev_pi)
                        prev_pi = cur_pi
            continue

        if hw in minimap_types:
            for i in range(len(nids) - 1):
                ax, az = raw_nodes[nids[i]]
                bx, bz = raw_nodes[nids[i + 1]]
                if (-510.0 <= ax <= 410.0 and -400.0 <= az <= 500.0) or (-510.0 <= bx <= 410.0 and -400.0 <= bz <= 500.0):
                    minimap_segments.append([ax, az, bx, bz])

        if hw not in drivable_types:
            continue

        is_roundabout = tags.get("junction") == "roundabout"
        oneway = tags.get("oneway", "")
        forward_only = is_roundabout or oneway in ("yes", "1", "true")
        reverse_only = oneway == "-1"
        is_oneway = forward_only or reverse_only
        width = get_road_width(tags)
        is_avenue = (hw in avenue_types) and (width >= 8.4)

        for i in range(len(nids) - 1):
            a, b = nids[i], nids[i + 1]
            ax, az = raw_nodes[a]
            bx, bz = raw_nodes[b]
            if not (BOUNDS_X[0] <= ax <= BOUNDS_X[1] and BOUNDS_Z[0] <= az <= BOUNDS_Z[1]):
                continue
            if not (BOUNDS_X[0] <= bx <= BOUNDS_X[1] and BOUNDS_Z[0] <= bz <= BOUNDS_Z[1]):
                continue
            seg_len = math.hypot(bx - ax, bz - az)
            if seg_len < 1.5:
                continue

            used_nodes[a] = [ax, az]
            used_nodes[b] = [bx, bz]

            pieces = max(1, int(seg_len // 28.0))
            chain = [a]
            for k in range(1, pieces):
                t = k / pieces
                sid = next_synth_id
                next_synth_id -= 1
                used_nodes[sid] = [round(ax + (bx - ax) * t, 2), round(az + (bz - az) * t, 2)]
                chain.append(sid)
            chain.append(b)

            for k in range(len(chain) - 1):
                u, v = chain[k], chain[k + 1]
                if forward_only:
                    add_directed_edge(u, v, width, is_oneway, is_avenue)
                elif reverse_only:
                    add_directed_edge(v, u, width, is_oneway, is_avenue)
                else:
                    add_directed_edge(u, v, width, is_oneway, is_avenue)
                    add_directed_edge(v, u, width, is_oneway, is_avenue)

    # 1) Poda todos los callejones cerrados para que ningun vehiculo tenga que dar vuelta en U contra las casas.
    valid_nodes = prune_graph(adj)

    # 2) Subgrafo exclusivo de avenidas principales sin salida cerrada para buses SITP de 11.4m.
    bus_adj: dict[int, set[int]] = {}
    for u in valid_nodes:
        for v in adj.get(u, ()):
            if v in valid_nodes and edge_meta.get((u, v), (7.4, False, False))[2]:
                bus_adj.setdefault(u, set()).add(v)
                bus_adj.setdefault(v, set())
    valid_bus_nodes = prune_graph(bus_adj)

    ordered_nids = [nid for nid in used_nodes.keys() if nid in valid_nodes]
    id_to_idx = {nid: idx for idx, nid in enumerate(ordered_nids)}

    # Calcula grado no dirigido real para marcar intersecciones (3+ vias convergentes).
    undir_deg: dict[int, set[int]] = {nid: set() for nid in ordered_nids}
    for u in ordered_nids:
        for v in adj.get(u, ()):
            if v in id_to_idx and v != u:
                undir_deg[u].add(v)
                undir_deg[v].add(u)

    nodes_list = [used_nodes[nid] for nid in ordered_nids]
    is_intersection_list = [len(undir_deg[nid]) >= 3 for nid in ordered_nids]
    neighbors_list: list[list[int]] = []
    widths_list: list[list[float]] = []
    oneway_list: list[list[bool]] = []
    bus_ok_list: list[list[bool]] = []
    bus_edge_count = 0

    for u in ordered_nids:
        nbs_sorted = [v for v in sorted(adj.get(u, set())) if v in id_to_idx and v != u]
        nb_indices = []
        nb_widths = []
        nb_oneways = []
        nb_bus = []
        for v in nbs_sorted:
            w, ow, av = edge_meta.get((u, v), (7.4, False, False))
            is_bus = av and (u in valid_bus_nodes) and (v in valid_bus_nodes)
            if is_bus:
                bus_edge_count += 1
            nb_indices.append(id_to_idx[v])
            nb_widths.append(round(w, 1))
            nb_oneways.append(bool(ow))
            nb_bus.append(bool(is_bus))
        neighbors_list.append(nb_indices)
        widths_list.append(nb_widths)
        oneway_list.append(nb_oneways)
        bus_ok_list.append(nb_bus)

    ped_neighbors_list = [sorted(ped_adj.get(i, set())) for i in range(len(ped_coords))]

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump(
            {
                "nodes": nodes_list,
                "neighbors": neighbors_list,
                "edge_widths": widths_list,
                "edge_oneway": oneway_list,
                "edge_bus_ok": bus_ok_list,
                "is_intersection": is_intersection_list,
                "minimap_segments": minimap_segments,
                "ped_nodes": ped_coords,
                "ped_neighbors": ped_neighbors_list,
                "park_zones": park_zones,
            },
            f,
        )

    print(
        f"Exported smart road graph: {len(nodes_list)} loop nodes (pruned {len(used_nodes) - len(nodes_list)} dead-end nodes), "
        f"{sum(is_intersection_list)} intersections, {len(valid_bus_nodes)} SITP avenue nodes ({bus_edge_count} bus edges), "
        f"{len(ped_coords)} park/footpath nodes, {len(park_zones)} real parks"
    )


if __name__ == "__main__":
    main()
