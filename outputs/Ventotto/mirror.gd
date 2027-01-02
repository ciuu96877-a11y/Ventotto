extends Node
## Reflections on the wet street. A small second camera looks up at the city from under the road, just as a mirror
## lying there would show it, and street.gdshader lays its picture on the puddles and, smeared, on the wet asphalt.
## It works only while the ground is wet, and not at all at the lowest quality.
const LEVEL := .033 # Height of the road: the whole route is flat.
# Layers: what a thing is decides which lamps light it and whether a puddle shows it. The fewer lamps reach a thing,
# the fewer versions of its shader are built.
const CITY := 1 # In the headlight, and in every puddle.
const GROUND := 2 # In the headlight only. People far away are treated the same.
const TRAM := 4 # The tram's body, under its own lamps: left out of the puddles while one looks out of it.
const INSIDE := 8 # Everything else in the tram, and whoever may walk in there: under its lamps.
const AIR := 16 # Drops, soft shade, words over heads and the driver's cab: no lamp lights them, no puddle shows them.
const FITTINGS := 32 # Doors, seats and rails of the tram: as TRAM, but cab.gdshader counts the lamps itself.
const BODY := ["Giallo ocra","Avorio","Tetto in tela","Acciaio brunito","Fanale rosso","Interior Warm opal light","Interior Warm painted ceiling"]
const SHARE := [0.0,.36,.5] # Size of the picture at each quality level, as a share of the window,
const SHARE_WEB := [0.0,.3,.4] # and in the browser.
const SPARE := .3 # The picture is taken this dark, so that lamps three times brighter than white still fit.
var game: Node3D
var sharp := SubViewport.new()
var soft := SubViewport.new()
var eye := Camera3D.new()
var air := Environment.new()
var share := 0.0

func setup(owner_game: Node3D) -> void:
    game = owner_game
    process_priority = 1000 # After everything that moves the camera.
    add_child(soft)
    soft.add_child(sharp) # The inner picture is drawn first.
    sharp.add_child(eye)
    sharp.positional_shadow_atlas_size = 256 # With none at all, everything near the headlight goes missing.
    soft.disable_3d = true
    for port: SubViewport in [sharp,soft]:
        port.render_target_update_mode = SubViewport.UPDATE_DISABLED
        port.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
        port.gui_disable_input = true
    var smear := ColorRect.new()
    smear.set_anchors_preset(Control.PRESET_FULL_RECT)
    smear.material = ShaderMaterial.new()
    (smear.material as ShaderMaterial).shader = load("res://mirror_smear.gdshader")
    (smear.material as ShaderMaterial).set_shader_parameter("picture",sharp.get_texture())
    soft.add_child(smear)
    var day: Environment = game.line.weather_environment
    air.background_mode = Environment.BG_SKY
    air.sky = day.sky
    air.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    air.tonemap_mode = Environment.TONE_MAPPER_LINEAR
    air.tonemap_exposure = SPARE
    air.fog_enabled = true
    air.fog_sky_affect = 0.0
    air.glow_intensity = 0.0
    eye.environment = air
    eye.current = true
    eye.near = .1
    var ground: ShaderMaterial = game.line.ground
    ground.set_shader_parameter("mirror",sharp.get_texture())
    ground.set_shader_parameter("mirror_soft",soft.get_texture())
    ground.set_shader_parameter("spare",SPARE)
    # Of everything in the tram a puddle shows only the body and what shines through the windows.
    for node: VisualInstance3D in game.vehicle.find_children("*","VisualInstance3D",true,false):
        if node.layers!=CITY or node is Light3D: continue
        var who := str(node.name)
        if node is MeshInstance3D and node.get_active_material(0)==game.cab.look: node.layers = FITTINGS if who.begins_with("Fittings") else AIR
        else: node.layers = TRAM if who in BODY else INSIDE

func apply(quality: int) -> void:
    share = (SHARE_WEB if OS.has_feature("web") else SHARE)[quality]

func _process(_dt: float) -> void:
    var seen := get_viewport().get_camera_3d()
    var on: bool = share>0.0 and seen!=null and maxf(game.weather.rain_level,game.weather.puddle_level)>.02
    var mode := SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
    if sharp.render_target_update_mode!=mode:
        for port: SubViewport in [sharp,soft]: port.render_target_update_mode = mode
        (game.line.ground as ShaderMaterial).set_shader_parameter("mirrored",on)
    if not on: return
    var window := get_viewport().get_visible_rect().size
    var size := Vector2i(window*share).maxi(16)
    if sharp.size!=size:
        sharp.size = size
        soft.size = size/2
    var day: Environment = game.line.weather_environment
    air.glow_enabled = day.glow_enabled # Nothing glows here, but with this setting alike one shader serves both pictures.
    air.fog_density = day.fog_density
    air.fog_light_color = day.fog_light_color
    air.fog_aerial_perspective = day.fog_aerial_perspective
    # Mirrored in the ground, the camera would be left-handed; with its up side down it is an ordinary one again,
    # and the shader turns the picture over.
    var from := seen.global_transform
    from.origin.y = 2.0*LEVEL-from.origin.y
    from.basis = Basis(from.basis.x*Vector3(1,-1,1),from.basis.y*Vector3(-1,1,-1),from.basis.z*Vector3(1,-1,1))
    eye.global_transform = from
    eye.fov = seen.fov
    eye.keep_aspect = seen.keep_aspect
    eye.far = minf(seen.far,220.0)
    eye.cull_mask = CITY|(TRAM|FITTINGS if game.third_person or seen!=game.view else 0)
