# Blender QA: render an animation-only GLB as stick figures (one per sampled frame, superimposed in one image)
# so pose quality and root-motion travel can be checked visually without any mesh.
# usage: blender.exe -b --factory-startup -noaudio --python render_skeleton.py -- <clip.glb> <out.png> [n_poses=5]
import bpy, sys, mathutils
argv = sys.argv[sys.argv.index("--") + 1:]
src, outp = argv[0], argv[1]
n = int(argv[2]) if len(argv) > 2 else 5
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
sc = bpy.context.scene
sc.render.fps, sc.render.fps_base = 60, 1.001
bpy.ops.import_scene.gltf(filepath=src)
arm = next(o for o in sc.objects if o.type == 'ARMATURE')
act = arm.animation_data.action
f0, f1 = int(act.frame_range[0]), int(round(act.frame_range[1]))
frames = sorted(set(round(f0 + (f1 - f0) * i / max(1, n - 1)) for i in range(n)))
skip = ("SIM", "HLP", "[Root]")              # draw the main skeleton only
pts = []
for k, f in enumerate(frames):
    sc.frame_set(f)
    verts, edges, idx = [], [], {}
    for pb in arm.pose.bones:
        if any(s in pb.name for s in skip): continue
        idx[pb.name] = len(verts); verts.append(arm.matrix_world @ pb.head)
    for pb in arm.pose.bones:
        if pb.name in idx and pb.parent and pb.parent.name in idx:
            edges.append((idx[pb.parent.name], idx[pb.name]))
    pts += verts
    me = bpy.data.meshes.new(f"pose{k}"); me.from_pydata(verts, edges, [])
    ob = bpy.data.objects.new(f"pose{k}", me); sc.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    bpy.ops.object.convert(target='CURVE')
    ob.data.bevel_depth = 0.012
    mat = bpy.data.materials.new(f"m{k}"); t = k / max(1, len(frames) - 1)
    mat.diffuse_color = (0.2 + 0.8 * t, 0.4, 1.0 - 0.8 * t, 1); ob.data.materials.append(mat)
    ob.select_set(False)
arm.hide_render = True
lo = mathutils.Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
hi = mathutils.Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
c = (lo + hi) / 2; size = max((hi - lo).length, 1.8)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.location = c + mathutils.Vector((1.0, -1.0, 0.25)).normalized() * size * 1.6
cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
floor = bpy.data.objects.new("floor", bpy.data.meshes.new("floor")); sc.collection.objects.link(floor)
floor.data.from_pydata([(lo.x - 1, lo.y - 1, 0), (hi.x + 1, lo.y - 1, 0), (hi.x + 1, hi.y + 1, 0), (lo.x - 1, hi.y + 1, 0)], [], [(0, 1, 2, 3)])
sc.render.engine = 'BLENDER_WORKBENCH'; sc.display.shading.color_type = 'MATERIAL'
sc.render.resolution_x, sc.render.resolution_y = 640, 480
sc.render.filepath = outp
bpy.ops.render.render(write_still=True)
print("RENDERED", outp, "frames", frames, "clip", act.name)
