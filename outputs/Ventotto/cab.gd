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
    "radio":Vector3(-.44,2.06,6.40),
}

var controls := CONTROLS
var pivots := {}
var lights := {}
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
    for key in ["speed","pressure","amps"]:
        pivots[key] = cabin.find_child("NEEDLE_"+key,true,false)
    for key in ["master","doors"]:
        var l := cabin.find_child("LAMP_"+key,true,false) as MeshInstance3D
        var mat := l.get_active_material(0).duplicate() as StandardMaterial3D
        l.material_override = mat
        lights[key] = mat
    var bounce := OmniLight3D.new()
    bounce.light_energy = .35
    bounce.light_color = Color("#ffe2b8")
    bounce.omni_range = 2.4
    bounce.light_cull_mask = Mirror.TRAM|Mirror.INSIDE
    add_child(bounce)
    bounce.position = Vector3(.10,2.76,5.55)
    saloon_lamps.append(bounce)

## The model has one solid panel and a rail right across the aisle. Split both at GATE_POST: the part
## towards the front door swings into the cab on the post by the bench.
const GATE_POST := .07
const GATE_HINGE := .645

func hang_gate(detail: Node3D) -> void:
    gate = Node3D.new()
    add_child(gate)
    gate.position = Vector3(GATE_HINGE,0,4.83)
    for node: MeshInstance3D in detail.find_children("*","MeshInstance3D",true,false):
        var tag := str(node.name).to_lower()
        if "oak" in tag: split_piece(node,AABB(Vector3(-.70,1.05,4.78),Vector3(1.40,.82,.10)))
        elif "brass fittings" in tag: split_piece(node,AABB(Vector3(-.66,1.97,4.80),Vector3(1.32,.08,.06)))
    var brass := StandardMaterial3D.new()
    brass.albedo_color = Color("#a9803c")
    brass.metallic = .8
    brass.roughness = .36
    for post: Array in [[self,GATE_POST-.012,1.08,2.05,4.83],[gate,GATE_POST+.05-GATE_HINGE,1.82,2.0,0.0],[gate,-.05,1.82,2.0,0.0]]:
        var bar := MeshInstance3D.new()
        var shape := CylinderMesh.new()
        shape.top_radius = .013
        shape.bottom_radius = .013
        shape.height = post[3]-post[2]
        shape.radial_segments = 12
        shape.rings = 1
        bar.mesh = shape
        bar.material_override = brass
        (post[0] as Node3D).add_child(bar)
        bar.position = Vector3(post[1],(post[2]+post[3])*.5,post[4])

## Takes the triangles inside `box` out of a merged mesh and puts them back as a fixed part and a gate part.
func split_piece(node: MeshInstance3D,box: AABB) -> void:
    var here := global_transform.affine_inverse()*node.global_transform if node.is_inside_tree() else node.transform
    var arrays := node.mesh.surface_get_arrays(0)
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var kept := PackedInt32Array()
    var taken := PackedInt32Array()
    for i in range(0,indices.size(),3):
        var inside := true
        for k in 3: inside = inside and box.has_point(here*points[indices[i+k]])
        for k in 3: (taken if inside else kept).append(indices[i+k])
    if taken.is_empty(): return
    var material := node.material_override if node.material_override!=null else node.get_active_material(0)
    arrays[Mesh.ARRAY_INDEX] = kept
    var rest := ArrayMesh.new()
    rest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    rest.surface_set_material(0,node.mesh.surface_get_material(0))
    node.mesh = rest
    var left := INF
    var right := -INF
    for i in taken:
        var x := (here*points[i]).x
        left = minf(left,x)
        right = maxf(right,x)
    for part: Array in [[self,left,GATE_POST-.02,Vector3.ZERO],[gate,GATE_POST+.005,GATE_HINGE-.01,gate.position]]:
        var tool := SurfaceTool.new()
        tool.begin(Mesh.PRIMITIVE_TRIANGLES)
        for i in taken:
            var p := here*points[i]
            p.x = remap(p.x,left,right,part[1],part[2])
            if arrays[Mesh.ARRAY_TEX_UV]!=null: tool.set_uv(arrays[Mesh.ARRAY_TEX_UV][i])
            tool.set_normal((here.basis*arrays[Mesh.ARRAY_NORMAL][i]).normalized())
            tool.add_vertex(p-(part[3] as Vector3))
        tool.generate_tangents()
        var piece := MeshInstance3D.new()
        piece.mesh = tool.commit()
        piece.material_override = material
        (part[0] as Node3D).add_child(piece)

