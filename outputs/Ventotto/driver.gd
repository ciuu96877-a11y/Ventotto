extends Node3D
const Hands = preload("res://hands.gd")
const AHEAD := Vector3(0,-.19612,.98058) # Which way a hand points that works something.
const TURNED := ["traction","brake","reverser","master","radio"] # Taken into the hand; everything else is pressed with a finger.
var skeleton: Skeleton3D
var hand_rig := {}
var arm := 0.0 # How far a wrist gets from its shoulder.
var body: Node3D
var head_id := -1
var exterior := false
var figure: MeshInstance3D
var whole: Mesh
var headless: Mesh
var rest_rotations: Array[Quaternion] = []
# What each hand works, how long it stays there, how near it is, where its fingertip is as seen from the wrist.
# Going straight to another control, it glides there from where it is (`from` and `at` are in the space of the cab).
var hands := {
    "l":{"control":"","hold":0.0,"blend":0.0,"finger":AHEAD*.10,"glide":0.0,"at":Vector3.ZERO,"from":Vector3.ZERO},
    "r":{"control":"","hold":0.0,"blend":0.0,"finger":AHEAD*.10,"glide":0.0,"at":Vector3.ZERO,"from":Vector3.ZERO},
}
var standing := false
var combat := false
var guard := false
var strike := 0.0
var gesture_clock := 0.0
var upright := 0.0 # 0 on the stool, 1 standing at the controls; main.gd moves it when N is pressed.
var collar: MeshInstance3D
# On foot: main.gd moves the body around the tram and its own Idle / Walk clips animate it.
var roam := false
var roam_at := Vector3.ZERO
var roam_yaw := 0.0
var roam_speed := 0.0
var walker: AnimationPlayer
var strolling := false

func setup() -> void:
    body = preload("res://assets/people/luca.glb").instantiate()
    add_child(body)
    position = Vector3(0.028, 0.59, 5.55)
    for player in body.find_children("*", "AnimationPlayer", true, false):
        player.stop()
        player.active = false
        walker = player
    skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
    skeleton.reset_bone_poses()
    for i in skeleton.get_bone_count(): rest_rotations.append(skeleton.get_bone_pose_rotation(i))
    head_id = skeleton.find_bone("head")
    hand_rig = Hands.rig(skeleton)
    arm = limb_length("upperarm_l","lowerarm_l","hand_l")
    # Slight forward lean; the spine, pelvis and clothing retain their real skinning.
    var spine := skeleton.find_bone("spine_02")
    skeleton.set_bone_pose_rotation(spine, rest_rotations[spine] * Quaternion(Vector3.RIGHT, 0.10))
    skeleton.force_update_all_bone_transforms()
    for side in ["l", "r"]:
        var sign_x := 1.0 if side == "l" else -1.0
        pose_limb("thigh_"+side, "calf_"+side, "foot_"+side, Vector3(sign_x*0.20, 0.51, 0.57), Vector3(0,0,1))
        for finger in ["index", "middle", "ring", "pinky"]:
            for part in ["01","02","03"]:
                var id := skeleton.find_bone(finger+"_"+part+"_"+side)
                if id >= 0: skeleton.set_bone_pose_rotation(id, rest_rotations[id])
    # A separate neckless mesh prevents seeing one's own face from inside the head.
    # Skinning and the complete exterior model are retained, without shrinking bones.
    figure = skeleton.get_node("Body")
    whole = figure.mesh
    headless = trimmed(whole)
    # Looking straight down, the open collar would show the inside of the body; close it.
    var neck := BoneAttachment3D.new()
    skeleton.add_child(neck)
    neck.bone_name = "neck_01"
    var disc := CylinderMesh.new()
    disc.top_radius = .11
    disc.bottom_radius = .11
    disc.height = .004
    disc.radial_segments = 16
    disc.rings = 1
    var shade := StandardMaterial3D.new()
    shade.albedo_color = Color("#3d443d") # Like the jacket: over the shoulder one sees a collar, not a hole.
    shade.roughness = 1.0
    disc.material = shade
    collar = MeshInstance3D.new()
    collar.mesh = disc
    collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    neck.add_child(collar)
    collar.position = Vector3(0,-.05,0)
    set_exterior(false)

