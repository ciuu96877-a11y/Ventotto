@tool
extends EditorScenePostImport
## Import script of tram.glb and driver_cab.glb: merges their 1,263 parts into one mesh per material,
## because in the browser every separate mesh costs about 18 GL calls each time it is drawn.
## Godot does not notice when this file changes: delete .godot/imported/tram.glb-* and driver_cab.glb-* then.

# Parts the game never shows: the cab brings its own console, controls, wiper and seat.
const UNUSED := ["route","driver console","instrument fascia","dial ","controller ","brake wheel","driver stool","wiper","sedile cucito"]
# Parts the code finds by name, besides the CTRL_ and NEEDLE_ pivots.
const NAMED := ["lamp_","side pane","windshield glass"]
# What slides away when a door opens, and where along the tram the doors are.
const LEAF_PARTS := ["folding door lower leaf","door kick plate","door hinge","window jamb","window rail","side pane"]
const DOORS := {"front":5.63,"middle":-.81,"rear":-5.94}
# Oak modelled in one plane with the ivory above the windshield. Half a millimetre more on either side
# keeps the two from flickering in front of the driver.
const PROUD := ["windshield frame","nose mullion"]

func _post_import(scene: Node) -> Object:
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
            # cab.gd varnishes every "Rovere" part of the saloon alike, so its three shades can share a mesh.
            var key := [parent,"Rovere" if material.resource_name.begins_with("Rovere") else material.resource_name]
            if not groups.has(key): groups[key] = []
            groups[key].append({"arrays":part.mesh.surface_get_arrays(surface),"place":part.transform.translated(-parent.position),"material":material})
        part.free()
    for key: Array in groups:
        var merged := MeshInstance3D.new()
        merged.name = key[1]
        merged.mesh = merge(groups[key])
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

func merge(pieces: Array) -> ArrayMesh:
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
    full.add_surface(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},pieces[0].material)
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