## The gate swings out of the way of whoever is passing and falls shut behind them.
func swing_gate(wanted: bool,dt: float) -> void:
    if gate==null: return
    gate_open = move_toward(gate_open,1.0 if wanted else 0.0,dt*(3.2 if wanted else 1.6))
    gate.rotation.y = smoothstep(0.0,1.0,gate_open)*1.52

func finish_interior(tram: Node3D) -> void:
    var detail := preload("res://assets/interior/details.glb").instantiate()
    add_child(detail)
    var oak: StandardMaterial3D
    var upholstery: StandardMaterial3D
    for node: MeshInstance3D in cabin.find_children("*","MeshInstance3D",true,false):
        var m := node.get_active_material(0)
        if m is StandardMaterial3D:
            if m.resource_name.begins_with("Quercia") and oak == null:
                oak=m.duplicate()
                oak.uv1_triplanar=false
                oak.uv1_scale=Vector3.ONE
                oak.normal_scale=0.12
                oak.roughness=0.42
            if m.resource_name.begins_with("Cuio") and upholstery == null: upholstery=m
    if oak != null:
        for node: MeshInstance3D in tram.find_children("*","MeshInstance3D",true,false):
            for surface in node.mesh.get_surface_count():
                var m := node.get_active_material(surface)
                if m != null and m.resource_name.begins_with("Rovere"):
                    node.set_surface_override_material(surface,oak)
        for node: MeshInstance3D in detail.find_children("*","MeshInstance3D",true,false):
            if "oak" in str(node.name).to_lower(): node.material_override=oak
            if "upholstery" in str(node.name).to_lower() and upholstery != null: node.material_override=upholstery
    hang_gate(detail)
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

func read_controls(view: Camera3D) -> String:
    var center := view.get_viewport().get_visible_rect().size*.5
    var nearest := 38.0
    var hit := ""
    for key in controls:
        var p := to_global(controls[key])
        if view.is_position_behind(p): continue
        var pixels := center.distance_to(view.unproject_position(p))
        if pixels<nearest:
            nearest = pixels
            hit = key
    return hit

func glow(key: String,enabled: bool,color: Color) -> void:
    var m: StandardMaterial3D = lights[key]
    m.emission_enabled = enabled
    m.emission = color
    m.emission_energy_multiplier = 1.4

func update_instruments(dt: float,speed: float,pressure: float,amps: float,traction: int,brake: int,reverser: int,master: bool,doors: bool,wiper: bool) -> void:
    for value in [["speed",speed/60.0],["pressure",pressure/6.0],["amps",amps/400.0]]:
        var needle: Node3D = pivots[value[0]]
        needle.rotation.z = lerpf(needle.rotation.z,-2.17+4.34*clampf(value[1],0,1),minf(dt*12,1))
    var controller: Node3D = pivots["traction"]
    var valve: Node3D = pivots["brake"]
    controller.rotation.y = lerpf(controller.rotation.y,-.70+traction*.235,minf(dt*14,1))
    valve.rotation.y = lerpf(valve.rotation.y,.53-brake*.27,minf(dt*14,1))
    pivots["reverser"].rotation.y = reverser*.43
    pivots["master"].rotation.y = 1.12 if master else 0
    glow("master",master,Color("#96bf68"))
    glow("doors",doors,Color("#ffba60"))
    if wiper or wiper_phase>0.0:
        wiper_phase = fmod(wiper_phase+dt*3.2,TAU)
        if not wiper and wiper_phase<dt*3.3: wiper_phase = 0
    pivots["wiper"].rotation.z = -.40+(1-cos(wiper_phase))*.61
