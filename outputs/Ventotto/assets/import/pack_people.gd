@tool
extends EditorScenePostImport
## Packs a person while their .glb is imported. The file holds seven skinned meshes with a picture or two
## each, all of them see-through. The game gets one skinned mesh of two surfaces, opaque (skin, clothes,
## shoes, eyes) and see-through (hair, brows, lashes), which share one atlas and one normal map.
## Vertex colour tells the parts apart: red is cloth, which can be dyed, green is skin, blue is roughness.
## After changing this script reimport the people: Godot does not notice such a change by itself.

const SOLID := preload("res://assets/people/person.gdshader")
const HAIR := preload("res://assets/people/person_hair.gdshader")
const ATLAS := Vector2i(2048,1024)
const GUTTER := 8 # Texels around every piece, so that mipmaps do not mix it with its neighbours.
# Texels across the whole picture of each part. Shoes, eyes, brows and lashes are drawn far finer than
# anyone can see, so they give up their room to skin and clothes. When a person does not fit, everything
# but the skin shrinks a little.
const TEXELS := {"skin":1024,"suit":1024,"shoes":352,"low-poly":192,"eyebrow":192,"eyelash":192,"hair":640}
const SEE_THROUGH := ["eyebrow","eyelash","hair"] # In drawing order: a fringe hangs over the brows.

func _post_import(scene: Node) -> Object:
    var meshes := scene.find_children("*","MeshInstance3D",true,false)
    var parts: Array[Dictionary] = []
    var pieces: Array[Dictionary] = []
    var female := false
    for node: MeshInstance3D in meshes:
        female = female or "female" in node.name
        parts.append(read(node))
        pieces.append_array(cut(parts[-1]))
    fit(pieces)
    var pictures := paint(parts,pieces)
    var body: MeshInstance3D = meshes[0].duplicate()
    body.name = "Body"
    body.mesh = join(parts,pictures,rest_transforms(meshes[0]))
    # Clothes are single sheets: light that gets in at the collar has to stop at the inside of the back.
    body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
    meshes[0].get_parent().add_child(body)
    body.owner = scene
    for node: MeshInstance3D in meshes: node.free()
    scene.set_meta("female",female)
    return scene

func kind(name: String) -> String:
    for word: String in TEXELS:
        if word in name: return word
    return "skin" if name.ends_with(" Skin") else "hair"

func read(node: MeshInstance3D) -> Dictionary:
    var look: StandardMaterial3D = node.mesh.surface_get_material(0)
    var what := kind(node.name)
    return {
        "kind":what,
        "arrays":node.mesh.surface_get_arrays(0),
        "albedo":look.albedo_texture.get_image(),
        # The "normal map" of the brows is a dark picture of brows, not a normal map.
        "normal":look.normal_texture.get_image() if look.normal_enabled and what!="eyebrow" else null,
        "roughness":look.roughness}

# ---------------------------------------------------------------- pieces

## Splits a part into the pieces of its UV layout and joins those that take less room together than apart.
func cut(part: Dictionary) -> Array[Dictionary]:
    var uv: PackedVector2Array = part.arrays[Mesh.ARRAY_TEX_UV]
    var indices: PackedInt32Array = part.arrays[Mesh.ARRAY_INDEX]
    var first := {}
    var root := PackedInt32Array()
    root.resize(uv.size())
    # Vertices that differ only in their normals lie on the same spot of the picture.
    for i in uv.size(): root[i] = first.get_or_add(uv[i],i)
    for i in range(0,indices.size(),3):
        var a := top(root,indices[i])
        root[top(root,indices[i+1])] = a
        root[top(root,indices[i+2])] = a
    var islands := {}
    for i in uv.size():
        var at := top(root,i)
        islands[at] = (islands[at] as Rect2).expand(uv[i]) if islands.has(at) else Rect2(uv[i],Vector2.ZERO)
    var pad: float = float(GUTTER)/TEXELS[part.kind]
    var boxes: Array[Rect2] = []
    for at: int in islands: boxes.append(islands[at])
    var joined := true
    while joined:
        joined = false
        for i in range(boxes.size()-1,0,-1):
            for k in i:
                var both := boxes[i].merge(boxes[k])
                if both.grow(pad).get_area()<=boxes[i].grow(pad).get_area()+boxes[k].grow(pad).get_area():
                    boxes[k] = both
                    boxes.remove_at(i)
                    joined = true
                    break
    var pieces: Array[Dictionary] = []
    for box in boxes: pieces.append({"kind":part.kind,"box":box})
    var home := {}
    for at: int in islands:
        for piece in pieces:
            if (piece.box as Rect2).grow(1e-6).encloses(islands[at]): home[at] = piece
    part.pieces = pieces
    part.home = [] # Vertex -> piece.
    for i in uv.size(): part.home.append(home[top(root,i)])
    return pieces

