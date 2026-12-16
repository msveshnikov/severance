"""Characters v3: detailed Tripo-generated models on the game's own skeleton.
blender -b --factory-startup -P build_characters_tripo.py -- [--no-render] [--only mark,helly] [--anims idle,walk]
    [--portraits]   (only re-render the UI portraits)

Source models: blender/tripo/src/<name>.glb (Tripo text-to-model, rigged by Tripo with the mixamo bone convention,
exported at 1024 px). For each one: turn it to face -Y, scale to the role's height, pose its arms down and legs
straight (the rest pose the animation library expects), bake that pose into the mesh, merge Tripo's skin weights
onto our 21 bones (lib_char2.SK names), build our armature on Tripo's joint positions and run the same animation
library as build_characters.py. Output contract is unchanged: assets/characters/<name>.gltf, anim_speeds.json,
assets/ui/portrait_<name>.png, renders/characters/*.png.
"""
import bpy
import sys
import os
import math
import json
from collections import defaultdict
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(__file__))
import build_characters as BC  # noqa: E402  (animation library, export, renders; main() is not run)
import lib_char2 as H  # noqa: E402
from lib_geo import ROOT, ASSETS, collection  # noqa: E402

SRC = os.path.join(ROOT, "blender", "tripo", "src")
MX = "mixamorig:"
PORTRAITS_ONLY = "--portraits" in BC.ARGS
SEAT_Z = 0.53          # hip height when seated (the old rig: 0.96 + SIT_HIPS.z)

# role -> height of the top of the head (m) and whether it is the wax statue
ROLES = {
    "mark": dict(top=1.80), "helly": dict(top=1.70), "dylan": dict(top=1.76), "irving": dict(top=1.86),
    "milchick": dict(top=1.82), "cobel": dict(top=1.71), "burt": dict(top=1.78), "casey": dict(top=1.68),
    "graner": dict(top=1.85), "keeper": dict(top=1.69), "kier": dict(top=1.88, statue=True),
}

# Tripo (mixamo) bone -> our bone
BONE_MAP = {"Hips": "hips", "Spine": "spine", "Spine1": "spine", "Spine2": "chest", "Neck": "neck", "Head": "head",
            "HeadTop_End": "head"}
for side, s in (("Left", "L"), ("Right", "R")):
    BONE_MAP.update({side + "Shoulder": "clavicle_" + s, side + "Arm": "upper_arm_" + s,
                     side + "ForeArm": "forearm_" + s, side + "Hand": "hand_" + s,
                     side + "UpLeg": "thigh_" + s, side + "Leg": "shin_" + s, side + "Foot": "foot_" + s,
                     side + "ToeBase": "foot_" + s, side + "Toe_End": "foot_" + s})
    for f in ("Thumb", "Index", "Middle", "Ring", "Pinky"):
        for k in range(1, 5):
            BONE_MAP["%sHand%s%d" % (side, f, k)] = "hand_" + s


def our_bone(tripo_name):
    n = tripo_name[len(MX):] if tripo_name.startswith(MX) else tripo_name
    return BONE_MAP.get(n)


def sk_dir(bn):
    h, t, _ = H.SK[bn]
    return (Vector(t) - Vector(h)).normalized()


def import_tripo(name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, name + ".glb"))
    new = [o for o in bpy.data.objects if o not in before]
    arm = next(o for o in new if o.type == "ARMATURE")
    mesh = max((o for o in new if o.type == "MESH"), key=lambda o: len(o.vertex_groups) * 1e6 + len(o.data.vertices))
    for o in new:
        if o not in (arm, mesh):
            bpy.data.objects.remove(o, do_unlink=True)
    return arm, mesh


def select_only(objs, active):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = active


