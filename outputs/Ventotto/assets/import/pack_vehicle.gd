@tool
extends EditorScenePostImport
## Import script of tram.glb and driver_cab.glb. Of the tram it merges 1,000 parts into one mesh per material,
## because in the browser every separate mesh costs about 18 GL calls each time it is drawn, and makes every wooden
## board anew. The cab is built by cab_parts.gd.
## Godot does not notice when this file changes: delete .godot/imported/tram.glb-* and driver_cab.glb-* then.
const Shapes := preload("res://assets/import/cab_shapes.gd")
const CabParts := preload("res://assets/import/cab_parts.gd")

# Parts the game never shows: the cab brings its own console, controls, wiper, seat and the wall behind it.
const UNUSED := ["route","driver console","instrument fascia","dial ","controller ","brake wheel","driver stool","wiper","sedile cucito","cab partition"]
# Parts the code finds by name, besides the CTRL_ and NEEDLE_ pivots.
const NAMED := ["side pane","windshield glass"]
# What slides away when a door opens, and where along the tram the doors are.
const LEAF_PARTS := ["folding door lower leaf","door kick plate","door hinge","window jamb","window rail","side pane"]
const DOORS := {"front":5.63,"middle":-.81,"rear":-5.94}
# Oak modelled in one plane with the ivory above the windshield. Half a millimetre more on either side
# keeps the two from flickering in front of the driver.
const PROUD := ["windshield frame","nose mullion"]
# What cab.gdshader draws: everything that people in the tram see from near or touch. It all makes one mesh.
# Start of the part's name or of its material's: what it is made of, its colour, how polished it is by hands.
const FITTINGS := [
    ["leather strap",Shapes.LEATHER,Color(.085,.040,.020),.4],
    ["door label",Shapes.GLOSS,Color(.030,.014,.007),.3],
    ["oak seat",Shapes.WOOD,Color(1.10,1.06,1.0),.45],
    ["oak back",Shapes.WOOD,Color(1.0,.97,.93),.45],
    ["folding door lower leaf",Shapes.WOOD,Color.WHITE,0.0],
    ["Rovere scuro",Shapes.WOOD,Color(.66,.52,.45),0.0],
    ["Rovere verniciato",Shapes.WOOD,Color.WHITE,0.0],
    ["hanging handle",Shapes.BRASS,Color.WHITE,.9],
    ["overhead handrail",Shapes.BRASS,Color.WHITE,.8],
    ["door handrail",Shapes.BRASS,Color.WHITE,.9],
    ["standee",Shapes.BRASS,Color.WHITE,.9],
    ["bench arm",Shapes.BRASS,Color.WHITE,.8],
    ["Ottone satinato",Shapes.BRASS,Color.WHITE,.2],
    ["bench",Shapes.IRON,Color(.046,.050,.048),.1],
    ["passenger floor",Shapes.LINO,CabParts.LINO,0.0],
    ["aisle floor",Shapes.GLOSS,Color(.030,.026,.022),0.0],
]
const NEAR := 4.4 # From here on, along the tram, the driver sees things from near.
const LONG := ["Fittings","Acciaio levigato"] # So much of these that what lies behind the driver is a mesh of its own.
const ROD := 180 # Corners in the triangles of a round bar: 16 sides and its ends, long in Y.
const CHINK := .0092 # The model leaves this much between the boards of a door: one could look through.

