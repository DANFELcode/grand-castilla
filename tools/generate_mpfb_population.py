import os
import random
import sys
import bpy
import bmesh
from mathutils import Matrix
from bl_ext.user_default.mpfb.services.assetservice import AssetService
from bl_ext.user_default.mpfb.services.humanservice import HumanService
from bl_ext.user_default.mpfb.services.targetservice import TargetService

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
STIVEN_RAW = os.path.join(PROJECT_ROOT, "assets", "characters", "stiven_raw")
OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "characters")


def _pick_asset(assets: list[str], keyword: str) -> str | None:
    kw = keyword.lower()
    for a in assets:
        if os.path.basename(a).lower().startswith(kw):
            return a
    for a in assets:
        if kw in os.path.basename(a).lower():
            return a
    return assets[0] if assets else None


def _strip_clean_name(bname: str) -> str:
    return bname.split(":", 1)[1] if ":" in bname else bname


def _bone_hierarchy_order(armature: bpy.types.Object) -> list[str]:
    ordered: list[str] = []

    def visit(bone: bpy.types.Bone) -> None:
        ordered.append(bone.name)
        for ch in bone.children:
            visit(ch)

    for b in armature.data.bones:
        if b.parent is None:
            visit(b)
    return ordered


def _retarget_mixamo_anims(tgt_arm: bpy.types.Object, anim_files: dict[str, str]) -> None:
    if tgt_arm.animation_data is None:
        tgt_arm.animation_data_create()
    tgt_arm.animation_data.action = None

    tgt_order = _bone_hierarchy_order(tgt_arm)
    tgt_clean_map = {_strip_clean_name(b): b for b in tgt_order}

    # Precomputa las rotaciones puras (sin escala!) en espacio mundo del rig destino (MPFB2 mixamo)
    tgt_mw = tgt_arm.matrix_world.copy()
    tgt_mw_rot = tgt_mw.to_3x3().normalized()
    tgt_mw_inv = tgt_mw.inverted()
    tgt_rest_rot_world: dict[str, Matrix] = {}
    for bname in tgt_order:
        b = tgt_arm.data.bones[bname]
        tgt_rest_rot_world[bname] = tgt_mw_rot @ b.matrix_local.to_3x3().normalized()

    tgt_hips_name = tgt_clean_map.get("Hips", "")
    tgt_hips_rest_z = (tgt_mw @ tgt_arm.data.bones[tgt_hips_name].head_local).z if tgt_hips_name else 0.95

    for anim_name, fpath in anim_files.items():
        if not os.path.exists(fpath):
            continue

        before_objs = set(bpy.data.objects)
        before_acts = set(bpy.data.actions)
        bpy.ops.import_scene.fbx(filepath=fpath, automatic_bone_orientation=True)
        bpy.context.view_layer.update()
        new_objs = set(bpy.data.objects) - before_objs
        new_acts = set(bpy.data.actions) - before_acts

        src_arm = next((o for o in new_objs if o.type == "ARMATURE"), None)
        if src_arm is None or not src_arm.animation_data or not src_arm.animation_data.action:
            for obj in list(new_objs):
                bpy.data.objects.remove(obj, do_unlink=True)
            continue

        src_act = src_arm.animation_data.action
        f_start = int(src_act.frame_range[0])
        f_end = int(src_act.frame_range[1])

        src_clean_map = {_strip_clean_name(b.name): b.name for b in src_arm.data.bones}
        src_mw = src_arm.matrix_world.copy()
        src_mw_rot = src_mw.to_3x3().normalized()

        # Diferencia exacta de rotacion pura en T-Pose entre Mixamo FBX (T-Pose) y MPFB2 (A-Pose en brazos).
        # Saltamos falanges individuales de dedos (LeftHandIndex1.. etc.) para evitar deformaciones y reducir tamano.
        arm_align: dict[str, Matrix] = {}
        for side_arm, side_fore in (("LeftArm", "LeftForeArm"), ("RightArm", "RightForeArm")):
            if side_arm in tgt_clean_map and side_fore in tgt_clean_map and side_arm in src_clean_map and side_fore in src_clean_map:
                tb0 = tgt_arm.data.bones[tgt_clean_map[side_arm]]
                tb1 = tgt_arm.data.bones[tgt_clean_map[side_fore]]
                sb0 = src_arm.data.bones[src_clean_map[side_arm]]
                sb1 = src_arm.data.bones[src_clean_map[side_fore]]
                t_vec = (tgt_mw_rot @ (tb1.head_local - tb0.head_local)).normalized()
                s_vec = (src_mw_rot @ (sb1.head_local - sb0.head_local)).normalized()
                arm_align[side_arm] = t_vec.rotation_difference(s_vec).to_matrix()

        bone_pairs: list[tuple[str, str, Matrix, str | None, Matrix]] = []
        for tgt_bname in tgt_order:
            clean = _strip_clean_name(tgt_bname)
            # No animar dedos individuales ni distorsionar claviculas (MPFB2 tiene claviculas en A-Pose).
            if ("Hand" in clean) and clean not in ("LeftHand", "RightHand"):
                continue
            if clean in ("LeftShoulder", "RightShoulder"):
                continue
            if clean in src_clean_map:
                src_bname = src_clean_map[clean]
                src_rest_w = src_mw_rot @ src_arm.data.bones[src_bname].matrix_local.to_3x3().normalized()
                tgt_tpose_w = tgt_rest_rot_world[tgt_bname]
                if clean in ("LeftArm", "LeftForeArm", "LeftHand") and "LeftArm" in arm_align:
                    tgt_tpose_w = arm_align["LeftArm"] @ tgt_tpose_w
                elif clean in ("RightArm", "RightForeArm", "RightHand") and "RightArm" in arm_align:
                    tgt_tpose_w = arm_align["RightArm"] @ tgt_tpose_w
                r_diff = src_rest_w.inverted() @ tgt_tpose_w
                parent_b = tgt_arm.data.bones[tgt_bname].parent
                parent_name = parent_b.name if parent_b is not None else None
                parent_rest_w = tgt_rest_rot_world[parent_name] if parent_name else tgt_mw_rot
                rest_rel = parent_rest_w.inverted() @ tgt_rest_rot_world[tgt_bname]
                bone_pairs.append((src_bname, tgt_bname, r_diff, parent_name, rest_rel))

        src_hips_name = src_clean_map.get("Hips", "")
        src_hips_rest_z = (src_mw @ src_arm.data.bones[src_hips_name].head_local).z if src_hips_name else 0.95
        height_ratio = (tgt_hips_rest_z / src_hips_rest_z) if src_hips_rest_z > 0.1 else 1.0

        # Crea una nueva accion limpia para el rig MPFB2
        new_act = bpy.data.actions.new(name=anim_name)
        new_act.use_fake_user = True
        tgt_arm.animation_data.action = new_act

        for pb in tgt_arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            pb.location = (0.0, 0.0, 0.0)
            pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
            pb.scale = (1.0, 1.0, 1.0)

        step = 2 if (f_end - f_start) > 45 else 1
        frames = list(range(f_start, f_end + 1, step))
        if frames[-1] != f_end:
            frames.append(f_end)

        for frame in frames:
            bpy.context.scene.frame_set(frame)
            bpy.context.view_layer.update()

            # Calcula rotacion local pura (solo quaternion, sin tocar location/scale -> cero extremidades estiradas).
            cur_world_rot: dict[str, Matrix] = {}
            for tb_name in tgt_order:
                cl_n = _strip_clean_name(tb_name)
                if cl_n in ("LeftShoulder", "RightShoulder"):
                    pb_p = tgt_arm.data.bones[tb_name].parent
                    pr_w = tgt_rest_rot_world[pb_p.name] if pb_p else tgt_mw_rot
                    pc_w = cur_world_rot.get(pb_p.name, tgt_mw_rot) if pb_p else tgt_mw_rot
                    cur_world_rot[tb_name] = pc_w @ (pr_w.inverted() @ tgt_rest_rot_world[tb_name])
            for src_bname, tgt_bname, r_diff, parent_name, rest_rel in bone_pairs:
                src_pb = src_arm.pose.bones[src_bname]
                tgt_pb = tgt_arm.pose.bones[tgt_bname]

                src_pose_rot_w = src_mw_rot @ src_pb.matrix.to_3x3().normalized()
                desired_rot_w = src_pose_rot_w @ r_diff
                parent_cur_w = cur_world_rot.get(parent_name, tgt_mw_rot) if parent_name else tgt_mw_rot
                # Si el padre es LeftShoulder/RightShoulder, propagamos la rotacion real actual del Spine2 hacia la clavicula.
                if parent_name and _strip_clean_name(parent_name) in ("LeftShoulder", "RightShoulder"):
                    gp = tgt_arm.data.bones[parent_name].parent
                    gp_rest = tgt_rest_rot_world[gp.name] if gp else tgt_mw_rot
                    gp_cur = cur_world_rot.get(gp.name, tgt_mw_rot) if gp else tgt_mw_rot
                    parent_cur_w = gp_cur @ (gp_rest.inverted() @ tgt_rest_rot_world[parent_name])
                local_rot = (parent_cur_w @ rest_rel).inverted() @ desired_rot_w
                tgt_pb.rotation_quaternion = local_rot.to_quaternion()
                cur_world_rot[tgt_bname] = desired_rot_w
                tgt_pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

            if src_hips_name and tgt_hips_name:
                src_hips_pb = src_arm.pose.bones[src_hips_name]
                tgt_hips_pb = tgt_arm.pose.bones[tgt_hips_name]
                src_z = (src_mw @ src_hips_pb.matrix.translation).z
                dz = (src_z - src_hips_rest_z) * height_ratio
                # En espacio local del hueso Hips (rest local Y suele ser arriba), aplicamos solo delta vertical Z en mundo.
                world_delta = tgt_mw_rot.inverted() @ (Matrix.Translation((0.0, 0.0, dz)).to_translation())
                local_delta = tgt_arm.data.bones[tgt_hips_name].matrix_local.to_quaternion().to_matrix().inverted() @ world_delta
                tgt_hips_pb.location = local_delta
                tgt_hips_pb.keyframe_insert(data_path="location", frame=frame)

        tgt_arm.animation_data.action = None

        for obj in list(new_objs):
            bpy.data.objects.remove(obj, do_unlink=True)
        for act in list(new_acts):
            if act != new_act:
                bpy.data.actions.remove(act, do_unlink=True)


