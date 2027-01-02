extends Node3D

const VISUAL = preload("res://assets/driver_cab.glb")
const Mirror = preload("res://mirror.gd")
const CONTROLS = {
    "traction":Vector3(.666,2.059,6.065),
    "brake":Vector3(-.668,1.944,6.022),
    "reverser":Vector3(.416,1.750,6.114),
    "master":Vector3(-.444,1.774,6.186),
    "doors":Vector3(-.328,1.775,6.185),
    "headlights":Vector3(-.086,1.690,6.145),
    "wiper":Vector3(0,1.690,6.145),
    "bell":Vector3(.086,1.690,6.145),
    "radio":Vector3(-.439,2.040,6.381),
}

# Where the two handles that go round are held, from the middle they turn on.
const GRIPS := {"traction":Vector3(.012,.087,-.153),"brake":Vector3(-.013,.022,-.158)}
const MORNING := 8*3600.0 # The shift begins at eight, as the timetable on the clipboard says: art/cab_textures.py prints it.

var controls := CONTROLS
var pivots := {}
var needles := {"speed":-2.17,"pressure":-2.17,"amps":-2.17} # Where they would stand if nothing shook.
var shaking := 0.0
var lit := Vector3.ZERO # How brightly shine: the mains lamp, the lamp of the doors, the scale of the radio.
var wanted_light := Vector3.ZERO
var look: ShaderMaterial # Of everything in the cab and of all wood in the tram.
var wiper_phase := 0.0
var cabin: Node3D
var gate: Node3D # The half-door in the partition between the cab and the saloon.
var gate_open := 0.0
var saloon_lamps: Array[OmniLight3D] = []

func setup() -> void:
    cabin = VISUAL.instantiate()
    add_child(cabin)
    for key in ["traction","brake","reverser","master","wiper"]:
        pivots[key] = cabin.find_child("CTRL_"+key,true,false)
    for key in needles: pivots[key] = cabin.find_child("NEEDLE_"+key,true,false)
    for key in ["hour","minute","second"]: pivots[key] = cabin.find_child("CLOCK_"+key,true,false)
    gate = cabin.find_child("GATE",true,false)
    look = (cabin.get_node("Cab") as MeshInstance3D).mesh.surface_get_material(0)
    look.set_shader_parameter("lit",lit)
    var bounce := OmniLight3D.new()
    bounce.light_energy = .35
    bounce.light_color = Color("#ffe2b8")
    bounce.omni_range = 2.4
    bounce.light_cull_mask = Mirror.TRAM|Mirror.INSIDE
    add_child(bounce)
    bounce.position = Vector3(.10,2.76,5.55)
    saloon_lamps.append(bounce)

## The gate swings out of the way of whoever is passing and falls shut behind them.
func swing_gate(wanted: bool,dt: float) -> void:
    gate_open = move_toward(gate_open,1.0 if wanted else 0.0,dt*(3.2 if wanted else 1.6))
    gate.rotation.y = smoothstep(0.0,1.0,gate_open)*1.52

func finish_interior() -> void:
    add_child(preload("res://assets/interior/details.glb").instantiate())
    for z in [-4.8,-2.4,0.0,2.4,4.5]:
        var light := OmniLight3D.new()
        light.position=Vector3(0,2.70,z)
        light.light_color=Color("#ffdfac")
        light.light_energy=.29
        light.omni_range=2.8
        light.light_cull_mask=Mirror.TRAM|Mirror.INSIDE
        add_child(light)
        saloon_lamps.append(light)

## Levers, needles and other small things of the cab are not drawn for an eye that is further away than the saloon is long.
func thin_out() -> void:
    for node: GeometryInstance3D in find_children("*","GeometryInstance3D",true,false):
        if node.get_aabb().size.length()<.45: node.visibility_range_end = 9.0

## The lamps of the tram burn all day, but only under a dark sky do they show.
func light_up(dusk: float) -> void:
    for lamp in saloon_lamps: lamp.light_energy = lerpf(.30,1.25,dusk)

## Where the hand takes a control.
func grip(key: String) -> Vector3:
    return pivots[key].to_global(GRIPS[key]) if GRIPS.has(key) else to_global(controls[key])

## The control in the middle of the screen. A handle answers all the way from its knob to the middle it turns on.
func read_controls(view: Camera3D) -> String:
    var center := view.get_viewport().get_visible_rect().size*.5
    var nearest := 38.0
    var hit := ""
    for key in controls:
        var knob := grip(key)
        var middle: Vector3 = pivots[key].global_position if GRIPS.has(key) else knob
        if view.is_position_behind(knob) or view.is_position_behind(middle): continue
        var pixels := center.distance_to(Geometry2D.get_closest_point_to_segment(center,view.unproject_position(knob),view.unproject_position(middle)))
        if pixels<nearest:
            nearest = pixels
            hit = key
    return hit

## Lamps of the cab: 0 the mains, 1 the doors, 2 the radio.
func glow(which: int,enabled: bool) -> void:
    wanted_light[which] = 1.0 if enabled else 0.0

## They warm up and go out as bulbs do.
func warm_lamps(dt: float) -> void:
    if lit==wanted_light: return
    for k in 3: lit[k] = move_toward(lit[k],wanted_light[k],dt*7.0)
    look.set_shader_parameter("lit",lit)

func update_instruments(dt: float,speed: float,pressure: float,amps: float,traction: int,brake: int,reverser: int,master: bool,doors: bool,wiper: bool) -> void:
    # The needles shake with the tram: the speedometer the faster it goes, the ammeter the harder it pulls.
    shaking += dt
    var i := 0
    for value: Array in [["speed",speed/60.0,speed*.00042],["pressure",pressure/6.0,.0015+speed*.00010],["amps",amps/400.0,amps*.00009]]:
        var key: String = value[0]
        needles[key] = lerpf(needles[key],-2.17+4.34*clampf(value[1],0.0,1.0),minf(dt*12.0,1.0))
        pivots[key].rotation.z = needles[key]+(sin(shaking*(47.0+i*9.0))*.6+sin(shaking*(71.0-i*13.0)+i)*.4)*value[2]
        i += 1
    var controller: Node3D = pivots["traction"]
    var valve: Node3D = pivots["brake"]
    controller.rotation.y = lerpf(controller.rotation.y,-.70+traction*.235,minf(dt*14,1))
    valve.rotation.y = lerpf(valve.rotation.y,.53-brake*.27,minf(dt*14,1))
    pivots["reverser"].rotation.y = reverser*.43
    pivots["master"].rotation.y = 1.12 if master else 0
    glow(0,master)
    glow(1,doors)
    warm_lamps(dt)
    if wiper or wiper_phase>0.0:
        wiper_phase = fmod(wiper_phase+dt*3.2,TAU)
        if not wiper and wiper_phase<dt*3.3: wiper_phase = 0
    pivots["wiper"].rotation.z = -.40+(1-cos(wiper_phase))*.61

## The clock on the panel. `seconds`: how long the run has been going on.
func tell_time(seconds: float) -> void:
    var now := MORNING+seconds
    pivots.hour.rotation.z = TAU*now/43200.0
    pivots.minute.rotation.z = TAU*fmod(now,3600.0)/3600.0
    pivots.second.rotation.z = TAU*floorf(fmod(now,60.0)*5.0)/300.0 # A balance wheel: five steps a second.