def normalize(arm, mesh, top):
    """Face -Y (Tripo faces +X), feet on z=0, head top at `top`."""
    bpy.context.view_layer.update()
    fwd = arm.matrix_world @ arm.data.bones[MX + "LeftToe_End"].head_local - \
        arm.matrix_world @ arm.data.bones[MX + "LeftFoot"].head_local
    yaw = math.atan2(fwd.y, fwd.x)                 # current facing angle
    rot = -math.pi / 2 - yaw                       # turn it to -Y
    zs = [(mesh.matrix_world @ v.co).z for v in mesh.data.vertices]
    s = top / (max(zs) - min(zs))
    arm.matrix_world = Matrix.Translation((0, 0, -min(zs) * s)) @ Matrix.Rotation(rot, 4, "Z") @ \
        Matrix.Scale(s, 4) @ arm.matrix_world
    bpy.context.view_layer.update()
    select_only([arm, mesh], arm)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # recentre on x/y between the feet
    lf = arm.data.bones[MX + "LeftFoot"].head_local
    rf = arm.data.bones[MX + "RightFoot"].head_local
    hp = arm.data.bones[MX + "Hips"].head_local
    off = Vector((-(lf.x + rf.x) / 2, -hp.y, 0))
    arm.location += off
    bpy.context.view_layer.update()
    select_only([arm, mesh], arm)
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
    left = arm.data.bones[MX + "LeftArm"].head_local.x
    print("normalize %s: scale %.3f, left arm x %.3f (must be > 0)" % (mesh.name, s, left))


def pose_rest(arm):
    """Pose Tripo's skeleton into our rest pose: arms hanging like lib_char2.SK, legs straight down, feet forward."""
    pbs = arm.pose.bones
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")

    def aim(bone, end_bone, d):
        bpy.context.view_layer.update()
        pb = pbs[MX + bone]
        h = pb.head.copy()
        e = pbs[MX + end_bone].head.copy()
        cur = (e - h).normalized()
        r = cur.rotation_difference(d.normalized()).to_matrix().to_4x4()
        pb.matrix = Matrix.Translation(h) @ r @ Matrix.Translation(-h) @ pb.matrix
        bpy.context.view_layer.update()

    for side, s, sx in (("Left", "L", 1), ("Right", "R", -1)):
        aim(side + "Arm", side + "ForeArm", sk_dir("upper_arm_" + s))
        aim(side + "ForeArm", side + "Hand", sk_dir("forearm_" + s))
        aim(side + "Hand", side + "HandMiddle1", sk_dir("hand_" + s))
        aim(side + "UpLeg", side + "Leg", Vector((0, 0.0, -1)))
        aim(side + "Leg", side + "Foot", Vector((0, 0.02, -1)))
        aim(side + "Foot", side + "ToeBase", Vector((0, -0.92, -0.38)))
        aim(side + "ToeBase", side + "Toe_End", Vector((0, -1, 0)))
        # twist the whole arm about its own axis so the palm faces the thigh (thumb forward, -Y)
        bpy.context.view_layer.update()
        ua = pbs[MX + side + "Arm"]
        h = ua.head.copy()
        axis = (pbs[MX + side + "Hand"].head - h).normalized()
        thumb = pbs[MX + side + "HandThumb2"].head - pbs[MX + side + "Hand"].head
        cur = (thumb - thumb.dot(axis) * axis).normalized()
        want = Vector((-sx * 0.25, -1, 0))
        want = (want - want.dot(axis) * axis).normalized()
        ang = math.atan2(cur.cross(want).dot(axis), cur.dot(want))
        r = Matrix.Rotation(ang, 4, axis)
        ua.matrix = Matrix.Translation(h) @ r @ Matrix.Translation(-h) @ ua.matrix
        bpy.context.view_layer.update()
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()
    return {pb.name[len(MX):]: (arm.matrix_world @ pb.head, arm.matrix_world @ pb.tail) for pb in pbs}


def bake_and_merge(arm, mesh):
    """Apply the posed armature to the mesh, then merge vertex groups onto our bone names."""
    mod = next(m for m in mesh.modifiers if m.type == "ARMATURE")
    select_only([mesh], mesh)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    old = {g.index: g.name for g in mesh.vertex_groups}
    acc = []
    for v in mesh.data.vertices:
        w = defaultdict(float)
        for g in v.groups:
            tgt = our_bone(old[g.group])
            if tgt and g.weight > 0:
                w[tgt] += g.weight
        acc.append(w)
    mesh.vertex_groups.clear()
    groups = {bn: mesh.vertex_groups.new(name=bn) for bn in H.ORDER if bn != "root"}
    lost = 0
    for i, w in enumerate(acc):
        tot = sum(w.values())
        if tot <= 0:
            lost += 1
            continue
        top = sorted(w.items(), key=lambda kv: -kv[1])[:4]
        tt = sum(x for _, x in top)
        for bn, x in top:
            groups[bn].add([i], x / tt, "REPLACE")
    print("merged weights, %d unweighted verts" % lost)
    mesh.parent = None
    bpy.data.objects.remove(arm, do_unlink=True)