def _delete_masked_skin_verts(basemesh: bpy.types.Object) -> None:
    # Aplica los modificadores MASK respetando invert_vertex_group (elimina helper-geometry y piel bajo ropa).
    mask_specs: list[tuple[int, bool]] = []
    for mod in list(basemesh.modifiers):
        if mod.type == "MASK" and mod.vertex_group and mod.vertex_group in basemesh.vertex_groups:
            mask_specs.append((basemesh.vertex_groups[mod.vertex_group].index, bool(mod.invert_vertex_group)))
            basemesh.modifiers.remove(mod)

    if not mask_specs:
        return

    bm = bmesh.new()
    bm.from_mesh(basemesh.data)
    deform_layer = bm.verts.layers.deform.active
    if deform_layer is not None:
        to_del = []
        for v in bm.verts:
            dvert = v[deform_layer]
            hidden = False
            for vg_idx, inverted in mask_specs:
                in_grp = vg_idx in dvert and dvert[vg_idx] > 0.5
                # En Blender MASK: invert=False oculta lo que NO esta en el grupo (ej. helper-geometry); invert=True oculta lo que SI esta (ej. delete_group de ropa).
                if (inverted and in_grp) or (not inverted and not in_grp):
                    hidden = True
                    break
            if hidden:
                to_del.append(v)
        if to_del:
            bmesh.ops.delete(bm, geom=to_del, context="VERTS")
    bm.to_mesh(basemesh.data)
    bm.free()
    basemesh.data.update()


