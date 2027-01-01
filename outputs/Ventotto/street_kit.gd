extends RefCounted
## Turns the street pieces from Blender (KIT_… in the .glb files) into meshes that draw in one call each.
## A piece arrives as up to 15 surfaces, one per material. Here they become one surface, where UV2.x is the
## row of the material in the tables of street_kit.gdshader. Every mesh also carries two lighter versions of
## itself, and the renderer takes one of them as soon as its error is smaller than a pixel.

const FILES := ["res://assets/street_kit.glb","res://assets/lviv_landmarks.glb"]
const SLATS := "Persiane · ombra" # The slats of the shutters: 36 bevelled boxes a window, most of the street's vertices.
const SHUTTER := "Persiane · verde salvia"
const GLASS := "Vetro · riflesso freddo" # Materials that street_kit.gdshader treats in its own way.
const LAMP := "Luce ambrata"
const LETTERING := "Lettere avorio"
const SANDSTONE := "Пісковик ратуші"
const STONE := "Pietra lombarda"
const TILES := "Глиняна черепиця"
const BOX := 192 # A bevelled box from Blender has this many vertices, stored box after box,
const BOX_INDICES := 276 # and this many indices.
const PLAIN := .04 # Error in metres of the version with plain, untextured boxes,
const COARSE := .14 # and of the one where all slats of a shutter are a single box.
const MAP_SIZE := 384 # Half of what comes from Blender, and still finer than the screen from a metre away.

var meshes := {} # Name of the piece without KIT_ -> ArrayMesh.
var material := ShaderMaterial.new()
var rows := {} # Material name -> its row; "far" is added to the name for the untextured copy.
var tint := PackedColorArray()
var glow := PackedColorArray()
var look := PackedVector4Array()
var textured: Array[StandardMaterial3D] = [] # By layer of the texture arrays.
var cube := BoxMesh.new().get_mesh_arrays()

var points: PackedVector3Array
var normals: PackedVector3Array
var tangents: PackedFloat32Array
var uvs: PackedVector2Array
var kinds: PackedVector2Array

func _init() -> void:
    material.shader = preload("res://street_kit.gdshader")
    add_row("",Color.WHITE,Color.BLACK,Vector4(1.0,0.0,0.0,-1.0)) # For meshes without UV2: the instance brings the colour.
    for path: String in FILES:
        var source: Node = (load(path) as PackedScene).instantiate()
        for item: MeshInstance3D in source.find_children("KIT_*","MeshInstance3D",true,false):
            meshes[str(item.name).trim_prefix("KIT_")] = join(item.mesh)
        source.free()
    material.set_shader_parameter("tint",tint)
    material.set_shader_parameter("glow",glow)
    material.set_shader_parameter("look",look)
    for known: Array in [["glass",GLASS],["lamp",LAMP],["lettering",LETTERING],["sandstone",SANDSTONE],["stone",STONE],["tiles",TILES],["shutter",SHUTTER],["slats",SLATS]]: material.set_shader_parameter(known[0],rows.get(known[1],-1))
    material.set_shader_parameter("grain",load("res://assets/surfaces/noise.png"))
    for map: String in ["albedo_texture","normal_texture","roughness_texture"]:
        var layers: Array[Image] = []
        for m in textured: layers.append(shrink(m.get(map)))
        var stack := Texture2DArray.new()
        stack.create_from_images(layers)
        material.set_shader_parameter(map,stack)

func shrink(map: Texture2D) -> Image:
    var image := map.get_image()
    image.resize(MAP_SIZE,MAP_SIZE)
    image.generate_mipmaps()
    return image

func add_row(name: String,color: Color,light: Color,surface: Vector4) -> int:
    rows[name] = tint.size()
    tint.append(color)
    glow.append(light)
    look.append(surface)
    return rows[name]

func row_of(m: StandardMaterial3D) -> int:
    if rows.has(m.resource_name): return rows[m.resource_name]
    var layer := -1
    if m.albedo_texture!=null:
        layer = textured.size()
        textured.append(m)
    return add_row(m.resource_name,m.albedo_color,m.emission if m.emission_enabled else Color.BLACK,Vector4(m.roughness,m.metallic,m.normal_scale,layer))

## From afar wood and metal are the average colour of their texture.
func far_row(m: StandardMaterial3D) -> int:
    if m.albedo_texture==null: return row_of(m)
    var name := m.resource_name+" far"
    if rows.has(name): return rows[name]
    var color := average(m.albedo_texture)
    var rough := average(m.roughness_texture)
    return add_row(name,color,Color.BLACK,Vector4(m.roughness*rough.g,m.metallic*rough.b,0.0,-1.0))

func average(map: Texture2D) -> Color:
    var image := shrink(map)
    image.resize(1,1,Image.INTERPOLATE_TRILINEAR)
    return image.get_pixel(0,0)