def build_rig(name, coll, J):
    """Our armature (lib_char2 bone names/hierarchy) on Tripo's joint positions."""
    def hd(n):
        return J[n][0]

    pts = {
        "root": (Vector((0, 0, 0)), Vector((0, 0, 0.12))),
        "hips": (hd("Hips"), hd("Spine")),
        "spine": (hd("Spine"), hd("Spine2")),
        "chest": (hd("Spine2"), hd("Neck")),
        "neck": (hd("Neck"), hd("Head")),
        "head": (hd("Head"), hd("HeadTop_End")),
    }
    for side, s in (("Left", "L"), ("Right", "R")):
        pts.update({
            "clavicle_" + s: (hd(side + "Shoulder"), hd(side + "Arm")),
            "upper_arm_" + s: (hd(side + "Arm"), hd(side + "ForeArm")),
            "forearm_" + s: (hd(side + "ForeArm"), hd(side + "Hand")),
            "hand_" + s: (hd(side + "Hand"), hd(side + "HandMiddle4")),
            "thigh_" + s: (hd(side + "UpLeg"), hd(side + "Leg")),
            "shin_" + s: (hd(side + "Leg"), hd(side + "Foot")),
            "foot_" + s: (hd(side + "Foot"), hd(side + "Toe_End")),
        })
    a = bpy.data.armatures.new(name + "_rig")
    rig = bpy.data.objects.new(name + "_rig", a)
    coll.objects.link(rig)
    select_only([rig], rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for bn in H.ORDER:
        h, t = pts[bn]
        if (t - h).length < 0.01:
            t = h + sk_dir(bn) * 0.05
        eb = a.edit_bones.new(bn)
        eb.head, eb.tail = h, t
        eb.roll = 0
        p = H.SK[bn][2]
        if p:
            eb.parent = a.edit_bones[p]
            eb.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return rig


def tidy_material(name, mesh):
    for i, m in enumerate(mesh.data.materials):
        m.name = "char_%s" % name if i == 0 else "char_%s_%d" % (name, i)
        bsdf = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf:
            for k, v in (("Metallic", 0.0), ("Roughness", 0.82)):
                inp = bsdf.inputs.get(k)
                if inp and not inp.is_linked:
                    inp.default_value = v
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image:
                n.image.name = "char_%s_albedo" % name


def build_human(name, role):
    coll = collection(name)
    arm, mesh = import_tripo(name)
    for o in (arm, mesh):
        for c in o.users_collection:
            c.objects.unlink(o)
        coll.objects.link(o)
    normalize(arm, mesh, role["top"])
    J = pose_rest(arm)
    bake_and_merge(arm, mesh)
    rig = build_rig(name, coll, J)
    mesh.name = name + "_body"
    mesh.parent = rig
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    tidy_material(name, mesh)
    H.SIT_HIPS = Vector((0, 0.05, SEAT_Z - rig.data.bones["hips"].head_local.z))
    lib = BC.STATUE_LIB if role.get("statue") else [x for x in BC.LIB if (BC.ANIMS is None or x[0] in BC.ANIMS)]
    for an, frames, fn, loop in lib:
        BC.make_action(rig, an, frames, fn, loop)
    print("%s: %d tris, hips %.3f, sit offset %.3f" % (name, sum(len(p.vertices) - 2 for p in mesh.data.polygons),
                                                       rig.data.bones["hips"].head_local.z, H.SIT_HIPS.z))
    return rig, [mesh]


def _seg_dist(p, a, b):
    ab = b - a
    t = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * t)).length


