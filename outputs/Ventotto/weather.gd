extends Node3D
const Mirror := preload("res://mirror.gd")
const STRIPS := 512 # Sectors of glass around the wiper's pivot, a full circle of them.
const REFILL := 11.5 # Seconds of rain until a wiped strip is as wet as before.
var vehicle: Node3D
var cab: Node3D
var route: Node3D
var rain: MultiMeshInstance3D
var splashes: MultiMeshInstance3D
var rain_material: ShaderMaterial
var splash_material: ShaderMaterial
var applied := false
var rain_level := 0.0
var puddle_level := 0.0
var weather_time := 0.0
var rain_origin := Vector3.INF
var along := 0.0 # Where the tram is on its route: the street lamps nearest to it light up the drops.
var lit_from := 1<<30
var last_eye := Vector3.INF
var last_camera: Camera3D
var drift := Vector3.ZERO
var tram_at := Transform3D(Basis.IDENTITY,Vector3.INF) # Not known yet: what the shaders were told last outlives a shift.
var wiped_at := PackedFloat32Array() # weather_time when each strip was last wiped.
var strips: ImageTexture
var last_wiper_angle := -0.40

func instances(count: int, shader: Shader, size: Vector2) -> MultiMeshInstance3D:
    var material := ShaderMaterial.new()
    material.shader = shader
    var mesh := QuadMesh.new()
    mesh.size = size
    mesh.material = material
    var multi := MultiMesh.new()
    multi.transform_format = MultiMesh.TRANSFORM_3D
    multi.use_custom_data = true
    multi.mesh = mesh
    multi.instance_count = count
    var rng := RandomNumberGenerator.new()
    rng.seed = 9128
    for i in count:
        multi.set_instance_transform(i,Transform3D.IDENTITY)
        multi.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
    multi.custom_aabb = AABB(Vector3(-45,0,-45),Vector3(90,22,90))
    var node := MultiMeshInstance3D.new()
    node.multimesh = multi
    node.layers = Mirror.AIR
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(node)
    return node

func setup(tram: Node3D, model: Node3D, cabin: Node3D, line: Node3D) -> void:
    vehicle=tram
    cab=cabin
    route=line
    rain=instances(10000,preload("res://rain_world.gdshader"),Vector2.ONE)
    splashes=instances(900,preload("res://rain_splash.gdshader"),Vector2.ONE)
    rain_material=rain.multimesh.mesh.material
    splash_material=splashes.multimesh.mesh.material
    wiped_at.resize(STRIPS)
    wiped_at.fill(-1e6)
    strips = ImageTexture.create_from_image(strips_image())
    var pivot := vehicle.to_local(cab.pivots["wiper"].global_position)
    var glass := ShaderMaterial.new()
    glass.shader = load("res://rain_glass_web.gdshader" if OS.has_feature("web") else "res://rain_glass.gdshader")
    glass.set_shader_parameter("wiped_at",strips)
    glass.set_shader_parameter("grain",load("res://assets/surfaces/noise.png"))
    # All panes that move together are drawn at once: those of the body, and those of each door.
    var panes := {}
    for node: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
        var tag := str(node.name).to_lower()
        if not (tag.begins_with("side pane") or tag.begins_with("windshield glass")): continue
        node.layers=0 # The new pane takes the place of the old solid box.
        var box := node.get_aabb()
        var side := box.size.x < 0.025
        var size := Vector2(box.size.z if side else box.size.x,box.size.y)
        var turn := Basis(Vector3.UP,PI*.5 if side else 0.0)
        var local := vehicle.to_local(node.to_global(box.get_center()))
        var from_pivot := Vector2(local.x-pivot.x,local.y-pivot.y) if not side and local.z>6.0 else Vector2(99,99) # Out of the wiper's reach.
        var frame := node.get_parent()
        if not panes.has(frame): panes[frame] = []
        panes[frame].append([node.transform*Transform3D(turn.scaled_local(Vector3(size.x,size.y,1)),box.get_center()),Color(size.x,size.y,from_pivot.x,from_pivot.y)])
    for frame: Node3D in panes:
        var multi := MultiMesh.new()
        multi.transform_format = MultiMesh.TRANSFORM_3D
        multi.use_custom_data = true
        multi.mesh = QuadMesh.new()
        multi.mesh.material = glass
        multi.instance_count = panes[frame].size()
        for i in multi.instance_count:
            multi.set_instance_transform(i,panes[frame][i][0])
            multi.set_instance_custom_data(i,panes[frame][i][1])
        var node := MultiMeshInstance3D.new()
        node.name = "Glass"
        node.multimesh = multi
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        node.layers = Mirror.INSIDE
        frame.add_child(node)
    set_weather(0.0,0.0)