func _post_import(scene: Node) -> Object:
    if get_source_file().ends_with("driver_cab.glb"):
        CabParts.new().build(scene)
        return scene
    var groups := {} # [Parent, name of the merged mesh] -> its pieces.
    for part in scene.get_children():
        if not part is MeshInstance3D: continue
        if tagged(part,UNUSED):
            part.free()
            continue
        var parent := door_leaf(scene,part)
        if tagged(part,NAMED):
            part.reparent(parent,false)
            part.position -= parent.position
            continue
        if tagged(part,PROUD): part.scale.z = 1.012
        for surface in part.mesh.get_surface_count():
            var material: Material = part.mesh.surface_get_material(surface)
            var fitting := FITTINGS.find_custom(func(kind: Array) -> bool: return tagged(part,[kind[0]]) or material.resource_name==kind[0])
            var key := [parent,"Fittings" if fitting>=0 else material.resource_name]
            if not groups.has(key): groups[key] = []
            groups[key].append({"arrays":part.mesh.surface_get_arrays(surface),"place":part.transform.translated(-parent.position),"material":material,"fitting":fitting,"name":str(part.name).to_lower()})
        part.free()
    var around := walls(groups)
    for key: Array in groups:
        var made: Shapes = fittings(groups[key],key[0].position,around) if key[1]=="Fittings" else null
        for side: int in ([-1,1] if key[0]==scene and key[1] in LONG else [0]):
            var merged := MeshInstance3D.new()
            merged.name = key[1]+(" ahead" if side>0 else "")
            merged.mesh = made.mesh(load(CabParts.MATERIAL),true,side) if made else merge(groups[key],side)
            key[0].add_child(merged)
            merged.owner = scene
    return scene

func tagged(part: Node,starts: Array) -> bool:
    var tag := str(part.name).to_lower()
    return starts.any(func(start: String) -> bool: return tag.begins_with(start))

## The half of a door this part belongs to, with its origin inside the leaf: main.gd slides the DOOR_ nodes.
## Everything else stays in the scene itself.
func door_leaf(scene: Node3D,part: MeshInstance3D) -> Node3D:
    if part.position.x<1.1 or not tagged(part,LEAF_PARTS): return scene
    for door: String in DOORS:
        var aside: float = part.position.z-DOORS[door]
        if absf(aside)>.48: continue
        var name := "DOOR_%s_%s" % [door,"fore" if aside>0.0 else "aft"]
        if not scene.has_node(name):
            var leaf := Node3D.new()
            leaf.name = name
            leaf.position = Vector3(1.16,1.7,DOORS[door]+signf(aside)*.23)
            scene.add_child(leaf)
            leaf.owner = scene
        return scene.get_node(name)
    return scene

