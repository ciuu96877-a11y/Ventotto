@tool
extends RefCounted
## The simple shapes that cab_parts.gd puts the driver's cab together from. Each call adds one piece; `mesh()` makes a
## single mesh of all of them. Sizes are in metres. A piece lies around the origin with its upper side towards +Y,
## and `at` says where it goes. cab.gdshader draws them all; for it every corner carries what the piece is made of,
## how worn it is there and, after bake(), how much light gets to it.

# What a piece is made of, as cab.gdshader numbers it.
enum {WOOD,IRON,BRASS,STEEL,GLOSS,PRINT,DIAL,LEATHER,LINO,CLOTH,PAINT,HAND,ETCHED,BULB}
const RIM := .007 # Wear reaches this far from an edge.
const ROUND := .6 # Rods and pipes throw a shadow as thin as this: a thick one would fall on the rod itself, in stripes.
const SMALL := .012 # Half the length of what is too small to throw a shadow.
const SEAT := 5.42 # Further back along the tram than this nothing is seen while the driver looks ahead.
const LIGHTEST := 1.25 # Wood may be this much lighter than oak. A corner holds no colour over 1, so cab.gdshader multiplies by it.

var at := Transform3D.IDENTITY
var kind := WOOD
var tint := Color.WHITE
var rub := 0.0 # How much hands have polished it, 0..1.
var wear := 1.0 # How much its edges have suffered, 0..1.
var prints := {} # Where on cab_print.png each picture is.
var dice := RandomNumberGenerator.new()

var points := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var uvs2 := PackedVector2Array() # Kind, rub.
var colors := PackedColorArray() # Tint, and a number of its own for every piece.
var edges := PackedFloat32Array()
var shade := PackedFloat32Array() # 0 open, 1 shut in by what is close.
var sky := PackedFloat32Array() # Light that comes in through the windows.
var indices := PackedInt32Array()
var casts := PackedVector3Array() # What throws shadows: see shadow(). Three places for each triangle.

var own := 0.0
var origin := Vector2.ZERO # Shifts the grain, so that no two boards are alike.

## How many ways to look from every corner in bake(). CAB_RAYS in the environment makes it quicker while trying things out.
static func rays(usual: int) -> int:
    return mini(usual,maxi(6,int(OS.get_environment("CAB_RAYS")))) if OS.has_environment("CAB_RAYS") else usual

func use(what: int,colour := Color.WHITE,polish := 0.0,worn := 1.0) -> void:
    kind = what
    tint = colour
    rub = polish
    wear = worn

## Starts a new piece; `across`: how wide the board is that it is cut from.
func fresh(across := .05) -> void:
    own = dice.randf()
    origin = Vector2(dice.randf()*1.2,dice.randi_range(0,7)*.1)
    if across<=.1: origin.y += .05+(.05-across*.5)*dice.randf_range(-.9,.9)

## `uv`: metres on the surface, the first number along the grain: cab.gdshader learns from it which way that runs.
func add(p: Vector3,n: Vector3,uv: Vector2,edge := 0.0) -> void:
    points.append(at*p)
    normals.append((at.basis*n).normalized())
    uvs.append(uv)
    uvs2.append(Vector2(kind,rub))
    var most := LIGHTEST if kind==WOOD else 1.0
    colors.append(Color(tint.r/most,tint.g/most,tint.b/most,own))
    edges.append(edge*wear)

## A triangle turned the right way round: the front of a face is where its normals point.
func face(a: int,b: int,c: int) -> void:
    var out := (points[b]-points[a]).cross(points[c]-points[a])
    if out.length_squared()<1e-16: return
    indices.append(a)
    if out.dot(normals[a]+normals[b]+normals[c])>0.0:
        indices.append(c); indices.append(b)
    else:
        indices.append(b); indices.append(c)

## Joins `rows` rows of `columns` corners that were added last, beginning with number `first`.
func grid(first: int,rows: int,columns: int) -> void:
    for r in rows-1:
        for c in columns-1:
            var i := first+r*columns+c
            face(i,i+1,i+columns+1)
            face(i,i+columns+1,i+columns)

## Shapes for the shadow: a block, and a body with the same number of corners in every ring around the Y axis.
func cast_box(h: Vector3) -> void:
    if h[h.max_axis_index()]<SMALL: return
    for axis in 3:
        for side: float in [-1.0,1.0]:
            var n := Vector3.ZERO
            n[axis] = side*h[axis]
            var a := Vector3.ZERO
            a[(axis+1)%3] = h[(axis+1)%3]
            var b := Vector3.ZERO
            b[(axis+2)%3] = h[(axis+2)%3]*side
            for spot: Vector3 in [-a-b,a+b,a-b,-a-b,-a+b,a+b]: casts.append(at*(n+spot))

