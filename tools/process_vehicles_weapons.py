import math
import os
import bpy
from mathutils import Vector

PROJECT_ROOT = r"c:\Users\Daniel Felipe\Documents\Daniel\Proyectos\GTA castilla\grand-castilla"
VEH_RAW = os.path.join(PROJECT_ROOT, "assets", "vehicles_raw")
WEAP_RAW = os.path.join(PROJECT_ROOT, "assets", "weapons_raw")
VEH_OUT = os.path.join(PROJECT_ROOT, "assets", "vehicles")
WEAP_OUT = os.path.join(PROJECT_ROOT, "assets", "weapons")
PREVIEW_PNG = r"C:\Users\Daniel Felipe\.gemini\antigravity\brain\999e6768-9ca1-4612-9ebf-52b9ca09f08c\vehicles_weapons_preview.png"

os.makedirs(VEH_OUT, exist_ok=True)
os.makedirs(WEAP_OUT, exist_ok=True)

# Target length along Y (which becomes -Z forward in Godot glTF!) in real-world meters:
# Note: in Blender, -Y is forward when exported to glTF (+Y is +Z in glTF, -Y is -Z in glTF!).
# Wait: Blender glTF export with Y-up maps Blender +X -> glTF +X, Blender +Y -> glTF -Z, Blender +Z -> glTF +Y.
# Wait: let's verify! In Godot, forward is -Z. In Blender glTF exporter (+Y Up):
#   glTF X = Blender X
#   glTF Y = Blender Z
#   glTF Z = -Blender Y
# So Blender +Y becomes glTF -Z (Godot FORWARD)!
# Let's check each model's raw bounds first and orient longest horizontal axis along +Y (or inspect in preview!).

VEHICLES = [
    ("chevrolet_spark.glb", "sedan.glb", 3.9, 512, 0.0),
    ("2026_chevrolet_spark_euv.glb", "sedan_euv.glb", 4.1, 512, 35000),
    ("carbon_motors_e7_taxi_cities_skylines.glb", "taxi.glb", 4.4, 512, 0.0),
    ("toyota_fortuner_2021.glb", "suv.glb", 4.8, 512, 45000),
    ("hummer_h3_police.glb", "police_car.glb", 4.7, 512, 0.0),
    ("motorcycle.glb", "moto.glb", 2.15, 512, 0.0),
    ("man_lions_city_12g_efficiencyhybrid.glb", "sitp_bus.glb", 11.5, 512, 0.0),
]

WEAPONS = [
    ("9mm_pistol.glb", "pistol.glb", 0.24, 512, 0.0),
    ("uzi.glb", "smg.glb", 0.48, 512, 18000),
    ("remington_870_shotgun.glb", "shotgun.glb", 0.98, 512, 0.0),
]


def _world_bounds(objs):
    mins = Vector((1e9, 1e9, 1e9))
    maxs = Vector((-1e9, -1e9, -1e9))
    count = 0
    for o in objs:
        if o.type != "MESH" or not o.data or len(o.data.vertices) == 0:
            continue
        for corner in o.bound_box:
            w = o.matrix_world @ Vector(corner)
            mins.x = min(mins.x, w.x)
            mins.y = min(mins.y, w.y)
            mins.z = min(mins.z, w.z)
            maxs.x = max(maxs.x, w.x)
            maxs.y = max(maxs.y, w.y)
            maxs.z = max(maxs.z, w.z)
            count += 1
    if count == 0:
        return Vector((0, 0, 0)), Vector((1, 1, 1))
    return mins, maxs


def _total_tris(objs):
    total = 0
    for o in objs:
        if o.type == "MESH" and o.data:
            total += len(o.data.polygons)
    return total


def _optimize_images(max_dim: int):
    for img in list(bpy.data.images):
        if img.source not in ("FILE", "GENERATED") or img.size[0] == 0 or img.size[1] == 0:
            continue
        w, h = img.size[0], img.size[1]
        if w > max_dim or h > max_dim:
            scale = max_dim / float(max(w, h))
            nw = max(64, int(w * scale))
            nh = max(64, int(h * scale))
            try:
                img.scale(nw, nh)
                img.pack()
            except Exception:
                pass


def _decimate_if_needed(objs, max_polys: int):
    if max_polys <= 0:
        return
    total = _total_tris(objs)
    if total <= max_polys:
        return
    ratio = max(0.08, min(0.85, max_polys / float(total)))
    print(f"  Decimating {total} polys -> target {max_polys} (ratio={ratio:.3f})")
    for o in objs:
        if o.type == "MESH" and o.data and len(o.data.polygons) > 300:
            mod = o.modifiers.new(name="AutoDecimate", type="DECIMATE")
            mod.ratio = ratio
            bpy.context.view_layer.objects.active = o
            try:
                bpy.ops.object.modifier_apply(modifier=mod.name)
            except Exception:
                pass


