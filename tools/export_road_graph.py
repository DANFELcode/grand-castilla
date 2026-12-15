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

BOUNDS_X = (-450.0, 320.0)
BOUNDS_Z = (-320.0, 430.0)


def to_godot_xz(lat: float, lon: float) -> tuple[float, float]:
    bx = (lon - ORIGIN_LON) * M_PER_DEG_LON
    by = (lat - ORIGIN_LAT) * M_PER_DEG_LAT
    return round(bx, 2), round(-by, 2)


def main() -> None:
    with open(OSM_PATH, "r", encoding="utf-8") as f:
        osm = json.load(f)

    elements = osm["elements"]
    raw_nodes = {e["id"]: to_godot_xz(e["lat"], e["lon"]) for e in elements if e["type"] == "node"}

    used_nodes: dict[int, list[float]] = {}
    adj: dict[int, set[int]] = {}
    next_synth_id = -1

    drivable_types = {"primary", "secondary", "tertiary", "residential"}
    minimap_types = {"primary", "secondary", "tertiary", "residential", "unclassified", "service", "living_street"}
    minimap_segments: list[list[float]] = []
    road_count = 0

    def add_directed_edge(a: int, b: int) -> None:
        adj.setdefault(a, set()).add(b)

    for e in elements:
        if e["type"] != "way" or "tags" not in e:
            continue
        tags = e["tags"]
        hw = tags.get("highway", "")
        nids = [nid for nid in e.get("nodes", []) if nid in raw_nodes]
        if len(nids) < 2:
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

        added_any = False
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

            # Subdivide long straight streets every ~30m so traffic spawns evenly on Calle 8, Cr 78, Cr 80
            pieces = max(1, int(seg_len // 30.0))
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
                    add_directed_edge(u, v)
                elif reverse_only:
                    add_directed_edge(v, u)
                else:
                    add_directed_edge(u, v)
                    add_directed_edge(v, u)
            added_any = True
        if added_any:
            road_count += 1

    id_to_idx = {nid: idx for idx, nid in enumerate(used_nodes.keys())}
    nodes_list = [used_nodes[nid] for nid in used_nodes.keys()]
    neighbors_list = [
        [id_to_idx[nb] for nb in sorted(adj.get(nid, set())) if nb in id_to_idx]
        for nid in used_nodes.keys()
    ]

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump({"nodes": nodes_list, "neighbors": neighbors_list, "minimap_segments": minimap_segments}, f)

    print(f"Exported directed road graph: {len(nodes_list)} nodes, {len(minimap_segments)} minimap segs -> {OUT_PATH}")


if __name__ == "__main__":
    main()