func cast_rings(rings: Array[PackedVector3Array],closed := true) -> void:
    var n := rings[0].size()
    for r in rings.size()-1:
        for i in n:
            var k := (i+1)%n
            for spot: Vector3 in [rings[r][i],rings[r+1][k],rings[r][k],rings[r][i],rings[r+1][i],rings[r+1][k]]: casts.append(at*spot)
    if not closed: return
    for end: PackedVector3Array in [rings[0],rings[-1]]:
        for i in range(1,n-1):
            for spot: Vector3 in [end[0],end[i],end[i+1]]: casts.append(at*spot)

## Where a side of this half length is cut: close to the ends, where wear stops, and often enough between for soft shade.
## With `rims` off only the rounded edge itself wears: enough for what nobody sees from near.
func cuts(half: float,cut: float,rims := true) -> PackedFloat32Array:
    var out := PackedFloat32Array([-half])
    if not rims:
        var n := ceili(2.0*half/cut)
        for i in range(1,n): out.append(-half+2.0*half*i/n)
    elif half>RIM*1.5:
        var inner := half-RIM
        var n := maxi(1,ceili(2.0*inner/cut))
        for i in n+1: out.append(-inner+2.0*inner*i/n)
    out.append(half)
    return out

## A block with rounded edges. `grain`: the axis along which its wood grew.
func box(size: Vector3,r := .003,grain := 0,steps := 1,cut := .06,rims := true) -> void:
    var h := size*.5
    r = minf(r,minf(h.x,minf(h.y,h.z))*.96)
    var a1 := (grain+1)%3
    var a2 := (grain+2)%3
    fresh(maxf(size[a1],size[a2]))
    cast_box(h-Vector3.ONE*r*.3)
    var lines: Array[PackedFloat32Array] = [cuts(h.x-r,cut,rims),cuts(h.y-r,cut,rims),cuts(h.z-r,cut,rims)]
    for axis in 3:
        var i := (axis+1)%3
        var j := (axis+2)%3
        for side: float in [-1.0,1.0]:
            var first := points.size()
            var n := Vector3.ZERO
            n[axis] = side
            for a in lines[i].size():
                for b in lines[j].size():
                    var p := Vector3.ZERO
                    p[axis] = side*h[axis]
                    p[i] = lines[i][a]
                    p[j] = lines[j][b]
                    var rim := a==0 or b==0 or a==lines[i].size()-1 or b==lines[j].size()-1
                    add(p,n,side_uv(p,axis,grain),1.0 if rim and rims else 0.0)
            grid(first,lines[i].size(),lines[j].size())
    for k in 3:
        var i := (k+1)%3
        var j := (k+2)%3
        for si: float in [-1.0,1.0]:
            for sj: float in [-1.0,1.0]:
                var first := points.size()
                for l in lines[k]:
                    for q in steps+1:
                        var turn := PI*.5*q/steps
                        var n := Vector3.ZERO
                        n[i] = si*cos(turn)
                        n[j] = sj*sin(turn)
                        var p := Vector3.ZERO
                        p[k] = l
                        p[i] = si*(h[i]-r)+n[i]*r
                        p[j] = sj*(h[j]-r)+n[j]*r
                        add(p,n,side_uv(p,i,grain),1.0)
                grid(first,lines[k].size(),steps+1)
    for sx: float in [-1.0,1.0]:
        for sy: float in [-1.0,1.0]:
            for sz: float in [-1.0,1.0]:
                var first := points.size()
                for a in steps+1: # Rows from the top of the ball down to its side.
                    var fall := PI*.5*a/steps
                    for b in a+1:
                        var turn := PI*.5*b/maxi(a,1)
                        var n := Vector3(sin(fall)*cos(turn),cos(fall),sin(fall)*sin(turn))*Vector3(sx,sy,sz)
                        var p := Vector3(sx*(h.x-r),sy*(h.y-r),sz*(h.z-r))+n*r
                        add(p,n,side_uv(p,0,grain),1.0)
                for a in steps:
                    var row := first+a*(a+1)/2
                    var next := row+a+1
                    for b in a+1:
                        face(row+b,next+b,next+b+1)
                        if b<a: face(row+b,next+b+1,row+b+1)

## A block with sharp edges, for what is too small for anything else.
func block(size: Vector3) -> void:
    fresh()
    cast_box(size*.5)
    for axis in 3:
        for side: float in [-1.0,1.0]:
            var first := points.size()
            var n := Vector3.ZERO
            n[axis] = side
            for a: float in [-.5,.5]:
                for b: float in [-.5,.5]:
                    var p := Vector3.ZERO
                    p[axis] = side*.5*size[axis]
                    p[(axis+1)%3] = a*size[(axis+1)%3]
                    p[(axis+2)%3] = b*size[(axis+2)%3]
                    add(p,n,side_uv(p,axis,(axis+1)%3))
            grid(first,2,2)

func side_uv(p: Vector3,axis: int,grain: int) -> Vector2:
    if axis==grain: return origin+Vector2(p[(axis+1)%3]*.15,p[(axis+2)%3]) # The sawn end.
    return origin+Vector2(p[grain],p[3-axis-grain])

