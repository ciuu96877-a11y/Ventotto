extends Node3D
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
var tram_at := Transform3D()
var wiped_at := PackedFloat32Array() # weather_time when each strip was last wiped.
var strips: ImageTexture
var last_wiper_angle := -0.40
var road_materials: Array[ShaderMaterial] = []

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
    multi.custom_aabb = AABB(Vector3(-40,0,-40),Vector3(80,22,80))
    var node := MultiMeshInstance3D.new()
    node.multimesh = multi
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(node)
    return node

func setup(tram: Node3D, model: Node3D, cabin: Node3D, line: Node3D) -> void:
    vehicle=tram
    cab=cabin
    route=line
    rain=instances(10000,preload("res://rain_world.gdshader"),Vector2(0.017,0.32))
    splashes=instances(360,preload("res://rain_splash.gdshader"),Vector2(0.19,0.19))
    rain_material=rain.multimesh.mesh.material
    splash_material=splashes.multimesh.mesh.material
    var converted := {}
    for node in route.get_children():
        if not node is MultiMeshInstance3D: continue
        var material: Material=node.multimesh.mesh.surface_get_material(0)
        if not material in route.wet_materials: continue
        var key:=material.get_instance_id()
        if not converted.has(key):
            var road:=ShaderMaterial.new()
            road.shader=preload("res://wet_road.gdshader")
            road.set_shader_parameter("road_texture",material.albedo_texture)
            road.set_shader_parameter("tint",material.albedo_color)
            converted[key]=road
            road_materials.append(road)
        node.material_override=converted[key]
    wiped_at.resize(STRIPS)
    wiped_at.fill(-1e6)
    strips = ImageTexture.create_from_image(strips_image())
    var pivot := vehicle.to_local(cab.pivots["wiper"].global_position)
    var glass: Shader = load("res://rain_glass_web.gdshader" if OS.has_feature("web") else "res://rain_glass.gdshader")
    for node: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
        var tag := str(node.name).to_lower()
        if not (tag.begins_with("side pane") or tag.begins_with("windshield glass")): continue
        var box := node.get_aabb()
        var size := box.size
        var pane := MeshInstance3D.new()
        var quad := QuadMesh.new()
        var side := size.x < 0.025
        quad.size=Vector2(size.z,size.y) if side else Vector2(size.x,size.y)
        pane.mesh=quad
        node.add_child(pane)
        pane.position=box.get_center()
        if side: pane.rotation.y=PI*0.5
        # Render only one transparent surface per window, without the old solid box.
        node.layers=0
        var material := ShaderMaterial.new()
        material.shader=glass
        material.set_shader_parameter("glass_size",quad.size)
        pane.material_override=material
        pane.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        var local := vehicle.to_local(pane.global_position)
        if not side and local.z>6.0:
            material.set_shader_parameter("wiped",true)
            material.set_shader_parameter("from_pivot",Vector2(local.x-pivot.x,local.y-pivot.y))
            material.set_shader_parameter("wiped_at",strips)
    set_weather(0.0,0.0)

## `falling` is the rain right now, `lying` the water already on the ground; both 0..1.
func set_weather(falling: float,lying: float) -> void:
    if absf(falling-rain_level)<.002 and absf(lying-puddle_level)<.002 and applied: return
    applied=true
    rain_level=falling
    puddle_level=lying
    rain.visible=falling>.01
    splashes.visible=falling>.01
    RenderingServer.global_shader_parameter_set("glass_water",maxf(falling,lying*.3))
    for material in [rain_material,splash_material]: material.set_shader_parameter("intensity",falling)
    for material in road_materials:
        material.set_shader_parameter("wetness",maxf(falling,lying))
        material.set_shader_parameter("puddles",lying)
        material.set_shader_parameter("rain",falling)

func update_weather(dt: float, camera: Camera3D, wiper: bool, paused: bool) -> void:
    var angle: float = cab.pivots["wiper"].rotation.z
    if wiper or cab.wiper_phase>0.0: wipe(last_wiper_angle,angle) # Switched off, the blade still wipes on its way home.
    last_wiper_angle=angle
    if rain_level<=.01 and puddle_level<=.01: return
    if not paused:
        weather_time+=dt
        RenderingServer.global_shader_parameter_set("weather_time",weather_time)
    var origin := camera.global_position.snapped(Vector3(8,1000,8))
    origin.y=0.0
    if origin!=rain_origin:
        rain_origin=origin
        for node in [rain,splashes]: node.global_position=origin
        for material in [rain_material,splash_material]: material.set_shader_parameter("origin",origin)
    if vehicle.global_transform!=tram_at:
        tram_at=vehicle.global_transform
        for material in [rain_material,splash_material]: material.set_shader_parameter("tram_inverse",tram_at.affine_inverse())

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