func top(root: PackedInt32Array,i: int) -> int:
    while root[i]!=i: i = root[i]
    return i

## Finds the largest scale at which every piece has a place in the atlas.
func fit(pieces: Array[Dictionary]) -> void:
    if place(pieces,1.0): return
    var low := .5
    var high := 1.0
    for i in 7:
        var middle := (low+high)*.5
        if place(pieces,middle): low = middle
        else: high = middle
    if not place(pieces,low): push_error("The atlas is too small for "+get_source_file())

func place(pieces: Array[Dictionary],scale: float) -> bool:
    for piece in pieces:
        piece.texels = TEXELS[piece.kind]*(1.0 if piece.kind=="skin" else scale)
        # Whole blocks of 4x4 texels, so that compression never mixes two pieces.
        piece.size = Vector2i(((piece.box.size*piece.texels+Vector2.ONE*2*GUTTER)/4.0).ceil())*4
    var order := pieces.duplicate()
    order.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return maxi(a.size.x,a.size.y)>maxi(b.size.x,b.size.y))
    var free: Array[Rect2i] = [Rect2i(Vector2i.ZERO,ATLAS)]
    for piece in order:
        var best := ATLAS
        var spot := Rect2i()
        for room in free:
            var spare: Vector2i = room.size-piece.size
            var score := Vector2i(mini(spare.x,spare.y),maxi(spare.x,spare.y))
            if score.x<0 or score>=best: continue
            best = score
            spot = Rect2i(room.position,piece.size)
        if not spot.has_area(): return false
        piece.at = spot.position
        # What is left of the rooms the piece cuts into: up to four overlapping ones from each.
        var kept: Array[Rect2i] = []
        var fresh: Array[Rect2i] = []
        for room in free:
            if not room.intersects(spot):
                kept.append(room)
                continue
            if spot.position.x>room.position.x: fresh.append(Rect2i(room.position,Vector2i(spot.position.x-room.position.x,room.size.y)))
            if spot.position.y>room.position.y: fresh.append(Rect2i(room.position,Vector2i(room.size.x,spot.position.y-room.position.y)))
            if spot.end.x<room.end.x: fresh.append(Rect2i(spot.end.x,room.position.y,room.end.x-spot.end.x,room.size.y))
            if spot.end.y<room.end.y: fresh.append(Rect2i(room.position.x,spot.end.y,room.size.x,room.end.y-spot.end.y))
        for room in fresh:
            if not kept.any(func(other: Rect2i) -> bool: return other.encloses(room)):
                kept = kept.filter(func(other: Rect2i) -> bool: return not room.encloses(other))
                kept.append(room)
        free = kept
    return true

# ---------------------------------------------------------------- pictures