func trimmed(original: Mesh) -> ArrayMesh:
    var cut := ArrayMesh.new()
    for surface in original.get_surface_count():
        var arrays := original.surface_get_arrays(surface)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
        var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
        var kept := PackedInt32Array()
        for triangle in range(0,indices.size(),3):
            # Green marks the skin, which goes lower than the collar around it.
            var limit := 1.35 if colors[indices[triangle]].g>.5 else 1.47
            if vertices[indices[triangle]].y < limit and vertices[indices[triangle+1]].y < limit and vertices[indices[triangle+2]].y < limit:
                kept.append_array(indices.slice(triangle,triangle+3))
        if kept.is_empty(): continue
        arrays[Mesh.ARRAY_INDEX]=kept
        cut.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
        cut.surface_set_material(cut.get_surface_count()-1,original.surface_get_material(surface))
    return cut

func set_exterior(value: bool) -> void:
    exterior = value
    if skeleton == null: return
    collar.visible = not value
    figure.mesh = whole if value else headless

func aim_bone(id: int, child_id: int, target: Vector3) -> void:
    var pose := skeleton.get_bone_global_pose(id)
    var direction := (target - pose.origin).normalized()
    var current := (skeleton.get_bone_global_pose(child_id).origin-pose.origin).normalized()
    pose.basis = Basis(Quaternion(current, direction)) * pose.basis
    skeleton.set_bone_global_pose_override(id, pose, 1.0, true)
    skeleton.force_update_all_bone_transforms()

func bone_length(from: String, to: String) -> float:
    return skeleton.get_bone_global_rest(skeleton.find_bone(from)).origin.distance_to(skeleton.get_bone_global_rest(skeleton.find_bone(to)).origin)

## How far it stretches: never quite straight.
func limb_length(upper: String, lower: String, end: String) -> float:
    return (bone_length(upper,lower)+bone_length(lower,end))*0.95

func pose_limb(upper: String, lower: String, end: String, target: Vector3, pole: Vector3) -> void:
    var a := skeleton.find_bone(upper)
    var b := skeleton.find_bone(lower)
    var c := skeleton.find_bone(end)
    var start := skeleton.get_bone_global_pose(a).origin
    var length_a := bone_length(upper,lower)
    var length_b := bone_length(lower,end)
    var delta := target - start
    var distance := clampf(delta.length(), absf(length_a-length_b)+0.05, limb_length(upper,lower,end))
    var forward := delta.normalized()
    var bend := (pole-forward*pole.dot(forward)).normalized()
    var along := (length_a*length_a+distance*distance-length_b*length_b)/(2.0*distance)
    var elbow := start+forward*along+bend*sqrt(maxf(0.0,length_a*length_a-along*along))
    aim_bone(a,b,elbow)
    aim_bone(b,c,start+forward*distance)

## Where the wrist goes, in the space of the skeleton, for this hand to be on its control.
func wrist_at(cab: Node3D, state: Dictionary) -> Vector3:
    var wrist:Vector3=skeleton.to_local(cab.grip(state.control))-(AHEAD*.10 if state.control in TURNED else state.finger)
    return wrist.lerp(skeleton.to_local(cab.to_global(state.from)),smoothstep(0.0,1.0,state.glide))

## How much further the shoulder has to come for this hand to be where it goes.
func short_by(cab: Node3D, side: String) -> Vector3:
    var way:=wrist_at(cab,hands[side])-skeleton.get_bone_global_pose(skeleton.find_bone("upperarm_"+side)).origin
    return way.normalized()*maxf(0.0,way.length()-arm)*smoothstep(0.0,1.0,hands[side].blend)

func touch_control(control: String) -> void:
    if standing or control.is_empty(): return
    var state: Dictionary = hands["l" if control in ["traction","reverser","bell"] else "r"]
    if state.blend>0.0 and state.control!=control:
        state.from = state.at
        state.glide = 1.0
    state.control = control
    state.hold = 0.52 if control in ["traction","brake"] else 0.35

