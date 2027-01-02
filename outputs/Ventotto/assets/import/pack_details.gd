@tool
extends EditorScenePostImport
## Import script of interior/details.glb, the small things of the saloon. What people see from near or touch becomes one
## mesh for cab.gdshader, like the fittings of the tram. Left out is what cab_parts.gd builds better: the driver's stool,
## mat and clipboard, the wall with the gate, the fire extinguisher, the signs. The 223 little ribs of the heaters and
## ceiling vents are drawn as the plain blocks they look like: 2,700 triangles instead of 42,000.
## Delete .godot/imported/details.glb-* after changing this file.
const Shapes := preload("res://assets/import/cab_shapes.gd")
const CabParts := preload("res://assets/import/cab_parts.gd")
# Part of the name of a mesh: what it is made of, its colour, how polished it is by hands.
const LOOKS := {
    "oak":[Shapes.WOOD,Color.WHITE,0.0],
    "brass":[Shapes.BRASS,Color.WHITE,.6],
    "stainless":[Shapes.IRON,Color(.080,.078,.070),.1],
    "rubber":[Shapes.GLOSS,Color(.010,.010,.011),0.0],
}
const GONE: Array[AABB] = [
    AABB(Vector3(-.70,1.05,4.78),Vector3(1.40,.82,.10)), # The wall with the gate…
    AABB(Vector3(-.70,1.95,4.78),Vector3(1.40,.12,.10)), # …and its rail.
    AABB(Vector3(-1.00,1.74,5.70),Vector3(.32,.18,.55)), # Clipboard.
    AABB(Vector3(-.50,1.08,5.14),Vector3(1.00,1.00,1.20)), # Stool and mat.
    AABB(Vector3(-.42,2.55,6.55),Vector3(.84,.30,.15)), # Sun blind.
    AABB(Vector3(-1.06,1.70,4.80),Vector3(.35,.25,.04)), # Fire sign.
    AABB(Vector3(-.98,1.10,4.90),Vector3(.20,.60,.18)), # Extinguisher.
    AABB(Vector3(-.20,2.60,4.77),Vector3(.40,.20,.02)), # Letters over the passage.
]
const RIB := .16 # Rubber pieces smaller than this become blocks.
const ROD := 180 # Corners in the triangles of a round bar,
const BLOCK := 564 # and of a block with rounded edges.

func _post_import(scene: Node) -> Object:
    var s := Shapes.new()
    s.dice.seed = 11
    for node: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
        var tag := str(node.name).to_lower()
        var arrays := node.mesh.surface_get_arrays(0)
        var left: Array[PackedInt32Array] = []
        for part in pieces(arrays):
            var box := bounds(arrays,part,node.transform)
            if not GONE.any(func(away: AABB) -> bool: return away.encloses(box)): left.append(part)
        var look: Array = []
        for start: String in LOOKS:
            if start in tag: look = LOOKS[start]
        if look.is_empty() and not left.is_empty(): # Lamps and the boxes around them stay as they are.
            node.mesh = only(node.mesh,arrays,left)
            continue
        for part in left:
            var box := bounds(arrays,part,node.transform)
            var long := box.size.max_axis_index()
            var thick := Vector2(box.size[(long+1)%3],box.size[(long+2)%3])
            s.use(look[0],look[1],look[2])
            s.at = Transform3D(Basis.IDENTITY,box.get_center())
            var near := box.end.z>4.0
            if "rubber" in tag and box.size[long]<RIB: s.block(box.size)
            elif part.size()==BLOCK: s.box(box.size,minf(.006,box.size[box.size.min_axis_index()]*.3),long,2 if near else 1,.20 if near else .60,near)
            elif "brass" in tag and part.size()==ROD and absf(thick.x-thick.y)<.001 and box.size[long]>.1:
                if long!=Vector3.AXIS_Y: s.at.basis = Basis(Vector3.BACK if long==Vector3.AXIS_X else Vector3.RIGHT,PI*.5)
                s.rod(thick.x*.5,box.size[long]*.5,22 if near else 12)
            else: s.adopt(single(arrays,part),node.transform)
        node.free()
    s.bake(CabParts.new().shell(),Shapes.rays(40))
    var all := MeshInstance3D.new()
    all.name = "Interior fittings"
    all.mesh = s.mesh(load(CabParts.MATERIAL),true)
    scene.add_child(all)
    all.owner = scene
    print("Details: %d triangles, %d for their shadow" % [s.indices.size()/3,s.casts.size()/3])
    return scene

## The pieces a mesh is made of: triangles that share corners, as lists of indices.
func pieces(arrays: Array) -> Array[PackedInt32Array]:
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var place := {}
    var head := PackedInt32Array()
    var spot := PackedInt32Array()
    for p in points:
        var id: int = place.get_or_add(p.snapped(Vector3.ONE*.0002),place.size())
        if id==head.size(): head.append(id)
        spot.append(id)
    var root := func(i: int) -> int:
        while head[i]!=i: i = head[i]
        return i
    for i in range(0,order.size(),3):
        var a: int = root.call(spot[order[i]])
        for k: int in [1,2]:
            var b: int = root.call(spot[order[i+k]])
            if a!=b: head[b] = a
    var groups := {}
    for i in range(0,order.size(),3):
        var r: int = root.call(spot[order[i]])
        var part: PackedInt32Array = groups.get(r,PackedInt32Array())
        for k in 3: part.append(order[i+k])
        groups[r] = part
    var out: Array[PackedInt32Array] = []
    for r: int in groups: out.append(groups[r])
    return out

func bounds(arrays: Array,part: PackedInt32Array,place: Transform3D) -> AABB:
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var out := AABB(place*points[part[0]],Vector3.ZERO)
    for i in part: out = out.expand(place*points[i])
    return out

## The same mesh with only these pieces of it.
func only(mesh: Mesh,arrays: Array,left: Array[PackedInt32Array]) -> ArrayMesh:
    var order := PackedInt32Array()
    for part in left: order.append_array(part)
    var all := single(arrays,order)
    var out := ImporterMesh.new()
    out.add_surface(Mesh.PRIMITIVE_TRIANGLES,all,[],{},mesh.surface_get_material(0))
    out.generate_lods(60.0,25.0,[])
    return out.get_mesh()

## One piece with only its own corners.
func single(arrays: Array,part: PackedInt32Array) -> Array:
    var known := {}
    var points := PackedVector3Array()
    var normals := PackedVector3Array()
    var order := PackedInt32Array()
    for i in part:
        if not known.has(i):
            known[i] = points.size()
            points.append(arrays[Mesh.ARRAY_VERTEX][i])
            normals.append(arrays[Mesh.ARRAY_NORMAL][i])
        order.append(known[i])
    var out := []
    out.resize(Mesh.ARRAY_MAX)
    out[Mesh.ARRAY_VERTEX] = points
    out[Mesh.ARRAY_NORMAL] = normals
    out[Mesh.ARRAY_INDEX] = order
    return out