func join(piece: Mesh) -> ArrayMesh:
    points = PackedVector3Array()
    normals = PackedVector3Array()
    tangents = PackedFloat32Array()
    uvs = PackedVector2Array()
    kinds = PackedVector2Array()
    var near := PackedInt32Array()
    var plain := PackedInt32Array()
    var coarse := PackedInt32Array()
    var source := ImporterMesh.from_mesh(piece)
    for s in source.get_surface_count():
        var m := source.get_surface_material(s) as StandardMaterial3D
        var part := source.get_surface_arrays(s)
        var at: PackedVector3Array = part[Mesh.ARRAY_VERTEX]
        var indices: PackedInt32Array = part[Mesh.ARRAY_INDEX]
        var first := points.size()
        if m.resource_name!=SLATS:
            points.append_array(at)
            normals.append_array(part[Mesh.ARRAY_NORMAL])
            tangents.append_array(part[Mesh.ARRAY_TANGENT])
            uvs.append_array(part[Mesh.ARRAY_TEX_UV])
            mark(row_of(m),at.size())
            near.append_array(shifted(indices,first))
        if at.size()%BOX!=0 or indices.size()!=at.size()/BOX*BOX_INDICES:
            plain.append_array(shifted(lighter(source,s,PLAIN),first))
            coarse.append_array(shifted(lighter(source,s,COARSE),first))
            continue
        var row := far_row(m)
        var boxes := PackedInt32Array()
        for box in outlines(at,indices): boxes.append_array(add_box(box,row))
        plain.append_array(boxes)
        if m.resource_name==SLATS:
            near.append_array(boxes)
            coarse.append_array(slab(at,row))
        else:
            coarse.append_array(boxes)
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = points
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_TANGENT] = tangents
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_TEX_UV2] = kinds
    arrays[Mesh.ARRAY_INDEX] = near
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{PLAIN:plain,COARSE:coarse},Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
    mesh.surface_set_material(0,material)
    return mesh

func mark(row: int,count: int) -> void:
    var from := kinds.size()
    kinds.resize(from+count)
    for i in range(from,from+count): kinds[i].x = row

func shifted(indices: PackedInt32Array,by: int) -> PackedInt32Array:
    var out := indices.duplicate()
    for i in out.size(): out[i] += by
    return out

## The lightest version the importer made of a surface with an error of at most `error` metres.
func lighter(source: ImporterMesh,s: int,error: float) -> PackedInt32Array:
    var best: PackedInt32Array = source.get_surface_arrays(s)[Mesh.ARRAY_INDEX]
    for l in source.get_surface_lod_count(s):
        if source.get_surface_lod_size(s,l)<=error: best = source.get_surface_lod_indices(s,l)
    return best

## The plain boxes around bevelled ones. The largest triangle of a box lies on a main face and gives the axes.
func outlines(at: PackedVector3Array,indices: PackedInt32Array) -> Array[Transform3D]:
    var largest := PackedFloat32Array()
    largest.resize(at.size()/BOX)
    var axes: Array[Basis] = []
    axes.resize(largest.size())
    for t in range(0,indices.size(),3):
        var b := indices[t]/BOX
        var u := at[indices[t+1]]-at[indices[t]]
        var v := at[indices[t+2]]-at[indices[t]]
        var across := u.cross(v)
        if across.length_squared()<=largest[b]: continue
        largest[b] = across.length_squared()
        # The longest edge is the diagonal of the face, so the shortest one follows a side.
        var side := u if u.length_squared()<v.length_squared() else v
        if (v-u).length_squared()<side.length_squared(): side = v-u
        side = side.normalized()
        across = across.normalized()
        axes[b] = Basis(side,across.cross(side),across)
    var boxes: Array[Transform3D] = []
    for b in axes.size():
        var bounds := AABB(at[b*BOX]*axes[b],Vector3.ZERO)
        for i in range(b*BOX,(b+1)*BOX): bounds = bounds.expand(at[i]*axes[b])
        boxes.append(Transform3D(axes[b].scaled_local(bounds.size),axes[b]*bounds.get_center()))
    return boxes

## One box over all slats of each of the two shutters.
func slab(at: PackedVector3Array,row: int) -> PackedInt32Array:
    var out := PackedInt32Array()
    for side in [-1.0,1.0]:
        var bounds := AABB()
        for p in at:
            if p.x*side>0.0: bounds = AABB(p,Vector3.ZERO) if bounds==AABB() else bounds.expand(p)
        out.append_array(add_box(Transform3D(Basis.from_scale(bounds.size),bounds.get_center()),row))
    return out

func add_box(box: Transform3D,row: int) -> PackedInt32Array:
    var first := points.size()
    var along: PackedFloat32Array = cube[Mesh.ARRAY_TANGENT]
    for i in cube[Mesh.ARRAY_VERTEX].size():
        points.append(box*cube[Mesh.ARRAY_VERTEX][i])
        # Rounded, because the compressed format turns a tangent 0.001 degrees off square into a flipped normal.
        normals.append((box.basis*cube[Mesh.ARRAY_NORMAL][i].round()).normalized())
        var tangent := (box.basis*Vector3(along[i*4],along[i*4+1],along[i*4+2]).round()).normalized()
        tangents.append_array([tangent.x,tangent.y,tangent.z,along[i*4+3]])
    uvs.append_array(cube[Mesh.ARRAY_TEX_UV])
    mark(row,cube[Mesh.ARRAY_VERTEX].size())
    return shifted(cube[Mesh.ARRAY_INDEX],first)