func set_standing(value: bool) -> void:
    standing=value
    combat=false
    rotation.y=0.0
    for state in hands.values(): state.hold=0.0;state.blend=0.0
    guard=false
    strike=0.0

func punch() -> void:
    strike=0.48

func animate_controls(cab: Node3D, dt: float) -> void:
    if skeleton == null: return
    gesture_clock+=dt
    strike=maxf(0.0,strike-dt)
    skeleton.clear_bones_global_pose_override()
    if roam and not standing and walker!=null:
        if not strolling:
            strolling=true
            walker.active=true
        var clip:="Walk" if roam_speed>.15 else "Idle"
        if walker.current_animation!=clip: walker.play(clip,.2)
        walker.speed_scale=0.0 if dt==0.0 else clampf(roam_speed/1.22,.6,2.0) if clip=="Walk" else 1.0 # On pause nobody moves.
        scale=Vector3.ONE*(1.0 if exterior else .86)
        position=roam_at
        rotation.y=roam_yaw
        for state in hands.values(): state.hold=0.0;state.blend=0.0
        if strike>0.0:
            # A punch thrown over the walk cycle.
            pose_limb("upperarm_r","lowerarm_r","hand_r",Vector3(-.23,1.2,.2).lerp(Vector3(-.06,1.46,.66),sin((1.0-strike/.48)*PI)),Vector3(-.32,-1,-.12))
        return
    if strolling:
        # Back at the controls: the posed body takes over from the walk clips.
        strolling=false
        walker.stop()
        walker.active=false
        skeleton.reset_bone_poses()
    var lean := 0.0
    var reach := 0.0
    for side in hands:
        var state: Dictionary=hands[side]
        state.hold=maxf(0.0,state.hold-dt)
        state.blend=move_toward(state.blend,1.0 if state.hold>0.0 else 0.0,dt*(4.8 if state.hold>0.0 else 2.8))
        state.glide=move_toward(state.glide,0.0,dt*4.8)
        lean+=state.blend*(1.0 if side=="l" else -1.0)
        reach=maxf(reach,state.blend)
    # `upright` blends the stool pose into standing at the controls, feet on the floor.
    var up:=smoothstep(0.0,1.0,upright)
    # The windshield is low, so the standing eye point is too. Seen from the inside the body is
    # drawn a little smaller to keep the shoulders under the camera; from outside it is full size.
    var shrink:=1.0 if exterior or standing else lerpf(1.0,.86,up)
    scale=Vector3.ONE*shrink
    position=Vector3(0,1.09,4.40) if standing else Vector3(.028,.59,5.55).lerp(Vector3(roam_at.x,1.08,roam_at.z),up)
    rotation.y=PI if standing else rotate_toward(rotation.y,0.0,dt*9.0) # After a walk the driver turns back to the controls.
    var spine:=skeleton.find_bone("spine_02")
    skeleton.set_bone_pose_rotation(spine,rest_rotations[spine]*Quaternion(Vector3.RIGHT,0.03 if standing else lerpf(.10+reach*.04,.12+reach*.07,up)))
    for i in skeleton.get_bone_count():
        var name:=skeleton.get_bone_name(i)
        if "arm_" in name or "hand_" in name or "thigh_" in name or "calf_" in name or "foot_" in name:
            skeleton.set_bone_pose_rotation(i,rest_rotations[i])
    skeleton.force_update_all_bone_transforms()
    # Seen from outside, the driver leans over to what they work, and further if an arm is too short. Through their
    # own eyes the body would come into view right below: there it stays, and the shoulder alone goes along with the hand.
    if exterior and not standing:
        position+=Vector3(lean*lerpf(.08,.15,up),0,reach*lerpf(.11,.08,up))
        for side:String in hands:
            if hands[side].blend<=0.0 or not cab.controls.has(hands[side].control): continue
            var way:=short_by(cab,side)
            position+=Vector3(way.x,maxf(way.y,-.05),way.z)
    for side in ["l","r"]:
        var sign_x:=1.0 if side=="l" else -1.0
        if not standing:
            var foot:=Vector3(.028+sign_x*.20,1.10,6.12).lerp(Vector3(roam_at.x+sign_x*.12,1.225,roam_at.z+.07),up)
            pose_limb("thigh_"+side,"calf_"+side,"foot_"+side,(foot-position)/shrink,Vector3(0,0,1))
        var state:Dictionary=hands[side]
        var target:=Vector3(sign_x*.235,.98,.28).lerp(Vector3(sign_x*.25,.90,.12),up)
        if strike>0.0 and side=="r" and up>.5 and not standing:
            target=target.lerp(Vector3(-.06,1.46,.66),sin((1.0-strike/.48)*PI))
        var curl:=.3
        var pointing:=false
        if standing:
            target=Vector3(sign_x*.22,1.28,.34) if combat else Vector3(sign_x*.23,.94,.13)
            if guard: target=Vector3(sign_x*.16,1.45,.32)
            if strike>0.0 and side=="r":
                var amount:=sin((1.0-strike/.48)*PI)
                target=target.lerp(Vector3(-.10,1.38,.59),amount)
            curl=1.2 if combat else .3
        elif state.blend>0.0 and cab.controls.has(state.control):
            var wrist:=wrist_at(cab,state)
            state.at=cab.to_local(skeleton.to_global(wrist))
            target=target.lerp(wrist,state.blend)
            target.y+=sin(state.blend*PI)*.045
            pointing=not state.control in TURNED and state.blend>.4
            curl=lerpf(.3,.95,state.blend)
            var shoulder:=skeleton.find_bone("upperarm_"+side)
            var pose:=skeleton.get_bone_global_pose(shoulder)
            pose.origin+=short_by(cab,side)
            skeleton.set_bone_global_pose_override(shoulder,pose,1.0,true)
            skeleton.force_update_all_bone_transforms()
        target.y+=sin(gesture_clock*1.7)*.002
        pose_limb("upperarm_"+side,"lowerarm_"+side,"hand_"+side,target,Vector3(sign_x*.32,-1,-.12))
        if not standing and state.blend>.01: orient_palm(side,state.blend)
        var fingers:Dictionary=Hands.shape(hand_rig,side,curl,pointing)
        for id:int in fingers: skeleton.set_bone_pose_rotation(id,fingers[id])
        if pointing: # The next frame brings the tip of the finger to the button.
            skeleton.force_update_all_bone_transforms()
            state.finger=skeleton.get_bone_global_pose(skeleton.find_bone("index_03_"+side))*Vector3(0,.022,0)-skeleton.get_bone_global_pose(skeleton.find_bone("hand_"+side)).origin
    skeleton.force_update_all_bone_transforms()

