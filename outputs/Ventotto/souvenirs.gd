extends Node3D
## Things from the shop that stand on the instrument case: a flag, a vase of flowers and a bronze lion cub.
## Each is merged into one or two meshes, because in the browser every mesh is one more draw call.
const Mirror := preload("res://mirror.gd")

# Where each thing stands in tram space and which way it is turned. Between x -0.1 and 0.25 lie the rails ahead,
# so the taller ones keep to the pillars of the windshield.
const PLACES := {
    "flag":[Vector3(.505,1.992,6.47),PI-.30],
    "flowers":[Vector3(.335,1.992,6.49),PI],
    "lion":[Vector3(-.185,1.992,6.47),PI-.55],
}

var game: Node3D
var things := {} # Built when first needed.
var springy := {} # The part of a thing that leans with the tram.
var leaning := Vector2.ZERO
var paint: StandardMaterial3D
var bronze: StandardMaterial3D

func setup(owner_game: Node3D) -> void:
    game = owner_game
    paint = StandardMaterial3D.new()
    paint.roughness = .55
    paint.cull_mode = BaseMaterial3D.CULL_DISABLED # The flag is seen from both sides.
    bronze = StandardMaterial3D.new()
    bronze.metallic = .7
    bronze.roughness = .36
    for material in [paint,bronze]:
        material.vertex_color_use_as_albedo = true
        material.vertex_color_is_srgb = true

## Leaves exactly the things whose ids are keys of `wanted` on the case.
func arrange(wanted: Dictionary) -> void:
    for id: String in PLACES:
        if wanted.has(id) and not things.has(id): build(id)
        if things.has(id): things[id].visible = wanted.has(id)

func build(id: String) -> void:
    var thing := Node3D.new()
    add_child(thing)
    thing.position = PLACES[id][0]
    thing.rotation.y = PLACES[id][1]
    things[id] = thing
    # The function of the same name lists the parts that stand still, then those that lean and how high they are held.
    var made: Array = call(id)
    solid(thing,made[0],bronze if id=="lion" else paint)
    if made.size()>1:
        springy[id] = Node3D.new()
        thing.add_child(springy[id])
        springy[id].position.y = made[2]
        solid(springy[id],made[1],paint).position.y = -made[2]

func _process(_dt: float) -> void:
    var sway: Vector2 = game.life.sway
    if springy.is_empty() or sway.distance_to(leaning)<.001: return
    leaning = sway
    for id: String in springy:
        var lean := Vector3(sway.x,0,sway.y).rotated(Vector3.UP,-things[id].rotation.y)
        springy[id].basis = Basis(Vector3.UP.cross(lean).normalized(),lean.length()*1.6) if lean.length()>.001 else Basis.IDENTITY

## One mesh out of many parts, each of them [mesh arrays, where it goes, colour].
func solid(parent: Node3D,parts: Array,material: StandardMaterial3D) -> MeshInstance3D:
    var points := PackedVector3Array()
    var normals := PackedVector3Array()
    var colors := PackedColorArray()
    var indices := PackedInt32Array()
    for part: Array in parts:
        var shape: Array = part[0]
        var at: Transform3D = part[1]
        var first := points.size()
        for i: int in shape[Mesh.ARRAY_INDEX]: indices.append(first+i)
        points.append_array(at*(shape[Mesh.ARRAY_VERTEX] as PackedVector3Array))
        # The mesh keeps only the direction of a normal, so its length does not matter here.
        normals.append_array(Transform3D(at.basis.inverse().transposed(),Vector3.ZERO)*(shape[Mesh.ARRAY_NORMAL] as PackedVector3Array))
        var ink := PackedColorArray()
        ink.resize(points.size()-first)
        ink.fill(part[2])
        colors.append_array(ink)
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = points
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_COLOR] = colors
    arrays[Mesh.ARRAY_INDEX] = indices
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    mesh.surface_set_material(0,material)
    var node := MeshInstance3D.new()
    node.mesh = mesh
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    node.layers = Mirror.INSIDE
    parent.add_child(node)
    return node

func ball(at: Vector3,size: Vector3,ink: Color,tilt := 0.0) -> Array:
    var shape := SphereMesh.new()
    var small := maxf(size.x,size.z)<.015
    shape.radial_segments = 8 if small else 14
    shape.rings = 4 if small else 7
    return [shape.get_mesh_arrays(),Transform3D(Basis(Vector3.RIGHT,tilt)*Basis.from_scale(size),at),ink]

func rod(from: Vector3,to: Vector3,wide: float,narrow: float,ink: Color) -> Array:
    var shape := CylinderMesh.new()
    shape.bottom_radius = wide
    shape.top_radius = narrow
    shape.height = from.distance_to(to)
    shape.radial_segments = 14
    shape.rings = 1
    return [shape.get_mesh_arrays(),Transform3D(Basis(Quaternion(Vector3.UP,(to-from).normalized())),(from+to)*.5),ink]

## A strip of cloth flying from the pole, with a fold running through it.
func cloth(at: Vector3,size: Vector2,ink: Color) -> Array:
    var shape := QuadMesh.new()
    shape.size = size
    shape.subdivide_width = 9
    var arrays := shape.get_mesh_arrays()
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
    for i in points.size():
        var out := points[i].x/size.x+.5
        points[i] += Vector3(0,-.010*out*out,.0055*sin(out*7.0)*minf(out*3.0,1.0))
        normals[i] = Vector3(-.0055*7.0/size.x*cos(out*7.0),0,1).normalized()
    arrays[Mesh.ARRAY_VERTEX] = points
    arrays[Mesh.ARRAY_NORMAL] = normals
    return [arrays,Transform3D(Basis.IDENTITY,at+Vector3(size.x*.5,0,0)),ink]

