import os
import sys
import bpy

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def merge_character(raw_dir: str, mesh_file: str, anim_map: dict[str, str], out_glb: str) -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)

    mesh_path = os.path.join(raw_dir, mesh_file)
    bpy.ops.import_scene.fbx(filepath=mesh_path, automatic_bone_orientation=False)

    armature = None
    for obj in bpy.context.scene.objects:
        if obj.type == "ARMATURE":
            armature = obj
            break

    if armature is None:
        raise RuntimeError(f"No Armature found in {mesh_path}")

    # Remove any default T-pose action from the base mesh so only named animations are exported
    if armature.animation_data and armature.animation_data.action:
        old_act = armature.animation_data.action
        armature.animation_data.action = None
        if old_act.users == 0:
            bpy.data.actions.remove(old_act)

    if armature.animation_data is None:
        armature.animation_data_create()

    for anim_name, fname in anim_map.items():
        fpath = os.path.join(raw_dir, fname)
        if not os.path.exists(fpath):
            print(f"WARNING: Missing animation {fpath}")
            continue

        before_objs = set(bpy.data.objects)
        before_acts = set(bpy.data.actions)

        bpy.ops.import_scene.fbx(filepath=fpath, automatic_bone_orientation=False)

        new_objs = set(bpy.data.objects) - before_objs
        new_acts = set(bpy.data.actions) - before_acts

        chosen_act = None
        for obj in new_objs:
            if obj.type == "ARMATURE" and obj.animation_data and obj.animation_data.action:
                chosen_act = obj.animation_data.action
                break
        if chosen_act is None and new_acts:
            chosen_act = next(iter(new_acts))

        if chosen_act is not None:
            # Normaliza prefijos de huesos Mixamo (ej. mixamorig5: -> prefijo real del personaje)
            target_prefix = ""
            for b in armature.data.bones:
                if ":" in b.name:
                    target_prefix = b.name.split(":", 1)[0] + ":"
                    break
            if target_prefix:
                fcurves = []
                if hasattr(chosen_act, "layers"):
                    for layer in chosen_act.layers:
                        for strip in layer.strips:
                            for cb in getattr(strip, "channelbags", []):
                                fcurves.extend(cb.fcurves)
                elif hasattr(chosen_act, "fcurves"):
                    fcurves = list(chosen_act.fcurves)
                for fc in fcurves:
                    if 'pose.bones["' in fc.data_path:
                        head, rest = fc.data_path.split('pose.bones["', 1)
                        bname, tail = rest.split('"]', 1)
                        if ":" in bname:
                            clean_b = bname.split(":", 1)[1]
                            fc.data_path = f'{head}pose.bones["{target_prefix}{clean_b}"]{tail}'
                    # Fuerza "In Place": bloquea el desplazamiento horizontal (X/Z) del hueso Hips para evitar que se devuelva al reiniciar el loop.
                    if "Hips" in fc.data_path and fc.data_path.endswith(".location") and fc.array_index in (0, 2):
                        if len(fc.keyframe_points) > 0:
                            base_val = fc.keyframe_points[0].co.y
                            for kp in fc.keyframe_points:
                                kp.co.y = base_val
                                kp.handle_left.y = base_val
                                kp.handle_right.y = base_val

            chosen_act.name = anim_name
            chosen_act.use_fake_user = True
            track = armature.animation_data.nla_tracks.new()
            track.name = anim_name
            start_f = int(chosen_act.frame_range[0])
            strip = track.strips.new(anim_name, start_f, chosen_act)
            strip.name = anim_name
            print(f"Added animation '{anim_name}' ({chosen_act.frame_range[0]:.0f}..{chosen_act.frame_range[1]:.0f})")

        # Delete temporary imported objects from animation FBX
        for obj in list(new_objs):
            bpy.data.objects.remove(obj, do_unlink=True)

    # Purge orphan meshes/images from the animation FBXs to keep GLB lightweight
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)

    # Limpia materiales FBX de Mixamo: conecta la textura Diffuse directo a Base Color y evita reflejos/alfas rotos.
    for mat in bpy.data.materials:
        if not mat.use_nodes or mat.node_tree is None:
            continue
        nt = mat.node_tree
        bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf is None:
            continue
        base_input = bsdf.inputs.get("Base Color")
        if base_input is not None and not base_input.is_linked:
            # Busca imagen Diffuse / Color en los nodos del material
            tex_nodes = [n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image is not None]
            diff_node = next((n for n in tex_nodes if "diffuse" in n.image.name.lower() or "color" in n.image.name.lower()), None)
            if diff_node is None and tex_nodes:
                diff_node = tex_nodes[0]
            if diff_node is not None:
                nt.links.new(diff_node.outputs["Color"], base_input)
        # Desconecta Specular/Metallic/Alpha rotos del importador FBX (salvo pelo con alfa)
        for sock_name in ("Metallic", "Roughness", "Specular IOR Level", "Emission Color"):
            sock = bsdf.inputs.get(sock_name)
            if sock is not None:
                for link in list(sock.links):
                    nt.links.remove(link)
        if "hair" not in mat.name.lower():
            alpha_sock = bsdf.inputs.get("Alpha")
            if alpha_sock is not None:
                for link in list(alpha_sock.links):
                    nt.links.remove(link)
                alpha_sock.default_value = 1.0
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Roughness"].default_value = 0.72

    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_glb,
        export_format="GLB",
        export_animations=True,
        export_nla_strips=True,
        export_nla_strips_merged_animation_name="",
        export_image_format="AUTO",
    )
    print(f"SUCCESS: Exported {out_glb} ({os.path.getsize(out_glb) / (1024 * 1024):.2f} MB)")


if __name__ == "__main__":
    raw = os.path.join(PROJECT_ROOT, "assets", "characters", "stiven_raw")
    out = os.path.join(PROJECT_ROOT, "assets", "characters", "stiven.glb")
    anims = {
        "idle": "idle.fbx",
        "walk": "walk.fbx",
        "run": "run.fbx",
        "aim": "aim.fbx",
        "jump": "jump.fbx",
        "punch": "punch.fbx",
    }
    merge_character(raw, "stiven_mesh.fbx", anims, out)