## `falling` is the rain right now, `lying` the water already on the ground; both 0..1.
func set_weather(falling: float,lying: float) -> void:
    if absf(falling-rain_level)<.002 and absf(lying-puddle_level)<.002 and applied: return
    applied=true
    rain_level=falling
    puddle_level=lying
    rain.visible=falling>.01
    splashes.visible=maxf(falling,lying)>.01
    for shared: Array in [["rain_falling",falling],["wetness",maxf(falling,lying)],["puddle_level",lying],["glass_water",maxf(falling,lying*.3)]]:
        RenderingServer.global_shader_parameter_set(shared[0],shared[1])

func update_weather(dt: float, camera: Camera3D, wiper: bool, paused: bool, speed := 0.0) -> void:
    var angle: float = cab.pivots["wiper"].rotation.z
    if wiper or cab.wiper_phase>0.0: wipe(last_wiper_angle,angle) # Switched off, the blade still wipes on its way home.
    last_wiper_angle=angle
    if not paused: # The clouds drift on a dry day too.
        weather_time+=dt
        RenderingServer.global_shader_parameter_set("weather_time",weather_time)
    follow_tram()
    if not splashes.visible: return
    var at := camera.global_position
    if last_camera!=camera or last_eye.distance_to(at)>3.0: drift=Vector3.ZERO # A cut, not a move.
    elif dt>0.0 and not paused: drift=drift.lerp((at-last_eye)/dt,minf(1.0,dt*9.0))
    last_camera=camera
    last_eye=at
    rain_material.set_shader_parameter("drift",drift)
    splash_material.set_shader_parameter("rolling",speed)
    var origin := at.snapped(Vector3(8,1000,8))
    origin.y=0.0
    if origin!=rain_origin:
        rain_origin=origin
        for node in [rain,splashes]: node.global_position=origin
    var first: int = roundi((along-route.LAMPS.x)/route.LAMPS.y)-1
    if first!=lit_from:
        lit_from=first
        var lamps := PackedVector3Array()
        for i in 3:
            for side in [-1,1]: lamps.append(route.lamp_at(first+i,side))
        rain_material.set_shader_parameter("lamps",lamps)

## Much is drawn by its place in the tram, so the shaders hear of every move in the same tick: a tick later,
## at full speed, they would be a quarter of a metre off.
func follow_tram() -> void:
    if vehicle.global_transform==tram_at: return
    tram_at=vehicle.global_transform
    RenderingServer.global_shader_parameter_set("tram_inverse",Projection(tram_at.affine_inverse()))
    RenderingServer.global_shader_parameter_set("tram_along",fposmod(along,route.AROUND*19.0)) # Lamps and houses go on in step.

func strips_image() -> Image:
    return Image.create_from_data(STRIPS,1,false,Image.FORMAT_RF,wiped_at.to_byte_array())

## The blade has moved from one angle to another and dried the strips on its way, softly at both ends.
## The shader lets the water back in as weather_time goes on.
func wipe(a: float,b: float) -> void:
    var from := minf(a,b)-.05
    var to := maxf(a,b)+.05
    for i in range(floori((from-.03)*STRIPS/TAU),ceili((to+.03)*STRIPS/TAU)):
        var middle := (i+.5)*TAU/STRIPS
        var left := clampf(maxf(from-middle,middle-to)/.03,0.0,1.0)
        var strip := posmod(i,STRIPS)
        wiped_at[strip]=maxf(wiped_at[strip],weather_time-left*REFILL)
    strips.update(strips_image())