func orient_palm(side: String,weight: float) -> void:
    var hand:=skeleton.find_bone("hand_"+side)
    var index:=skeleton.find_bone("index_01_"+side)
    var middle:=skeleton.find_bone("middle_01_"+side)
    var pinky:=skeleton.find_bone("pinky_01_"+side)
    var pose:=skeleton.get_bone_global_pose(hand)
    var original:=pose.basis.get_rotation_quaternion()
    var forward:=(skeleton.get_bone_global_pose(middle).origin-pose.origin).normalized()
    var desired:=AHEAD
    var turn:=Basis(Quaternion(forward,desired))
    var across:=turn*(skeleton.get_bone_global_pose(pinky).origin-skeleton.get_bone_global_pose(index).origin)
    across=(across-desired*across.dot(desired)).normalized()
    var roll:=across.signed_angle_to(Vector3.RIGHT if side=="l" else Vector3.LEFT,desired)
    var aimed:=Basis(Quaternion(desired,roll))*turn*pose.basis
    var goal:=aimed.get_rotation_quaternion()
    var angle:=original.angle_to(goal)
    pose.basis=Basis(original.slerp(goal,weight*minf(1.0,.48/maxf(angle,.001))))
    skeleton.set_bone_global_pose_override(hand,pose,1.0,true)