## Outlines seen from above: corners and the way each of them looks out.
func rectangle(w: float,d: float,r: float,steps := 4) -> Array:
    return rounded(PackedVector2Array([Vector2(w,d)*.5,Vector2(-w,d)*.5,Vector2(-w,-d)*.5,Vector2(w,-d)*.5]),r,steps)

## A convex outline with its corners rounded off. With `r` of zero they stay sharp.
func rounded(corners: PackedVector2Array,r: float,steps := 3) -> Array:
    var spots := PackedVector2Array()
    var outs := PackedVector2Array()
    var middle := Vector2.ZERO
    for c in corners: middle += c/corners.size()
    var n := corners.size()
    for i in n:
        var c := corners[i]
        var before := (c-corners[(i+n-1)%n]).normalized()
        var after := (corners[(i+1)%n]-c).normalized()
        var n1 := before.orthogonal()
        if n1.dot(c-middle)<0.0: n1 = -n1
        var n2 := after.orthogonal()
        if n2.dot(c-middle)<0.0: n2 = -n2
        if r<=0.0:
            spots.append(c); outs.append(n1)
            spots.append(c); outs.append(n2)
            continue
        var half := absf(before.angle_to(after))*.5
        var centre := c-(n1+n2).normalized()*(r/cos(half))
        for k in steps+1:
            var out := n1.slerp(n2,float(k)/steps).normalized()
            spots.append(centre+out*r)
            outs.append(out)
    return [spots,outs]

func circle(r: float,steps: int) -> Array:
    var spots := PackedVector2Array()
    var outs := PackedVector2Array()
    for i in steps:
        var out := Vector2.from_angle(TAU*i/steps)
        spots.append(out*r)
        outs.append(out)
    return [spots,outs]

## The same outline with more corners on its long straight sides, so that shade can fall on them softly.
func filled(outline: Array,cut: float) -> Array:
    var spots := PackedVector2Array()
    var outs := PackedVector2Array()
    var n: int = outline[0].size()
    for i in n:
        var p: Vector2 = outline[0][i]
        var q: Vector2 = outline[0][(i+1)%n]
        spots.append(p)
        outs.append(outline[1][i])
        var extra := ceili(p.distance_to(q)/cut)-1
        for k in range(1,extra+1):
            spots.append(p.lerp(q,float(k)/(extra+1)))
            outs.append((outline[1][i] as Vector2).slerp(outline[1][(i+1)%n],float(k)/(extra+1)))
    return [spots,outs]

## A plate with this outline: `high` metres thick, standing on y = 0, its upper and lower edges rounded.
func slab(outline: Array,high: float,r := .003,r_low := .0,grain := 0,steps := 1,cut := .05) -> void:
    var size := Vector2.ZERO
    for p: Vector2 in outline[0]: size = size.max(p.abs()*2.0)
    fresh(size.y if grain==0 else size.x)
    r = minf(r,high*.5)
    if size[size.max_axis_index()]>SMALL*2.0: # For the shadow every corner that is cut off is cut once.
        var ring: Array[PackedVector3Array] = [PackedVector3Array(),PackedVector3Array()]
        var last := Vector2.INF
        for i in outline[0].size():
            var p: Vector2 = outline[0][i]
            if p.distance_to(last)<.010: continue
            last = p
            p -= (outline[1][i] as Vector2)*r*.3
            ring[0].append(Vector3(p.x,r_low*.3,p.y))
            ring[1].append(Vector3(p.x,high-r*.3,p.y))
        if ring[0].size()>2: cast_rings(ring)
    outline = filled(outline,cut)
    var rings := [] # Inset, height, tilt of the normal upwards, wear.
    if r_low>0.0:
        rings.append([r_low,0.0,-PI*.5,1.0])
        for k in range(1,steps): rings.append([r_low*(1.0-sin(PI*.5*k/steps)),r_low*(1.0-cos(PI*.5*k/steps)),-PI*.5*(1.0-float(k)/steps),1.0])
    rings.append([0.0,r_low,0.0,1.0 if r_low>0.0 else 0.0])
    var tall := high-r-r_low
    if tall>RIM*3.0:
        rings.append([0.0,r_low+RIM,0.0,0.0])
        for k in range(1,ceili(tall/cut)): rings.append([0.0,r_low+lerpf(RIM,tall-RIM,float(k)/ceili(tall/cut)),0.0,0.0])
        rings.append([0.0,high-r-RIM,0.0,0.0])
    rings.append([0.0,high-r,0.0,1.0])
    for k in range(1,steps+1): rings.append([r*(1.0-cos(PI*.5*k/steps)),high-r+r*sin(PI*.5*k/steps),PI*.5*k/steps,1.0])
    walls(outline,rings,grain)
    cap(outline,r,high,1.0,grain,cut)
    if r_low<=0.0: return
    cap(outline,r_low,0.0,-1.0,grain,1.0)