func flag() -> Array:
    var brass := Color("#b98f45")
    return [[
        rod(Vector3.ZERO,Vector3(0,.007,0),.023,.021,Color("#4a2d1b")),
        rod(Vector3(0,.007,0),Vector3(0,.015,0),.010,.005,brass),
    ],[
        rod(Vector3(0,.012,0),Vector3(0,.158,0),.0021,.0016,brass),
        ball(Vector3(0,.160,0),Vector3.ONE*.008,brass),
        cloth(Vector3(.001,.140,0),Vector2(.084,.027),Color("#1f5fb4")),
        cloth(Vector3(.001,.113,0),Vector2(.084,.027),Color("#f5c928")),
    ],.012]

## Kosiv pottery with poppies, cornflowers and daisies.
func flowers() -> Array:
    var clay := Color("#efe6d2")
    var vase := [
        rod(Vector3.ZERO,Vector3(0,.026,0),.014,.024,clay),
        rod(Vector3(0,.026,0),Vector3(0,.031,0),.0245,.0245,Color("#3f7a4d")),
        rod(Vector3(0,.031,0),Vector3(0,.052,0),.024,.010,clay),
        rod(Vector3(0,.052,0),Vector3(0,.061,0),.010,.014,Color("#b5622f")),
    ]
    var bunch := []
    var green := Color("#55773a")
    # Where each head is, how wide, its colour and the colour of its middle.
    for head: Array in [[Vector3(.020,.118,.012),.031,"#c9302a","#241a18"],[Vector3(-.022,.110,.014),.028,"#d23a2c","#241a18"],
            [Vector3(.001,.133,-.004),.026,"#f4f0e4","#e3ad2c"],[Vector3(.034,.099,-.006),.024,"#f4f0e4","#e3ad2c"],
            [Vector3(-.006,.103,.026),.019,"#3f63cf","#2b3f8f"],[Vector3(-.034,.128,-.004),.019,"#3f63cf","#2b3f8f"],[Vector3(.017,.139,-.018),.018,"#3f63cf","#2b3f8f"]]:
        var at: Vector3 = head[0]
        var out := Vector3(at.x,.05,at.z).normalized()
        bunch.append(rod(Vector3(at.x*.12,.050,at.z*.12),at,.0013,.0011,green))
        var bloom := ball(at,Vector3(head[1],head[1]*.42,head[1]),Color(head[2]))
        var face := Basis(Quaternion(Vector3.UP,(out+Vector3(0,0,.7)).normalized())) # Turned up and towards the driver.
        bloom[1] = Transform3D(face*(bloom[1] as Transform3D).basis,at)
        bunch.append(bloom)
        bunch.append(ball(at+face.y*head[1]*.17,Vector3.ONE*head[1]*.34,Color(head[3])))
    for side in [-1.0,1.0]:
        bunch.append(ball(Vector3(side*.018,.078,.008),Vector3(.007,.044,.016),green,side*.35))
    return [vase,bunch,.055]

## A sitting lion cub, like the ones by the Town Hall doors.
func lion() -> Array:
    var body := Color("#b07f42")
    var mane := Color("#86592a")
    var dark := Color("#2c1c0f")
    var out := [
        rod(Vector3.ZERO,Vector3(0,.009,0),.040,.038,dark),
        ball(Vector3(0,.031,-.014),Vector3(.046,.044,.046),body),
        ball(Vector3(0,.047,.000),Vector3(.036,.060,.036),body,.35),
        ball(Vector3(0,.054,.011),Vector3(.031,.038,.026),mane),
        ball(Vector3(0,.076,.006),Vector3(.052,.052,.034),mane),
        ball(Vector3(0,.079,.022),Vector3(.034,.033,.032),body),
        ball(Vector3(0,.0725,.0365),Vector3(.019,.014,.016),body),
        ball(Vector3(0,.0775,.0435),Vector3(.007,.005,.005),dark),
        rod(Vector3(.004,.018,-.034),Vector3(.030,.014,-.026),.0036,.0034,body),
        rod(Vector3(.030,.014,-.026),Vector3(.033,.014,-.004),.0034,.0030,body),
        ball(Vector3(.033,.015,.001),Vector3(.011,.010,.016),mane),
    ]
    for i in 26: # Two rows of locks round the face, the outer one swept back.
        var outer := i>=13
        var turn := TAU*(float(i%13)+(.5 if outer else 0.0))/13.0
        var lock := ball(Vector3.ZERO,Vector3(.0125,.026,.013),mane)
        var place := Basis(Vector3.BACK,turn-PI*.5)*Basis(Vector3.RIGHT,-.75 if outer else -.35)
        lock[1] = Transform3D(place*(lock[1] as Transform3D).basis,Vector3(0,.0765,.006 if outer else .014)+place.y*(.022 if outer else .0165))
        out.append(lock)
    for side in [-1.0,1.0]:
        out.append(ball(Vector3(side*.019,.023,-.004),Vector3(.017,.028,.038),body))
        out.append(ball(Vector3(side*.021,.0135,.016),Vector3(.012,.010,.024),body))
        out.append(rod(Vector3(side*.0105,.050,.014),Vector3(side*.0115,.014,.022),.0072,.0058,body))
        out.append(ball(Vector3(side*.0115,.0135,.026),Vector3(.013,.010,.017),body))
        out.append(ball(Vector3(side*.0150,.0945,.0215),Vector3(.0125,.0125,.007),body))
        out.append(ball(Vector3(side*.0072,.0835,.0355),Vector3(.0045,.0045,.004),dark))
    return [out]
