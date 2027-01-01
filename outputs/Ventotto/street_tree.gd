extends RefCounted
## A linden for the pavements and the park: trunk, limbs and some 2900 leaves in one mesh. Two lighter versions have
## fewer but larger leaves, and the renderer takes one of them as soon as the difference is smaller than a pixel.
## It is drawn with the material of the street kit: UV2.x is row 0 there (the colour comes from the vertex), UV2.y
## says how far the wind moves a place, and UV.x is 1 for leaves, which let the sun through.

const CLUSTERS := 34
const LEAVES := 84 # In every cluster.
const LIGHTER := {.022:[24,1.75],.075:[6,3.3]} # Error in metres -> leaves in a cluster and how much larger they are.
const CROWN := Vector3(0,3.75,0) # Its middle,
const SPREAD := Vector3(1.45,1.55,1.45) # and how far it reaches.
const BARK := Color("#857c6e")
const LEAF := [Color("#769746"),Color("#86a54f"),Color("#688a3d"),Color("#98ab59")]

var rng := RandomNumberGenerator.new()
var points := PackedVector3Array()
var normals := PackedVector3Array()
var tangents := PackedFloat32Array()
var colours := PackedColorArray()
var uvs := PackedVector2Array()
var kinds := PackedVector2Array()

func build(material: Material) -> ArrayMesh:
    rng.seed = 1565
    var wood := PackedInt32Array()
    var fork := Vector3(.05,2.15,-.03)
    wood.append_array(limb([Vector3(0,-.1,0),Vector3(.02,.25,.0),Vector3(-.03,1.2,.03),fork,Vector3(.02,3.2,.02),Vector3(-.05,4.5,.04)],[.19,.135,.115,.10,.06,.02],7))
    var middles: Array[Vector3] = []
    for i in CLUSTERS: # Evenly over a ball (a Fibonacci spiral), a little disordered and flatter below.
        var y := 1.0-2.0*(i+.5)/CLUSTERS
        var around := i*2.39996+rng.randf_range(-.3,.3)
        var out := Vector3(cos(around)*sqrt(1.0-y*y),y*(1.0 if y>0.0 else .72),sin(around)*sqrt(1.0-y*y))
        middles.append(CROWN+out*SPREAD*rng.randf_range(.58,.86))
    for i in range(3,CLUSTERS,4):
        var knee := fork.lerp(middles[i],.5)+Vector3(0,rng.randf_range(.0,.22),0)
        wood.append_array(limb([fork+Vector3(0,rng.randf_range(-.1,.6),0),knee,middles[i]],[.055,.035,.012],5))
    var near := wood.duplicate()
    near.append_array(foliage(middles,LEAVES,1.0))
    var lighter := {}
    for error: float in LIGHTER:
        var indices := wood.duplicate()
        indices.append_array(foliage(middles,LIGHTER[error][0],LIGHTER[error][1]))
        lighter[error] = indices
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = points
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_TANGENT] = tangents
    arrays[Mesh.ARRAY_COLOR] = colours
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_TEX_UV2] = kinds
    arrays[Mesh.ARRAY_INDEX] = near
    var mesh := ArrayMesh.new()
    mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lighter)
    mesh.surface_set_material(0,material)
    return mesh

func point(at: Vector3,normal: Vector3,colour: Color,sway: float,leaf := 0.0) -> void:
    points.append(at)
    normals.append(normal)
    var along := normal.cross(Vector3.UP if absf(normal.y)<.9 else Vector3.RIGHT).normalized()
    tangents.append_array([along.x,along.y,along.z,1.0])
    colours.append(colour)
    uvs.append(Vector2(leaf,0))
    kinds.append(Vector2(0,sway))

## A round bough through the given places, thinner towards its end.
func limb(way: Array,thick: Array,sides: int) -> PackedInt32Array:
    var indices := PackedInt32Array()
    var first := points.size()
    for i in way.size():
        var along: Vector3 = (way[mini(i+1,way.size()-1)]-way[maxi(i-1,0)]).normalized()
        var right := along.cross(Vector3.FORWARD).normalized()
        for k in sides:
            var out := right.rotated(along,TAU*k/sides)
            point(way[i]+out*thick[i],out,BARK*rng.randf_range(.8,1.15),smoothstep(1.5,5.0,way[i].y))
            if i==0: continue
            var a := first+(i-1)*sides+k
            var b := first+(i-1)*sides+(k+1)%sides
            indices.append_array([a,b,a+sides,b,b+sides,a+sides])
    return indices

## Leaves around the middles of the clusters. What lies deep inside or low in the crown gets less light.
func foliage(middles: Array[Vector3],number: int,size: float) -> PackedInt32Array:
    var indices := PackedInt32Array()
    for middle in middles:
        var tone: Color = LEAF[rng.randi()%LEAF.size()]
        for i in number:
            var away := Vector3(rng.randfn(),rng.randfn()*.8,rng.randfn())*.27
            var at := middle+away
            var out := ((at-CROWN)/SPREAD)
            var depth := clampf(out.length(),0.0,1.2)
            out = out.normalized()
            var face := (out+Vector3(rng.randfn(),rng.randfn()+.5,rng.randfn())*.55).normalized() # Which way the leaf looks.
            var tip := face.cross(Vector3(rng.randfn(),rng.randfn(),rng.randfn())).normalized()
            tip = (tip+Vector3.DOWN*.45).slide(face).normalized()
            var across := tip.cross(face)
            var long := rng.randf_range(.052,.082)*size
            var wide := long*.72
            var normal := (out*.9+away.normalized()*.5+face*.45).normalized()
            var light := clampf(.52+.36*depth*depth+.20*out.y+rng.randf_range(-.09,.09),.4,1.15)
            var colour := Color(tone.r*light,tone.g*light,tone.b*light)
            var n := points.size()
            for corner: Vector3 in [-tip*long,across*wide-tip*long*.15,tip*long,-across*wide-tip*long*.15]:
                point(at+corner,normal,colour,1.0,1.0)
            indices.append_array([n,n+1,n+2,n,n+2,n+3] if (across*wide+tip*long*.85).cross(tip*long*2.0).dot(face)<0.0 else [n,n+2,n+1,n,n+3,n+2])
    return indices