func walls(outline: Array,rings: Array,_grain: int) -> void:
    var spots: PackedVector2Array = outline[0]
    var outs: PackedVector2Array = outline[1]
    var first := points.size()
    var n := spots.size()
    var round_ := 0.0
    var way := PackedFloat32Array([0.0])
    for i in n:
        round_ += spots[i].distance_to(spots[(i+1)%n])
        way.append(round_)
    for ring: Array in rings:
        for i in n+1:
            var k := i%n
            var p := spots[k]-outs[k]*float(ring[0])
            var side := Vector3(outs[k].x,0,outs[k].y)
            add(Vector3(p.x,ring[1],p.y),side*cos(ring[2])+Vector3.UP*sin(ring[2]),origin+Vector2(way[i],ring[1]),ring[3])
    grid(first,rings.size(),n+1)

## The flat top (`up` of 1) or bottom (-1) of a plate, in ever smaller rings around its middle line.
func cap(outline: Array,inset: float,y: float,up: float,grain: int,cut: float) -> void:
    var spots: PackedVector2Array = outline[0]
    var outs: PackedVector2Array = outline[1]
    var n := spots.size()
    var area := Rect2(spots[0],Vector2.ZERO)
    for p in spots: area = area.expand(p)
    var middle := area.get_center()
    var half := area.size*.5
    var short := minf(half.x,half.y)
    var line := half-Vector2(short,short) # How far the middle line reaches.
    var first := points.size()
    var count := clampi(ceili(short/cut),1,12)
    var rows := count+2
    for k in rows:
        for i in n+1:
            var p := spots[i%n]-outs[i%n]*(inset if k==0 else inset+RIM)
            if k>1: p = p.lerp(middle+(p-middle).clamp(-line,line),float(k-1)/count)
            add(Vector3(p.x,y,p.y),Vector3.UP*up,origin+(Vector2(p.x,p.y) if grain==0 else Vector2(p.y,p.x)),1.0 if k==0 else 0.0)
    grid(first,rows,n+1)

## Something turned on a lathe. `profile`: distance from the axis and height, from the bottom up around the outside.
## Corners get a small bevel of `bevel`; where the line bends only a little it stays smooth.
func lathe(profile: Array,bevel := .0012,steps := 0,turned_wood := false,thin := .98) -> void:
    var wide := 0.0
    for p: Vector2 in profile: wide = maxf(wide,p.x)
    if steps==0: steps = clampi(ceili(TAU*wide/.009),10,44)
    fresh(.05)
    if maxf(wide,absf(profile[-1].y-profile[0].y)*.5)>SMALL:
        var rings: Array[PackedVector3Array] = []
        var round_ := clampi(ceili(steps/3.0),6,14)
        for p: Vector2 in profile:
            var ring := PackedVector3Array()
            for k in round_: ring.append(Vector3(cos(TAU*k/round_)*p.x*thin,p.y,sin(TAU*k/round_)*p.x*thin))
            rings.append(ring)
        cast_rings(rings,false)
    var line := [] # Distance, height, normal, wear.
    for i in profile.size():
        var p: Vector2 = profile[i]
        var d1: Vector2 = (p-profile[i-1]).normalized() if i>0 else Vector2.ZERO
        var d2: Vector2 = (profile[i+1]-p).normalized() if i<profile.size()-1 else Vector2.ZERO
        var n1 := Vector2(d1.y,-d1.x)
        var n2 := Vector2(d2.y,-d2.x)
        if i==0: line.append([p,n2,0.0]); continue
        if i==profile.size()-1: line.append([p,n1,0.0]); continue
        if n1.dot(n2)>.90: line.append([p,(n1+n2).normalized(),0.0]); continue
        var l1: float = p.distance_to(profile[i-1])
        var l2: float = p.distance_to(profile[i+1])
        var b := minf(bevel,minf(l1,l2)*.4)
        var worn := 1.0 if d1.cross(d2)>0.0 else 0.0
        if l1>RIM*3.0: line.append([p-d1*(b+RIM*.7),n1,0.0])
        line.append([p-d1*b,n1,worn])
        line.append([p+d2*b,n2,worn])
        if l2>RIM*3.0: line.append([p+d2*(b+RIM*.7),n2,0.0])
    var first := points.size()
    var gone := 0.0
    for i in line.size():
        var p: Vector2 = line[i][0]
        if i>0: gone += p.distance_to(line[i-1][0])
        for s in steps+1:
            var turn := TAU*s/steps
            var out := Vector3(cos(turn),0,sin(turn))
            var n: Vector2 = line[i][1]
            var normal := out*n.x+Vector3.UP*n.y
            if turned_wood: add(out*p.x+Vector3.UP*p.y,normal,origin+Vector2(gone,turn*wide),line[i][2])
            else: add(out*p.x+Vector3.UP*p.y,normal,origin+Vector2(turn*wide,gone),line[i][2])
    grid(first,line.size(),steps+1)