func paint(parts: Array[Dictionary],pieces: Array[Dictionary]) -> Dictionary:
    var atlas := Image.create_empty(ATLAS.x,ATLAS.y,false,Image.FORMAT_RGBA8)
    atlas.fill(Color.BLACK)
    # Folds of cloth are soft, half the size is enough for them.
    var bumps := Image.create_empty(ATLAS.x/2,ATLAS.y/2,false,Image.FORMAT_RGBA8)
    bumps.fill(Color(.5,.5,1.0))
    var bumpy := false
    for part in parts:
        for picture: Image in [part.albedo,part.normal]:
            if picture==null: continue
            var width := picture.get_width()
            picture.clear_mipmaps()
            picture.convert(Image.FORMAT_RGBA8)
            var mask := covered(part.arrays,width)
            for piece: Dictionary in part.pieces:
                var from := source(piece,width)
                if picture==part.normal:
                    bumpy = true
                    bumps.blit_rect(trim(picture,mask,from,piece.size/2),Rect2i(Vector2i.ZERO,piece.size/2),piece.at/2)
                    continue
                var patch := trim(picture,mask,from,piece.size)
                patch.convert(Image.FORMAT_RGB8)
                patch.convert(Image.FORMAT_RGBA8)
                if part.kind in SEE_THROUGH: veil(patch,trim(as_color(picture),mask,from,piece.size))
                atlas.blit_rect(patch,Rect2i(Vector2i.ZERO,piece.size),piece.at)
    atlas.generate_mipmaps()
    # S3TC would save a third of the download, but it greens dark suits and washes out striped shirts.
    atlas.compress(Image.COMPRESS_BPTC)
    bumps.convert(Image.FORMAT_RGB8)
    bumps.generate_mipmaps(true)
    bumps.compress(Image.COMPRESS_S3TC,Image.COMPRESS_SOURCE_NORMAL)
    return {"atlas":ImageTexture.create_from_image(atlas),"bumps":ImageTexture.create_from_image(bumps) if bumpy else null}

## The part of a picture `width` texels wide that ends up in the atlas as this piece, gutters included.
func source(piece: Dictionary,width: int) -> Rect2i:
    var size := Vector2i((Vector2(piece.size)*width/piece.texels).round())
    return Rect2i(Vector2i(((piece.box as Rect2).get_center()*width-Vector2(size)*.5).round()),size)

## Cuts out one piece. The background goes: next to the piece its edge colours run on, further out lies its
## average colour, so filtering and mipmaps pull in nothing foreign and the emptiness compresses to nothing.
func trim(picture: Image,mask: Image,from: Rect2i,size: Vector2i) -> Image:
    var alone := Image.create_empty(from.size.x,from.size.y,false,Image.FORMAT_RGBA8)
    alone.blit_rect_mask(picture,mask,from,Vector2i.ZERO)
    var small: Image = alone.duplicate()
    small.premultiply_alpha()
    small.generate_mipmaps()
    var average := small.get_data().slice(-4) # The last mipmap is a single texel.
    var share := maxf(average[3],1.0)
    var out := Image.create_empty(from.size.x,from.size.y,false,Image.FORMAT_RGBA8)
    out.fill(Color(average[0]/share,average[1]/share,average[2]/share,0.0))
    out.blit_rect_mask(alone,alone,Rect2i(Vector2i.ZERO,from.size),Vector2i.ZERO)
    out.fix_alpha_edges()
    if from.size!=size: out.resize(size.x,size.y,Image.INTERPOLATE_LANCZOS)
    return out

## The transparency of a picture as a colour (green), so that it can run on past the edges as colours do.
## Otherwise the nothing around the hair shines through its partings.
func as_color(picture: Image) -> Image:
    var pair: Image = picture.duplicate()
    pair.convert(Image.FORMAT_LA8)
    pair = Image.create_from_data(pair.get_width(),pair.get_height(),false,Image.FORMAT_RG8,pair.get_data())
    pair.convert(Image.FORMAT_RGBA8)
    return pair

func veil(patch: Image,clear: Image) -> void:
    var data := patch.get_data()
    var green := clear.get_data()
    for i in range(0,data.size(),4): data[i+3] = green[i+1]
    patch.set_data(patch.get_width(),patch.get_height(),false,Image.FORMAT_RGBA8,data)

