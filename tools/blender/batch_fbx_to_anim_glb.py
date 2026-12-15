# Blender 4.5 headless: convert FoxBatch FBXs (one baked clip each) into animation-only GLBs.
# usage: blender.exe -b --factory-startup -noaudio --python batch_fbx_to_anim_glb.py -- <fbx_root> <glb_root> [worker_index worker_count]
# Mirrors <fbx_root>\<mtar>\<NNNN>_<gani>.fbx to <glb_root>\<mtar>\<NNNN>_<gani>.glb. Skips existing GLBs (resumable).
import bpy, sys, os, glob, time, traceback, json

argv = sys.argv[sys.argv.index("--") + 1:]
fbx_root, glb_root = argv[0], argv[1]
wi, wn = (int(argv[2]), int(argv[3])) if len(argv) >= 4 else (0, 1)
ROOT_MOTION = os.environ.get("FOX_ROOT_MOTION", "1") != "0"   # set FOX_ROOT_MOTION=0 for in-place clips

def patch_fbx_importer():
    # FoxBrowser writes "AnimationStack"/"AnimationLayer" as FBX name-class; Blender expects "AnimStack"/"AnimLayer".
    from io_scene_fbx import import_fbx as fi
    if getattr(fi, "_fox_patched", False):
        return
    orig = fi.elem_name_ensure_class
    alias = {b'AnimStack': b'AnimationStack', b'AnimLayer': b'AnimationLayer'}
    def lenient(elem, clss=...):
        if clss in alias:
            name, c = fi.elem_split_name_class(elem)
            if c in (clss, alias[clss]):
                return fi.validate_blend_names(name)
        return orig(elem, clss)
    fi.elem_name_ensure_class = lenient
    fi._fox_patched = True

files = sorted(glob.glob(os.path.join(fbx_root, "**", "*.fbx"), recursive=True))[wi::wn]
log_path = os.path.join(glb_root, f"blender_worker_{wi}.log")
os.makedirs(glb_root, exist_ok=True)
log = open(log_path, "a", encoding="utf-8")
ok = bad = skipped = 0
t0 = time.time()
for n, src in enumerate(files):
    rel = os.path.relpath(src, fbx_root)
    dst = os.path.join(glb_root, os.path.splitext(rel)[0] + ".glb")
    if os.path.exists(dst):
        skipped += 1
        continue
    try:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        patch_fbx_importer()
        bpy.ops.import_scene.fbx(filepath=src, use_anim=True, automatic_bone_orientation=False, ignore_leaf_bones=False)
        arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
        # The FBX import puts the Y-up -> Z-up correction on a parent object above the armature.
        # Keep it: unparent with the world transform kept, THEN delete every non-armature object.
        mw = arm.matrix_world.copy()
        arm.parent = None
        arm.matrix_world = mw
        for o in [o for o in bpy.data.objects if o.type != 'ARMATURE']:
            bpy.data.objects.remove(o, do_unlink=True)
        act = arm.animation_data.action
        clip = os.path.splitext(os.path.basename(src))[0].split("_", 1)[-1]   # strip NNNN_ prefix
        act.name = clip
        sc = bpy.context.scene
        f0, f1 = act.frame_range
        # Root motion from FoxBatch's sidecar (Fox Y-up metres, relative to frame 0). The [Root] bone's rest is
        # identity in armature space, and armature space is Fox space (the Y-up fix sits on the armature object),
        # so the values key straight onto [Root]'s pose location / quaternion.
        side = os.path.splitext(src)[0] + ".root.json"
        if ROOT_MOTION and os.path.exists(side):
            rm = json.load(open(side))["frames"]
            pb = arm.pose.bones["[Root]"]
            pb.rotation_mode = 'QUATERNION'
            for j, (tx, ty, tz, qx, qy, qz, qw) in enumerate(rm):
                pb.location = (tx, ty, tz)
                pb.rotation_quaternion = (qw, qx, qy, qz)
                pb.keyframe_insert("location", frame=f0 + j, group="[Root]")
                pb.keyframe_insert("rotation_quaternion", frame=f0 + j, group="[Root]")
        sc.frame_start, sc.frame_end = int(f0), int(round(f1))
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', export_animations=True,
                                  export_frame_range=True, export_force_sampling=True,
                                  export_def_bones=False, export_materials='NONE',
                                  export_image_format='NONE', export_animation_mode='ACTIONS')
        ok += 1
        log.write(f"ok\t{rel}\n")
    except Exception as e:
        bad += 1
        log.write(f"error\t{rel}\t{type(e).__name__}: {e}\n")
        traceback.print_exc()
    log.flush()
    if (n + 1) % 25 == 0:
        print(f"[worker {wi}] {n + 1}/{len(files)}  ok={ok} err={bad} skip={skipped}  {time.time() - t0:.0f}s", flush=True)
print(f"[worker {wi}] DONE files={len(files)} ok={ok} err={bad} skip={skipped} in {time.time() - t0:.0f}s", flush=True)
log.close()