## A pipe or a wire through these places, bent with the radius `bend`.
func tube(path: Array,r: float,bend := .03,steps := 10,ends := true) -> void:
    fresh(.05)
    var spots := PackedVector3Array([path[0]])
    for i in range(1,path.size()-1):
        var p: Vector3 = path[i]
        var d1: Vector3 = (p-path[i-1]).normalized()
        var d2: Vector3 = (path[i+1]-p).normalized()
        var angle := d1.angle_to(d2)
        if angle<.02: continue
        var t := minf(bend*tan(angle*.5),minf(p.distance_to(path[i-1]),p.distance_to(path[i+1]))*.49)
        var n := maxi(2,ceili(angle/.3))
        for k in n+1:
            var s := float(k)/n
            spots.append((p-d1*t).lerp(p,s).lerp(p.lerp(p+d2*t,s),s))
    spots.append(path[-1])
    if r>.004:
        var rings: Array[PackedVector3Array] = []
        for i in spots.size():
            var d := (spots[mini(i+1,spots.size()-1)]-spots[maxi(i-1,0)]).normalized()
            var a := d.cross(Vector3.UP if absf(d.y)<.9 else Vector3.RIGHT).normalized()*r*ROUND
            if i>0 and a.dot(rings[-1][0]-spots[i-1])<0.0: a = -a
            var b := d.cross(a)
            rings.append(PackedVector3Array([spots[i]+a,spots[i]+b,spots[i]-a,spots[i]-b]))
        cast_rings(rings,false)
    var dense := PackedVector3Array()
    for i in spots.size()-1:
        var n := maxi(1,ceili(spots[i].distance_to(spots[i+1])/.14))
        for k in n: dense.append(spots[i].lerp(spots[i+1],float(k)/n))
    dense.append(spots[-1])
    var first := points.size()
    var side := Vector3.ZERO
    var gone := 0.0
    var last := dense.size()-1
    for i in dense.size():
        var d := (dense[mini(i+1,last)]-dense[maxi(i-1,0)]).normalized()
        if i==0: side = d.cross(Vector3.UP if absf(d.y)<.9 else Vector3.RIGHT).normalized()
        side = (side-d*side.dot(d)).normalized()
        var up := d.cross(side)
        if i>0: gone += dense[i].distance_to(dense[i-1])
        for s in steps+1:
            var turn := TAU*s/steps
            var n := side*cos(turn)+up*sin(turn)
            add(dense[i]+n*r,n,origin+Vector2(gone,turn*r),.25)
    grid(first,dense.size(),steps+1)
    if not ends: return
    for tip: int in [0,last]:
        var d := (dense[1]-dense[0]).normalized()*-1.0 if tip==0 else (dense[last]-dense[last-1]).normalized()
        var ring := first+tip*(steps+1)
        var start := points.size()
        for s in steps+1:
            points.append(points[ring+s]); normals.append((at.basis*d).normalized())
            uvs.append(uvs[ring+s]); uvs2.append(uvs2[ring+s]); colors.append(colors[ring+s]); edges.append(.5*wear)
        for s in range(1,steps-1): face(start,start+s,start+s+1)

## A round rod around the Y axis, `long` metres of it on either side of the origin.
func rod(r: float,long: float,steps := 12) -> void:
    var profile := [Vector2(0,-long),Vector2(r,-long)]
    var n := ceili(long/.25)
    for i in range(1,n): profile.append(Vector2(r,-long+2.0*long*i/n))
    profile.append_array([Vector2(r,long),Vector2(0,long)])
    lathe(profile,r*.14,steps,false,ROUND)

## A bar bent into a circle around the Y axis.
func ring(r: float,thick: float,around := 44,steps := 10) -> void:
    fresh(.05)
    var rings: Array[PackedVector3Array] = []
    for i in 13:
        var out := Vector3(cos(TAU*i/12.0),0,sin(TAU*i/12.0))
        rings.append(PackedVector3Array([out*(r+thick*.3),out*(r-thick*.2)+Vector3.UP*thick*.4,out*(r-thick*.2)-Vector3.UP*thick*.4]))
    cast_rings(rings,false)
    var first := points.size()
    for i in around+1:
        var turn := TAU*i/around
        var out := Vector3(cos(turn),0,sin(turn))
        for k in steps+1:
            var b := TAU*k/steps
            var n := out*cos(b)+Vector3.UP*sin(b)
            add(out*r+n*thick,n,origin+Vector2(turn*r,b*thick),.2)
    grid(first,around+1,steps+1)