def build_goat(top=0.62):
    """The goat: Tripo's quadruped rig is unreliable, so the mesh gets our GOAT_BONES rig with distance weights."""
    coll = collection("goat")
    arm, mesh = import_tripo("goat")
    for c in mesh.users_collection:
        c.objects.unlink(mesh)
    coll.objects.link(mesh)
    bpy.context.view_layer.update()
    head = arm.matrix_world @ arm.data.bones["tripo::Head_3"].head_local
    tail = arm.matrix_world @ arm.data.bones["tripo::Tail_0"].head_local
    fwd = head - tail
    mw = mesh.matrix_world.copy()
    for m in list(mesh.modifiers):
        mesh.modifiers.remove(m)
    mesh.parent = None
    mesh.matrix_world = mw
    bpy.data.objects.remove(arm, do_unlink=True)
    mesh.vertex_groups.clear()
    yaw = math.atan2(fwd.y, fwd.x)
    zs = [(mesh.matrix_world @ v.co).z for v in mesh.data.vertices]
    s = top / (max(zs) - min(zs))
    mesh.matrix_world = Matrix.Translation((0, 0, -min(zs) * s)) @ Matrix.Rotation(-math.pi / 2 - yaw, 4, "Z") @ \
        Matrix.Scale(s, 4) @ mesh.matrix_world
    select_only([mesh], mesh)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    V = [v.co.copy() for v in mesh.data.vertices]
    cx = (min(p.x for p in V) + max(p.x for p in V)) / 2
    cy = (min(p.y for p in V) + max(p.y for p in V)) / 2
    for v in mesh.data.vertices:
        v.co.x -= cx
        v.co.y -= cy
    V = [v.co.copy() for v in mesh.data.vertices]
    ymin, ymax = min(p.y for p in V), max(p.y for p in V)
    # hooves: the lowest verts, split into four by side and front/back
    low = [p for p in V if p.z < 0.05]
    ymid = sum(p.y for p in low) / len(low)
    hoof = {}
    for nm, sx, front in (("FL", 1, True), ("FR", -1, True), ("BL", 1, False), ("BR", -1, False)):
        pts = [p for p in low if (p.x * sx > 0) and ((p.y < ymid) == front)]
        hoof[nm] = sum(pts, Vector()) / len(pts) if pts else None
    # our default goat spans y -0.42..0.29 and z 0..0.66: map its bones onto this mesh
    sy = (ymax - ymin) / 0.71
    sz = top / 0.66

    def mp(p):
        return Vector((p[0] * sy, ymin + (p[1] + 0.42) * sy, p[2] * sz))

    bones = {}
    for bn in BC.GOAT_ORDER:
        h, t, par = BC.GOAT_BONES[bn]
        bones[bn] = [mp(h), mp(t), par]
    bones["root"][0], bones["root"][1] = Vector((0, 0, 0)), Vector((0, 0, 0.1))
    for nm, hp in hoof.items():
        if hp is not None:
            b = bones["leg_" + nm]
            b[0] = Vector((hp.x, hp.y, b[0].z))
            b[1] = Vector((hp.x, hp.y, 0.0))
    a = bpy.data.armatures.new("goat_rig")
    rig = bpy.data.objects.new("goat_rig", a)
    coll.objects.link(rig)
    select_only([rig], rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for bn in BC.GOAT_ORDER:
        h, t, par = bones[bn]
        eb = a.edit_bones.new(bn)
        eb.head, eb.tail = h, t
        if par:
            eb.parent = a.edit_bones[par]
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    # weights
    leg_top = min(bones["leg_" + n][0].z for n in hoof)
    groups = {bn: mesh.vertex_groups.new(name=bn) for bn in BC.GOAT_ORDER if bn != "root"}
    trunk = ["body", "neck", "head", "tail"]
    for i, p in enumerate(V):
        w = {}
        if p.z < leg_top + 0.03:
            front = p.y < ymid
            nm = ("F" if front else "B") + ("L" if p.x > 0 else "R")
            k = max(0.0, min(1.0, (leg_top + 0.03 - p.z) / 0.07))
            w["leg_" + nm] = k
            if k < 1:
                w["body"] = 1 - k
        else:
            ds = {bn: _seg_dist(p, bones[bn][0], bones[bn][1]) for bn in trunk}
            inv = {bn: 1.0 / max(d, 0.005) ** 4 for bn, d in ds.items()}
            top2 = sorted(inv.items(), key=lambda kv: -kv[1])[:2]
            tot = sum(x for _, x in top2)
            w = {bn: x / tot for bn, x in top2}
        for bn, x in w.items():
            if x > 0.001:
                groups[bn].add([i], x, "REPLACE")
    mesh.name = "goat_body"
    mesh.parent = rig
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    tidy_material("goat", mesh)
    P = BC.GoatPoser(rig)
    for an, frames, fn, loop in BC.GOAT_LIB:
        BC.make_action(rig, an, frames, fn, loop, poser=P)
    print("goat: %d tris, hooves %s" % (sum(len(p.vertices) - 2 for p in mesh.data.polygons),
                                        {k: (round(v.x, 2), round(v.y, 2)) for k, v in hoof.items() if v}))
    return rig, [mesh]


def portrait(rig, name):
    """UI portrait framed on this character's own head (heights and head sizes vary a lot)."""
    import lib_render as R
    P = BC.Poser(rig)
    BC.pose_at(rig, P, BC.A_idle, 0.0)
    bpy.context.view_layer.update()
    neck = rig.matrix_world @ rig.pose.bones["neck"].head
    dg = bpy.context.evaluated_depsgraph_get()
    pts = []
    for ob in rig.children:
        ev = ob.evaluated_get(dg)
        me = ev.to_mesh()
        pts += [ev.matrix_world @ v.co for v in me.vertices if (ev.matrix_world @ v.co).z > neck.z]
        ev.to_mesh_clear()
    top = max(p.z for p in pts)
    hh = top - neck.z                                  # chin-ish to the top of the hair
    head = [p for p in pts if p.z > neck.z + 0.3 * hh]
    cx = sum(p.x for p in head) / len(head)
    cy = sum(p.y for p in head) / len(head)
    bottom = neck.z - 0.75 * hh                        # down to the upper chest
    tgt = Vector((cx, cy, (top + bottom) / 2 + 0.03 * hh))
    k = (top - bottom) * 1.28 * 70 / 36 / Vector((0.42, -1.45, 0.12)).length
    sc = bpy.context.scene
    old = (sc.render.resolution_x, sc.render.resolution_y)
    sc.render.film_transparent = True
    sc.render.resolution_x = sc.render.resolution_y = 256
    gp = bpy.data.objects.get("PREVIEW_GROUND")
    if gp:
        gp.hide_render = True
    R.camera(loc=tuple(tgt + Vector((0.42, -1.45, 0.12)) * k), target=tuple(tgt), lens=70)
    R.render(os.path.join(ASSETS, "ui", "portrait_%s.png" % name))
    sc.render.film_transparent = False
    sc.render.resolution_x, sc.render.resolution_y = old
    if gp:
        gp.hide_render = False


def main():
    speeds = {}
    if not PORTRAITS_ONLY and (not BC.ONLY or "goat" in BC.ONLY) and os.path.exists(os.path.join(SRC, "goat.glb")):
        BC.setup_scene()
        rig, meshes = build_goat()
        BC.export_char(rig, os.path.join(ASSETS, "characters", "goat.gltf"))
        print("built goat")
        if not BC.NO_RENDER:
            BC.render_char(rig, meshes, "goat", goat=True)
    for name, role in ROLES.items():
        if BC.ONLY and name not in BC.ONLY:
            continue
        if not os.path.exists(os.path.join(SRC, name + ".glb")):
            print("SKIP (no source)", name)
            continue
        BC.setup_scene()
        rig, meshes = build_human(name, role)
        if name == "mark":
            for an, fr in BC.SPEED_ANIMS.items():
                speeds[an] = BC.measure_speed(rig, an, fr)
        if not PORTRAITS_ONLY:
            BC.export_char(rig, os.path.join(ASSETS, "characters", name + ".gltf"))
            print("built", name)
            if not BC.NO_RENDER:
                BC.render_char(rig, meshes, name, statue=role.get("statue", False))
        if not BC.NO_RENDER:
            portrait(rig, name)
    if speeds and not PORTRAITS_ONLY:
        json.dump(dict(speeds_mps=speeds, fps=BC.FPS),
                  open(os.path.join(ASSETS, "characters", "anim_speeds.json"), "w"), indent=1)
        print("speeds", speeds)
    print("DONE")


if __name__ == "__main__":
    main()