## A mask of the texels that lie on the model.
func covered(arrays: Array,width: int) -> Image:
    var mask := Image.create_empty(width,width,false,Image.FORMAT_RGBA8)
    var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    for i in range(0,indices.size(),3):
        var a := uv[indices[i]]*width
        var b := uv[indices[i+1]]*width
        var c := uv[indices[i+2]]*width
        if a.y>b.y: var t := a; a = b; b = t
        if b.y>c.y: var t := b; b = c; c = t
        if a.y>b.y: var t := a; a = b; b = t
        for y in range(ceili(a.y-.5),ceili(c.y-.5)):
            var row := y+.5
            var x := a.x+(c.x-a.x)*(row-a.y)/(c.y-a.y)
            var z := a.x+(b.x-a.x)*(row-a.y)/(b.y-a.y) if row<b.y else b.x+(c.x-b.x)*(row-b.y)/(c.y-b.y)
            var left := ceili(minf(x,z)-.5)
            mask.fill_rect(Rect2i(left,y,ceili(maxf(x,z)-.5)-left,1),Color.WHITE)
    return mask

# ---------------------------------------------------------------- mesh

func join(parts: Array[Dictionary],pictures: Dictionary,rest: Array) -> ArrayMesh:
    var solid := parts.filter(func(part: Dictionary) -> bool: return not part.kind in SEE_THROUGH)
    var hair := parts.filter(func(part: Dictionary) -> bool: return part.kind in SEE_THROUGH)
    hair.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return SEE_THROUGH.find(a.kind)<SEE_THROUGH.find(b.kind))
    var mesh := ImporterMesh.new()
    for surface: Array in [["solid",solid,SOLID],["hair",hair,HAIR]]:
        var look := ShaderMaterial.new()
        look.shader = surface[2]
        look.set_shader_parameter("atlas",pictures.atlas)
        if surface[2]==SOLID and pictures.bumps!=null: look.set_shader_parameter("bumps",pictures.bumps)
        # No compressed attributes: the Compatibility renderer cannot skin them.
        mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES,merge(surface[1]),[],{},look,surface[0])
    mesh.generate_lods(60.0,25.0,rest)
    return mesh.get_mesh()

func merge(parts: Array) -> Array:
    var points := PackedVector3Array()
    var colors := PackedColorArray()
    var spots := PackedVector2Array()
    var indices := PackedInt32Array()
    var out := []
    out.resize(Mesh.ARRAY_MAX)
    for part: Dictionary in parts:
        var arrays: Array = part.arrays
        var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
        var width: int = part.albedo.get_width()
        var color := Color(float(part.kind=="suit"),float(part.kind=="skin"),part.roughness)
        for index: int in arrays[Mesh.ARRAY_INDEX]: indices.append(points.size()+index)
        # Digits nobody can see (over 0.1 mm, a tenth of a texel) are dropped: they do not compress.
        for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]: points.append(point.snapped(Vector3.ONE/16384.0))
        for i in uv.size():
            var piece: Dictionary = part.home[i]
            var from := source(piece,width)
            var spot := (uv[i]*width-Vector2(from.position))/Vector2(from.size)*Vector2(piece.size)+Vector2(piece.at)
            spots.append((spot/Vector2(ATLAS)).snapped(Vector2.ONE/32768.0))
            colors.append(color)
        for stream: int in [Mesh.ARRAY_NORMAL,Mesh.ARRAY_TANGENT,Mesh.ARRAY_BONES,Mesh.ARRAY_WEIGHTS]:
            if out[stream]==null: out[stream] = arrays[stream].duplicate()
            else: out[stream].append_array(arrays[stream])
    out[Mesh.ARRAY_VERTEX] = points
    out[Mesh.ARRAY_COLOR] = colors
    out[Mesh.ARRAY_TEX_UV] = spots
    out[Mesh.ARRAY_INDEX] = indices
    return out

## Where the rest pose puts the vertices of each bone; the LOD generator wants to know.
func rest_transforms(node: MeshInstance3D) -> Array[Transform3D]:
    var skeleton: Skeleton3D = node.get_node(node.skeleton)
    var out: Array[Transform3D] = []
    for i in node.skin.get_bind_count():
        var name := node.skin.get_bind_name(i)
        var bone := node.skin.get_bind_bone(i) if name.is_empty() else skeleton.find_bone(name)
        out.append(skeleton.get_bone_global_rest(bone)*node.skin.get_bind_pose(i))
    return out