## A flat bar that runs through these places, each of them [place, width], `thick` high, with its edges rounded.
func bar(path: Array,thick: float,r := .0015) -> void:
    fresh(.05)
    var rings: Array[PackedVector3Array] = []
    var rows := [] # For every place its corners around the section.
    var first := points.size()
    var gone := 0.0
    for i in path.size():
        var p: Vector3 = path[i][0]
        var before: Vector3 = path[maxi(i-1,0)][0]
        var after: Vector3 = path[mini(i+1,path.size()-1)][0]
        if i>0: gone += p.distance_to(before)
        var d := (after-before).normalized()
        var across := d.cross(Vector3.UP).normalized()
        var up := across.cross(d).normalized()
        var w: float = path[i][1]*.5
        var h := thick*.5
        var ring := []
        for corner: Array in [[1.0,1.0],[-1.0,1.0],[-1.0,-1.0],[1.0,-1.0]]:
            var sx: float = corner[0]
            var sy: float = corner[1]
            var flat_first: bool = sx*sy<0.0
            var a := [across*sx*w+up*sy*(h-r),across*sx]
            var b := [across*sx*(w-r)+up*sy*h,up*sy]
            ring.append_array([b,a] if flat_first else [a,b])
        rings.append(PackedVector3Array([p+(across*w+up*h)*.8,p+(up*h-across*w)*.8,p-(across*w+up*h)*.8,p+(across*w-up*h)*.8]))
        ring.append(ring[0])
        for spot: Array in ring: add(p+spot[0],spot[1],origin+Vector2(gone,(spot[0] as Vector3).dot(across)),.8)
        rows.append(ring.size())
    grid(first,rows.size(),rows[0])
    cast_rings(rings)
    for tip: int in [0,rows.size()-1]:
        var ring: int = first+tip*int(rows[0])
        var out: Vector3 = ((path[0][0] as Vector3)-(path[1][0] as Vector3) if tip==0 else (path[-1][0] as Vector3)-(path[-2][0] as Vector3)).normalized()
        var start := points.size()
        for s: int in rows[0]:
            points.append(points[ring+s]); normals.append((at.basis*out).normalized())
            uvs.append(uvs[ring+s]); uvs2.append(uvs2[ring+s]); colors.append(colors[ring+s]); edges.append(.8*wear)
        for s in range(1,int(rows[0])-2): face(start,start+s,start+s+1)

## A piece of cab_print.png, lying face up: its right is +X, its top is -Z. `bulge` lets a sheet of paper curl.
func picture(name: String,w: float,h: float,y := 0.0,bulge := 0.0) -> void:
    fresh(.05)
    var box_: Array = prints[name]
    var first := points.size()
    var columns := 7 if bulge!=0.0 else 3
    var rows := 5
    for r in rows:
        for c in columns:
            var u := float(c)/(columns-1)
            var v := float(r)/(rows-1)
            var lift := bulge*(pow(absf(u-.5)*2.0,2.0)*.6+pow(v,3.0))
            var n := Vector3(-bulge*(u-.5)*4.8/w,1,-bulge*3.0*v*v/h).normalized()
            add(Vector3((u-.5)*w,y+lift,(v-.5)*h),n,Vector2(box_[0]+u*box_[2],box_[1]+v*box_[3]))
    grid(first,rows,columns)

## A round piece of it, or the ring between two distances from the middle. Over a DIAL lies domed glass: there
## the corners know how far from the middle they are, and the normals are those of the dome.
func disc(name: String,r: float,y := 0.0,hole := 0.0,steps := 40) -> void:
    fresh(.05)
    var box_: Array = prints[name]
    var first := points.size()
    for k in 4:
        var far := lerpf(hole,r,k/3.0)
        for s in steps+1:
            var out := Vector2.from_angle(TAU*s/steps)*far
            var edge := far/r if kind==DIAL else 0.0
            add(Vector3(out.x,y,out.y),(Vector3.UP+Vector3(out.x,0,out.y)/r*(.10+.34*edge)*signf(edge)).normalized(),Vector2(box_[0]+(.5+out.x/r*.5)*box_[2],box_[1]+(.5+out.y/r*.5)*box_[3]),edge)
    grid(first,4,steps+1)

func nut(r: float,h: float) -> void:
    var outline := []
    var corners := PackedVector2Array()
    for i in 6: corners.append(Vector2.from_angle(TAU*i/6.0)*r)
    outline = rounded(corners,0.0)
    slab(outline,h,minf(.0012,h*.3))

## A hexagon head on a washer, as it holds down machines.
func bolt(r := .008) -> void:
    lathe([Vector2(r*1.35,0),Vector2(r*1.35,r*.2),Vector2(r*.9,r*.2)],.0004,12)
    var keep := at
    at = at*Transform3D(Basis(Vector3.UP,dice.randf()*TAU),Vector3(0,r*.2,0))
    nut(r,r*.75)
    at = keep

## A round-headed screw with its slot turned any way.
func screw(r := .005) -> void:
    lathe([Vector2(r,0),Vector2(r*.94,r*.25),Vector2(r*.60,r*.47),Vector2(0,r*.54)],.0002,10 if r>.0035 else 7)
    var keep := [at,kind,tint,rub,wear]
    at = at*Transform3D(Basis(Vector3.UP,dice.randf()*PI),Vector3(0,r*.44,0))
    use(IRON,Color(.35,.3,.25),0.0,0.0)
    fresh(.05)
    var first := points.size()
    for x: float in [-.78,0.0,.78]:
        for z: float in [-.11,.11]: add(Vector3(x*r,r*(.125-.16*x*x),z*r),Vector3.UP,origin)
    grid(first,3,2)
    at = keep[0]; kind = keep[1]; tint = keep[2]; rub = keep[3]; wear = keep[4]