def process_asset(src_path: str, dst_path: str, target_len: float, max_tex: int, max_polys: int, ground_at_zero: bool):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src_path)
    bpy.context.view_layer.update()

    all_objs = list(bpy.data.objects)
    meshes = [o for o in all_objs if o.type == "MESH"]
    # Remove any cameras/lights/empty helpers from Sketchfab
    for o in list(all_objs):
        if o.type in ("CAMERA", "LIGHT"):
            bpy.data.objects.remove(o, do_unlink=True)

    _decimate_if_needed(meshes, int(max_polys))
    bpy.context.view_layer.update()

    # Create a single clean root empty and parent all top-level objects to it
    roots = [o for o in bpy.data.objects if o.parent is None]
    mins, maxs = _world_bounds(meshes)
    size = maxs - mins
    print(f"{os.path.basename(src_path)}: raw size=({size.x:.2f}, {size.y:.2f}, {size.z:.2f}), polys={_total_tris(meshes)}")

    root = bpy.data.objects.new("AssetRoot", None)
    bpy.context.scene.collection.objects.link(root)
    for r in roots:
        r.parent = root

    # Ensure longest horizontal axis (X vs Y) is along Y (Blender +Y -> Godot -Z)
    if size.x > size.y * 1.15:
        root.rotation_euler = (0.0, 0.0, math.radians(90.0))
        bpy.context.view_layer.update()
        mins, maxs = _world_bounds(meshes)
        size = maxs - mins

    cur_len = max(size.y, 0.001)
    s = target_len / cur_len
    root.scale = (s, s, s)
    bpy.context.view_layer.update()

    mins, maxs = _world_bounds(meshes)
    center = (mins + maxs) * 0.5
    if ground_at_zero:
        root.location = (-center.x, -center.y, -mins.z)
    else:
        root.location = (-center.x, -center.y, -center.z)
    bpy.context.view_layer.update()

    _optimize_images(max_tex)
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)

    bpy.ops.export_scene.gltf(
        filepath=dst_path,
        export_format="GLB",
        export_image_format="JPEG",
        export_image_quality=78,
        export_apply=True,
    )
    mb = os.path.getsize(dst_path) / (1024 * 1024)
    mins2, maxs2 = _world_bounds(meshes)
    sz2 = maxs2 - mins2
    print(f"  -> EXPORTED {os.path.basename(dst_path)} ({mb:.2f} MB), final=({sz2.x:.2f}, {sz2.y:.2f}, {sz2.z:.2f})")


for src_name, dst_name, tlen, mtex, mpoly in VEHICLES:
    sp = os.path.join(VEH_RAW, src_name)
    dp = os.path.join(VEH_OUT, dst_name)
    if os.path.exists(sp):
        process_asset(sp, dp, tlen, mtex, mpoly, ground_at_zero=True)

for src_name, dst_name, tlen, mtex, mpoly in WEAPONS:
    sp = os.path.join(WEAP_RAW, src_name)
    dp = os.path.join(WEAP_OUT, dst_name)
    if os.path.exists(sp):
        process_asset(sp, dp, tlen, mtex, mpoly, ground_at_zero=False)

# Render a quick Cycles preview of all 7 vehicles so we can verify orientation (which end is front!)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 12
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 2
scene.world = bpy.data.worlds.new("StudioWorld")
bg = scene.world.node_tree.nodes.get("Background")
if bg:
    bg.inputs[0].default_value = (0.22, 0.25, 0.30, 1.0)
    bg.inputs[1].default_value = 0.9
scene.render.resolution_x = 1400
scene.render.resolution_y = 750
scene.render.filepath = PREVIEW_PNG

veh_grid = [
    ("sedan.glb", -8.0, 0.0),
    ("sedan_euv.glb", -4.5, 0.0),
    ("taxi.glb", -1.0, 0.0),
    ("suv.glb", 2.8, 0.0),
    ("police_car.glb", 6.6, 0.0),
    ("moto.glb", 9.6, 0.0),
    ("sitp_bus.glb", 0.0, 7.0),
]

for fname, x, y in veh_grid:
    fp = os.path.join(VEH_OUT, fname)
    if not os.path.exists(fp):
        continue
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=fp)
    added = list(set(bpy.data.objects) - before)
    for r in [o for o in added if o.parent is None]:
        r.location = (x, y, 0.0)

# Draw a red arrow pointing toward +Y (= Godot -Z FORWARD) so we can instantly see which cars need 180 flip!
bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.6, depth=1.8, location=(0.0, -5.5, 0.3), rotation=(math.radians(-90.0), 0.0, 0.0))
arrow = bpy.context.active_object
amat = bpy.data.materials.new("RedArrow")
amat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.9, 0.1, 0.1, 1.0)
arrow.data.materials.append(amat)

sun_data = bpy.data.lights.new("Sun", type="SUN")
sun_data.energy = 3.0
sun_obj = bpy.data.objects.new("Sun", sun_data)
scene.collection.objects.link(sun_obj)
sun_obj.rotation_euler = (math.radians(48.0), math.radians(-20.0), math.radians(30.0))

bpy.ops.mesh.primitive_plane_add(size=40.0, location=(0.0, 2.0, 0.0))
floor = bpy.context.active_object
fmat = bpy.data.materials.new("Floor")
fmat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.18, 0.20, 0.22, 1.0)
floor.data.materials.append(fmat)

cam_data = bpy.data.cameras.new("Cam")
cam_data.lens = 35.0
cam_obj = bpy.data.objects.new("Cam", cam_data)
scene.collection.objects.link(cam_obj)
cam_obj.location = (0.5, -16.0, 12.5)
cam_obj.rotation_euler = (math.radians(54.0), 0.0, 0.0)
scene.camera = cam_obj

bpy.ops.render.render(write_still=True)
print("ALL VEHICLES & WEAPONS PROCESSED AND PREVIEWED!")