def _optimize_images(max_dim: int = 512) -> None:
    # Reduce texturas 2K/4K de NPCs a 512px para que 50 peatones pesen ~1.5 MB c/u y corran a 120 FPS en Godot.
    for img in bpy.data.images:
        if img.size[0] > max_dim or img.size[1] > max_dim:
            try:
                scale_f = max_dim / float(max(img.size[0], img.size[1]))
                img.scale(max(64, int(img.size[0] * scale_f)), max(64, int(img.size[1] * scale_f)))
            except Exception:
                pass


def _tint_clothes(obj: bpy.types.Object, color_rgb: tuple[float, float, float]) -> None:
    if obj is None or obj.type != "MESH":
        return
    for slot in obj.material_slots:
        mat = slot.material
        if mat is None or not mat.node_tree:
            continue
        bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf is None:
            continue
        base_in = bsdf.inputs.get("Base Color")
        if base_in is not None:
            for link in list(base_in.links):
                mat.node_tree.links.remove(link)
            base_in.default_value = (color_rgb[0], color_rgb[1], color_rgb[2], 1.0)
        bsdf.inputs["Roughness"].default_value = 0.78
        bsdf.inputs["Metallic"].default_value = 0.0


def build_one(
    out_name: str,
    gender: float,
    age: float,
    seed: int,
    outfit_kw: str,
    hair_kw: str,
    skin_kw: str,
    anims: dict[str, str],
    clothes_tint: tuple[float, float, float] | None = None,
    hat_kw: str | None = None,
    hat_tint: tuple[float, float, float] | None = None,
    shoe_tint: tuple[float, float, float] | None = None,
    race_override: dict[str, float] | None = None,
) -> None:
    rng = random.Random(seed)
    bpy.ops.wm.read_factory_settings(use_empty=True)

    macro = TargetService.get_default_macro_info_dict()
    macro["gender"] = gender
    macro["age"] = age
    macro["muscle"] = rng.uniform(0.35, 0.70)
    macro["weight"] = rng.uniform(0.35, 0.65)
    macro["height"] = rng.uniform(0.45, 0.60)
    macro["proportions"] = rng.uniform(0.42, 0.62)
    macro["cupsize"] = 0.5
    macro["firmness"] = 0.5
    if race_override is not None:
        macro["race"] = race_override
    else:
        ca = rng.uniform(0.35, 0.75)
        af = rng.uniform(0.05, 0.30)
        as_ = max(0.05, 1.0 - ca - af)
        tot = ca + af + as_
        macro["race"] = {"caucasian": ca / tot, "african": af / tot, "asian": as_ / tot}

    basemesh = HumanService.create_human(
        mask_helpers=True,
        detailed_helpers=True,
        extra_vertex_groups=True,
        feet_on_ground=True,
        scale=0.1,
        macro_detail_dict=macro,
    )
    # Hornea los shapekeys (genero, edad, estatura) en la malla base para que Godot no revierta el cuerpo al Basis neutro.
    TargetService.bake_targets(basemesh)

    skins = AssetService.list_mhmat_assets("skins")
    hairs = AssetService.list_mhclo_assets("hair")
    clothes = AssetService.list_mhclo_assets("clothes")
    eyes = AssetService.list_mhclo_assets("eyes")
    eyebrows = AssetService.list_mhclo_assets("eyebrows")

    skin_file = _pick_asset(skins, skin_kw)
    if skin_file:
        HumanService.set_character_skin(skin_file, basemesh, skin_type="MAKESKIN")

    armature = HumanService.add_builtin_rig(basemesh, "mixamo")

    eye_file = _pick_asset(eyes, "low-poly")
    if eye_file:
        HumanService.add_mhclo_asset(eye_file, basemesh, asset_type="Eyes", subdiv_levels=0, material_type="MAKESKIN", import_subrig=False)

    brow_file = _pick_asset(eyebrows, f"eyebrow00{rng.randint(1, 9)}")
    if brow_file:
        HumanService.add_mhclo_asset(brow_file, basemesh, asset_type="Eyebrows", subdiv_levels=0, material_type="MAKESKIN", import_subrig=False)

    hair_file = _pick_asset(hairs, hair_kw)
    if hair_file:
        HumanService.add_mhclo_asset(hair_file, basemesh, asset_type="Hair", subdiv_levels=0, material_type="MAKESKIN", import_subrig=False)

    suit_file = _pick_asset(clothes, outfit_kw)
    if suit_file:
        suit_obj = HumanService.add_mhclo_asset(suit_file, basemesh, asset_type="Clothes", subdiv_levels=0, material_type="MAKESKIN", import_subrig=False)
        if clothes_tint is not None and suit_obj is not None:
            _tint_clothes(suit_obj, clothes_tint)

    shoe_file = _pick_asset(clothes, f"shoes0{rng.randint(1, 6)}")
    if shoe_file:
        shoe_obj = HumanService.add_mhclo_asset(shoe_file, basemesh, asset_type="Clothes", subdiv_levels=0, material_type="MAKESKIN", import_subrig=False)
        if shoe_tint is not None and shoe_obj is not None:
            _tint_clothes(shoe_obj, shoe_tint)

    if hat_kw is not None:
        hat_file = _pick_asset(clothes, hat_kw)
        if hat_file:
            hat_obj = HumanService.add_mhclo_asset(hat_file, basemesh, asset_type="Clothes", subdiv_levels=0, material_type="MAKESKIN", import_subrig=False)
            if hat_obj is not None:
                # Ajuste fino para que el pelo nunca traspase la gorra.
                for v in hat_obj.data.vertices:
                    v.co.x *= 1.04
                    v.co.y *= 1.04
                    v.co.z += 0.012
                if hat_tint is not None:
                    _tint_clothes(hat_obj, hat_tint)

    _delete_masked_skin_verts(basemesh)
    bpy.context.view_layer.update()
    _retarget_mixamo_anims(armature, anims)
    for pb in armature.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    _optimize_images(512)

    out_path = os.path.join(OUT_DIR, out_name)
    os.makedirs(OUT_DIR, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_image_format="JPEG",
        export_image_quality=78,
    )
    print(f"EXPORTED {out_name} ({os.path.getsize(out_path) / (1024 * 1024):.2f} MB)")