## A soft surface: `spots` rows of places; normals come from the shape itself. `uv_size`: metres across and down.
## Its shadow is that of fewer places, so far inside that no fold reaches there.
func cloth(spots: Array,uv_size: Vector2,both_sides := false) -> void:
    fresh(.05)
    var rows := spots.size()
    var columns: int = spots[0].size()
    if rows>8:
        var few := PackedVector3Array()
        for r: int in range(0,rows,5):
            for c: int in range(0,columns,5):
                var right: Vector3 = spots[r][mini(c+5,columns-1)]-spots[r][maxi(c-5,0)]
                var down: Vector3 = spots[mini(r+5,rows-1)][c]-spots[maxi(r-5,0)][c]
                few.append(at*((spots[r][c] as Vector3)-right.cross(down).normalized()*.016))
        var wide := (columns-1)/5+1
        for i in few.size()-wide:
            if i%wide<wide-1: casts.append_array([few[i],few[i+wide+1],few[i+1],few[i],few[i+wide],few[i+wide+1]])
    for side: float in ([1.0,-1.0] if both_sides else [1.0]):
        var first := points.size()
        for r in rows:
            for c in columns:
                var p: Vector3 = spots[r][c]
                var right: Vector3 = spots[r][mini(c+1,columns-1)]-spots[r][maxi(c-1,0)]
                var down: Vector3 = spots[mini(r+1,rows-1)][c]-spots[maxi(r-1,0)][c]
                var n := right.cross(down).normalized()*side
                add(p-n*(.0015 if side<0.0 else 0.0),n,origin+Vector2(uv_size.x*c/(columns-1),uv_size.y*r/(rows-1)),0.0)
        grid(first,rows,columns)

## A piece of another model as it is, rails and letters for instance. Brushed or grown along its longest side.
func adopt(arrays: Array,place: Transform3D) -> void:
    fresh()
    at = Transform3D.IDENTITY
    var first := points.size()
    var spots: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var tilt := place.basis.inverse().transposed()
    var box_ := AABB(spots[0],Vector3.ZERO)
    for p in spots: box_ = box_.expand(p)
    var scaling := place.basis.get_scale()
    var long := (box_.size*scaling).max_axis_index()
    for i in spots.size():
        var q := (spots[i]-box_.get_center())*scaling
        var round_ := Vector2(q[(long+1)%3],q[(long+2)%3])
        add(place*spots[i],tilt*(arrays[Mesh.ARRAY_NORMAL][i] as Vector3),origin+Vector2(q[long],absf(round_.angle())*round_.length()))
    var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    for i in range(0,order.size(),3): face(first+order[i],first+order[i+1],first+order[i+2])
    for i in order: casts.append(place*spots[i])

## Shade in corners and light from the windows, found by looking around from every corner of the mesh.
## `others`: triangles of things around, three corners each. Light leaves through any place where nothing is in the way.
func bake(others: PackedVector3Array,rays: int,with_own := true) -> void:
    var faces := others.duplicate()
    if with_own:
        for i in indices: faces.append(points[i])
    var world := TriangleMesh.new()
    world.create_from_faces(faces)
    var ways := PackedVector3Array()
    for i in rays: # Evenly over what a surface sees, more straight ahead than to the sides.
        var turn := i*2.39996
        var far := sqrt((i+.5)/rays)
        ways.append(Vector3(cos(turn)*far,sin(turn)*far,sqrt(1.0-far*far)))
    # Many corners share one place and one direction: each of those is looked at once, by several threads.
    var known := {}
    var first := PackedInt32Array()
    var which := PackedInt32Array()
    for i in points.size():
        var p := Vector3i((points[i]*2000.0).round())+Vector3i(4096,0,16384)
        var n := Vector3i((normals[i]*20.0).round())+Vector3i(20,20,20)
        var key := ((((p.x<<13|p.y)<<15|p.z)<<6|n.x)<<6|n.y)<<6|n.z
        var id: int = known.get_or_add(key,known.size())
        if id==first.size(): first.append(i)
        which.append(id)
    const SHARE := 400
    var found := []
    found.resize(ceili(first.size()/float(SHARE)))
    var lock := Mutex.new()
    var look := func(part: int) -> void:
        var out := PackedVector2Array()
        for k in range(part*SHARE,mini((part+1)*SHARE,first.size())): out.append(look_around(world,points[first[k]],normals[first[k]],ways))
        lock.lock()
        found[part] = out
        lock.unlock()
    WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(look,found.size(),-1,true))
    shade.resize(points.size())
    sky.resize(points.size())
    for i in points.size():
        var seen: Vector2 = found[which[i]/SHARE][which[i]%SHARE]
        shade[i] = seen.x
        sky[i] = seen.y