## Everything that light cannot pass, as triangles: all but the fittings themselves and the glass.
func walls(groups: Dictionary) -> PackedVector3Array:
    var out := PackedVector3Array()
    for key: Array in groups:
        if key[1]=="Fittings" or "glass" in str(key[1]).to_lower(): continue
        for piece: Dictionary in groups[key]:
            var points: PackedVector3Array = piece.place*(piece.arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
            for i: int in piece.arrays[Mesh.ARRAY_INDEX]: out.append(points[i]+key[0].position)
    return out

## Wood, brass, iron and the floor. The model has plain blocks for most of it; here each becomes a piece with rounded,
## worn edges, grain along it and shade in its corners. `origin`: where the door leaf is that the pieces belong to.
func fittings(pieces: Array,origin: Vector3,around: PackedVector3Array) -> Shapes:
    var s := Shapes.new()
    s.dice.seed = pieces.size()+int(origin.z*10.0)
    for piece: Dictionary in pieces:
        var place: Transform3D = piece.place
        place.origin += origin
        var kind: Array = FITTINGS[piece.fitting]
        s.use(kind[1],kind[2],kind[3],.75)
        var box := AABB(piece.arrays[Mesh.ARRAY_VERTEX][0],Vector3.ZERO)
        for p: Vector3 in piece.arrays[Mesh.ARRAY_VERTEX]: box = box.expand(p)
        var size := box.size*place.basis.get_scale()
        s.at = Transform3D(place.basis.orthonormalized(),place*box.get_center())
        var near: bool = s.at.origin.z>NEAR
        if (piece.name as String).begins_with("hanging handle"):
            s.ring(size.x*.5-size.y*.5,size.y*.5,34 if near else 22,10 if near else 7)
            continue
        if kind[1]==Shapes.BRASS and piece.arrays[Mesh.ARRAY_INDEX].size()==ROD and size.y>.2:
            s.rod(size.x*.5,size.y*.5,22 if near or size.y>5.0 else 12)
            continue
        if piece.arrays[Mesh.ARRAY_INDEX].size()>36:
            s.adopt(piece.arrays,place)
            continue
        if (piece.name as String).begins_with("folding door"): size.z += CHINK
        var cut := .12 if near else .40
        if kind[1]==Shapes.LINO: cut = .22
        elif kind[1]==Shapes.GLOSS: cut = 1.2
        s.box(size,minf(.005,size[size.min_axis_index()]*.2),size.max_axis_index(),2 if near else 1,cut,near)
    s.bake(around,Shapes.rays(40))
    for i in s.points.size(): s.points[i] -= origin
    for i in s.casts.size(): s.casts[i] -= origin
    print("Fittings: %d triangles, %d for their shadow" % [s.indices.size()/3,s.casts.size()/3])
    return s

func merge(pieces: Array,side: int) -> ArrayMesh:
    var points := PackedVector3Array()
    var normals := PackedVector3Array()
    var tangents := PackedFloat32Array()
    var uvs := PackedVector2Array()
    var indices := PackedInt32Array()
    for piece: Dictionary in pieces:
        var from: Array = piece.arrays
        var place: Transform3D = piece.place
        var tilt := place.basis.inverse().transposed() # Keeps normals square to the surface when a part is flattened.
        var first := points.size()
        points.append_array(place*(from[Mesh.ARRAY_VERTEX] as PackedVector3Array))
        for n: Vector3 in from[Mesh.ARRAY_NORMAL]: normals.append((tilt*n).normalized())
        var t: PackedFloat32Array = from[Mesh.ARRAY_TANGENT]
        for i in range(0,t.size(),4):
            var along := (place.basis*Vector3(t[i],t[i+1],t[i+2])).normalized()
            tangents.append_array([along.x,along.y,along.z,t[i+3]])
        if from[Mesh.ARRAY_TEX_UV]!=null: uvs.append_array(from[Mesh.ARRAY_TEX_UV])
        uvs.resize(points.size()) # The roof and the ceiling have none.
        for i: int in from[Mesh.ARRAY_INDEX]: indices.append(first+i)
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = points
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_TANGENT] = tangents
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_INDEX] = indices
    # Not compressed: over the length of the tram 16-bit positions drift by 0.1 mm, and where two materials
    # lie in one plane the other one would come out on top.
    var full := ImporterMesh.new()
    full.add_surface(Mesh.PRIMITIVE_TRIANGLES,Shapes.half(arrays,side) if side else arrays,[],{},pieces[0].material)
    full.generate_lods(60.0,25.0,[])
    var mesh := full.get_mesh()
    mesh.shadow_mesh = bare(full)
    return mesh

## What the depth and shadow passes draw instead, as the importer makes it for every mesh: bare positions,
## each place once. Its LODs have to match those of the full mesh.
func bare(full: ImporterMesh) -> ArrayMesh:
    var from := full.get_surface_arrays(0)
    var places := {}
    var welded := PackedInt32Array()
    for p: Vector3 in from[Mesh.ARRAY_VERTEX]: welded.append(places.get_or_add(p,places.size()))
    var weld := func(indices: PackedInt32Array) -> PackedInt32Array:
        var out := PackedInt32Array()
        for i in indices: out.append(welded[i])
        return out
    var lods := {}
    for i in full.get_surface_lod_count(0): lods[full.get_surface_lod_size(0,i)] = weld.call(full.get_surface_lod_indices(0,i))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(places.keys())
    arrays[Mesh.ARRAY_INDEX] = weld.call(from[Mesh.ARRAY_INDEX])
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lods)
    return mesh