def main() -> None:
    npc_anims = {
        "idle": os.path.join(STIVEN_RAW, "idle.fbx"),
        "walk": os.path.join(STIVEN_RAW, "walk.fbx"),
        "run": os.path.join(STIVEN_RAW, "run.fbx"),
        "aim": os.path.join(STIVEN_RAW, "aim.fbx"),
    }

    pilot_only = "--pilot" in sys.argv
    story_only = "--story" in sys.argv
    antagonists_only = "--antagonists" in sys.argv
    pol_green = (0.04, 0.21, 0.10)
    pol_black = (0.06, 0.06, 0.07)

    if antagonists_only:
        # Don Hernan (jefe de barrio maduro y sobrio: camisa oscura de cuello + jeans, sin corbata) + 2 cobradores gota a gota
        build_one("don_hernan.glb", 1.0, 0.78, 920, "male_casualsuit03", "short01", "old_caucasian_male", npc_anims, None, None, None, pol_black)
        build_one("gotagota_1.glb", 1.0, 0.48, 921, "male_casualsuit04", "short04", "middleage_caucasian_male", npc_anims, None, "toigo_maga_hat", pol_black, pol_black)
        build_one("gotagota_2.glb", 1.0, 0.52, 922, "male_casualsuit01", "short01", "middleage_african_male", npc_anims, None, None, None, pol_black)
        print("ALL ANTAGONISTS GENERATED SUCCESSFULLY!")
        return

    if story_only:
        gang_red = (0.62, 0.06, 0.08)
        afro_race = {"caucasian": 0.10, "african": 0.85, "asian": 0.05}
        # 4 contactos principales de la historia (LORE.md) — cada uno 100% unico, sin pelo atravesando gorras
        build_one("carlos.glb", 1.0, 0.42, 901, "male_casualsuit02", "afro01", "young_african_male", npc_anims, None, None, None, None, afro_race)
        build_one("brayan.glb", 1.0, 0.36, 902, "male_casualsuit05", "short01", "young_caucasian_male2", npc_anims, None, "toigo_maga_hat", (0.12, 0.12, 0.14), None)
        build_one("jhonny.glb", 1.0, 0.62, 903, "male_worksuit01", "short04", "middleage_caucasian_male", npc_anims, None, None, None, pol_black)
        build_one("mendez.glb", 1.0, 0.60, 904, "male_elegantsuit01", "short01", "middleage_caucasian_male", npc_anims, pol_green, "toigo_maga_hat", pol_green, pol_black)
        # 4 pandilleros de Los Urbanos (ninguno repite cara/pelo/ropa de Carlos; gorras y tenis rojos)
        build_one("urbano_1.glb", 1.0, 0.35, 911, "male_casualsuit01", "short01", "young_caucasian_male2", npc_anims, None, "toigo_maga_hat", gang_red, gang_red)
        build_one("urbano_2.glb", 1.0, 0.40, 912, "male_casualsuit03", "short04", "young_asian_male", npc_anims, None, "toigo_maga_hat", gang_red, gang_red)
        build_one("urbano_3.glb", 1.0, 0.38, 913, "male_casualsuit06", "short01", "young_caucasian_male", npc_anims, None, "toigo_maga_hat", gang_red, gang_red)
        build_one("urbano_4.glb", 0.0, 0.36, 914, "female_casualsuit01", "ponytail01", "young_caucasian_female2", npc_anims, None, "toigo_maga_hat", gang_red, gang_red)
        print("ALL STORY & GANG CHARACTERS GENERATED SUCCESSFULLY!")
        return

    build_one("police_1.glb", 1.0, 0.44, 101, "male_elegantsuit01", "short01", "young_caucasian_male", npc_anims, pol_green, "toigo_maga_hat", pol_green, pol_black)
    build_one("police_2.glb", 0.0, 0.42, 102, "female_elegantsuit01", "ponytail01", "young_caucasian_female", npc_anims, pol_green, "toigo_maga_hat", pol_green, pol_black)
    build_one("police_3.glb", 1.0, 0.52, 103, "male_elegantsuit01", "short03", "young_caucasian_male2", npc_anims, pol_green, "toigo_maga_hat", pol_green, pol_black)
    build_one("police_4.glb", 1.0, 0.58, 104, "male_elegantsuit01", "short04", "middleage_african_male", npc_anims, pol_green, "toigo_maga_hat", pol_green, pol_black)
    if pilot_only:
        print("PILOT DONE!")
        return

    num_peds = 50
    if "--peds" in sys.argv:
        p_idx = sys.argv.index("--peds")
        if p_idx + 1 < len(sys.argv):
            num_peds = int(sys.argv[p_idx + 1])

    male_outfits = ["male_casualsuit01", "male_casualsuit02", "male_casualsuit03", "male_casualsuit04", "male_casualsuit05", "male_casualsuit06", "male_elegantsuit01", "male_worksuit01"]
    female_outfits = ["female_casualsuit01", "female_casualsuit02", "female_sportsuit01", "female_elegantsuit01"]
    male_hairs = ["short01", "short02", "short03", "short04", "afro01"]
    female_hairs = ["long01", "bob01", "bob02", "ponytail01", "braid01", "afro01", "short02"]
    male_skins = ["young_caucasian_male", "young_caucasian_male2", "middleage_caucasian_male", "old_caucasian_male", "young_african_male", "middleage_african_male", "young_asian_male", "middleage_asian_male"]
    female_skins = ["young_caucasian_female", "young_caucasian_female2", "middleage_caucasian_female", "old_caucasian_female", "young_african_female", "middleage_african_female", "young_asian_female", "middleage_asian_female"]
    urban_tints: list[tuple[float, float, float] | None] = [
        None, None, None,
        (0.14, 0.22, 0.36), (0.42, 0.14, 0.16), (0.18, 0.28, 0.20),
        (0.20, 0.20, 0.22), (0.58, 0.44, 0.22), (0.34, 0.24, 0.18),
        (0.24, 0.20, 0.34), (0.64, 0.62, 0.58), (0.12, 0.32, 0.34),
    ]

    for idx in range(1, num_peds + 1):
        rng = random.Random(500 + idx)
        is_male = (idx % 2) == 1
        gender = 1.0 if is_male else 0.0
        age = rng.uniform(0.30, 0.72)
        outf = rng.choice(male_outfits if is_male else female_outfits)
        hr = rng.choice(male_hairs if is_male else female_hairs)
        sk = rng.choice(male_skins if is_male else female_skins)
        tint = rng.choice(urban_tints)
        hat = "toigo_maga_hat" if (is_male and rng.random() < 0.18) else ("fedora01" if (age > 0.60 and rng.random() < 0.25) else None)
        hat_t = (rng.uniform(0.08, 0.35), rng.uniform(0.08, 0.35), rng.uniform(0.08, 0.35)) if hat else None
        build_one(f"ped_{idx:02d}.glb", gender, age, 500 + idx, outf, hr, sk, npc_anims, tint, hat, hat_t)

    print(f"ALL {num_peds} MPFB2 CITIZENS GENERATED SUCCESSFULLY!")


if __name__ == "__main__":
    main()