## How shut in a place is, and how much daylight reaches it.
static func look_around(world: TriangleMesh,p: Vector3,n: Vector3,ways: PackedVector3Array) -> Vector2:
    var from := p+n*.002
    var side := n.cross(Vector3.UP if absf(n.y)<.9 else Vector3.RIGHT).normalized()
    var frame := Basis(side,n.cross(side),n)
    var near := 0.0
    var open := 0.0
    for way in ways:
        var to := frame*way
        var hit := world.intersect_ray(from,to)
        if hit.is_empty(): open += lerpf(.42,1.0,smoothstep(.02,.35,to.y))
        else:
            var gap := maxf(0.0,1.0-from.distance_to(hit.position)/.22)
            near += gap*gap
    # The eye gets used to a dim room: a little daylight already does a lot.
    return Vector2(clampf(near/ways.size()*1.25,0.0,1.0),1.0-exp(-3.2*open/ways.size()))

## `coarser`: with simpler versions for when it is far away.
## `side`: -1 for only what lies behind SEAT as a whole, 1 for the rest, 0 for all.
func mesh(material: Material,coarser := false,side := 0) -> ArrayMesh:
    # Shade, daylight and wear travel as one number of three bytes: of a custom array of bytes the Compatibility renderer
    # of Godot 4.7 hands only the first one to the shader. The other number is the kind and, after the point, the polish.
    var marks := PackedVector2Array()
    for i in points.size():
        var three := Vector3(shade[i] if i<shade.size() else 0.0,sky[i] if i<sky.size() else .5,edges[i]).clampf(0.0,1.0)
        marks.append(Vector2(uvs2[i].x+uvs2[i].y*.9,roundf(three.x*255.0)*65536.0+roundf(three.y*255.0)*256.0+roundf(three.z*255.0)))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = points
    arrays[Mesh.ARRAY_NORMAL] = normals
    arrays[Mesh.ARRAY_COLOR] = colors
    arrays[Mesh.ARRAY_TEX_UV] = uvs
    arrays[Mesh.ARRAY_TEX_UV2] = marks
    arrays[Mesh.ARRAY_INDEX] = indices
    var out := ImporterMesh.new()
    out.add_surface(Mesh.PRIMITIVE_TRIANGLES,half(arrays,side) if side else arrays,[],{},material)
    if coarser: out.generate_lods(60.0,25.0,[])
    var made := out.get_mesh()
    made.shadow_mesh = shadow(out,side)
    return made

## The triangles on one side of SEAT, with only the corners that they need.
static func half(arrays: Array,side: int) -> Array:
    var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
    var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var known := {}
    var left := PackedInt32Array()
    var kept := PackedInt32Array()
    for i in range(0,order.size(),3):
        if not on_side(points[order[i]],points[order[i+1]],points[order[i+2]],side): continue
        for k in 3:
            var id: int = known.get_or_add(order[i+k],known.size())
            if id==kept.size(): kept.append(order[i+k])
            left.append(id)
    var out := arrays.duplicate()
    out[Mesh.ARRAY_INDEX] = left
    for what in Mesh.ARRAY_INDEX:
        if arrays[what]==null: continue
        var each: int = arrays[what].size()/points.size() # A tangent takes four numbers.
        var list: Variant = arrays[what].duplicate()
        list.resize(kept.size()*each)
        for i in kept.size():
            for k in each: list[i*each+k] = arrays[what][kept[i]*each+k]
        out[what] = list
    return out

static func on_side(a: Vector3,b: Vector3,c: Vector3,side: int) -> bool:
    return (maxf(a.z,maxf(b.z,c.z))>SEAT)==(side>0)

## What the depth and shadow passes draw instead: bare places without any detail. All of it lies a little inside the
## real shapes: outside them it would punch holes into the picture. For a mesh that is far away the renderer takes the
## LOD of this one but the number of corners from the full one, so here stand the LODs of the full mesh itself.
func shadow(full: ImporterMesh,side := 0) -> ArrayMesh:
    if casts.is_empty(): return null
    var places := {}
    var order := PackedInt32Array()
    for i in range(0,casts.size(),3):
        if side and not on_side(casts[i],casts[i+1],casts[i+2],side): continue
        for k in 3: order.append(places.get_or_add(casts[i+k].snapped(Vector3.ONE*.0001),places.size()))
    var corners: PackedVector3Array = full.get_surface_arrays(0)[Mesh.ARRAY_VERTEX]
    var lods: Array[PackedInt32Array] = []
    for i in full.get_surface_lod_count(0):
        lods.append(PackedInt32Array())
        for k in full.get_surface_lod_indices(0,i): lods[i].append(places.get_or_add(corners[k],places.size()))
    var arrays := []
    arrays.resize(Mesh.ARRAY_MAX)
    arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(places.keys())
    arrays[Mesh.ARRAY_INDEX] = order
    var out := ArrayMesh.new()
    out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
    # add_surface_from_arrays() refuses a LOD with more corners than the whole has, so they go in as a file holds them.
    var stored: Array = out.get("_surfaces")
    stored[0].lods = []
    for i in lods.size():
        var bytes := lods[i].to_byte_array()
        if places.size()<=65536: # Then a corner takes two bytes.
            bytes.resize(lods[i].size()*2)
            for k in lods[i].size(): bytes.encode_u16(k*2,lods[i][k])
        stored[0].lods.append_array([full.get_surface_lod_size(0,i),bytes])
    out.set("_surfaces",stored)
    return out
