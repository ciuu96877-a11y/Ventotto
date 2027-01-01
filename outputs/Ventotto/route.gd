extends Node3D

const Mirror := preload("res://mirror.gd")
const STEP := 2.0
const StreetKit = preload("res://street_kit.gd")
const StreetTree = preload("res://street_tree.gd")
const SECTION := 85.0 # Whatever stands within this length of the route is drawn together.
const LENGTH := 12200.0
const START := -100.0
const END := 12370.0
const STOPS := [0.0, 1400.0, 2770.0, 4100.0, 5680.0, 7240.0, 8950.0, 10580.0, 12200.0]
const NAMES := ["Погулянка","Левицького","Личаківський цвинтар","площа Митна","площа Ринок","Дорошенка","Львівська політехніка","площа Кропивницького","Залізничний вокзал"]
const SPEEDS := [35, 48, 50, 32, 45, 52, 48, 53, 35]
# Each entry is curve center, half-length, heading change, and base speed in km/h.
const CURVES := [
    Vector4(310,19.2000,.64,25), Vector4(1040,24.3000,-.72,24),
    Vector4(1700,25.5000,.68,27), Vector4(2400,19.9500,-.70,24),
    Vector4(3120,22.3200,-.62,26), Vector4(3740,18.3600,.72,23),
    Vector4(4490,32.5875,.79,28), Vector4(5240,21.9000,-.73,24),
    Vector4(6060,18.3750,-.70,23), Vector4(6790,25.5600,.71,27),
    Vector4(7550,19.5000,.65,25), Vector4(8130,23.2200,-.72,24), Vector4(8660,15.3600,-.64,23),
    Vector4(9360,27.7500,.74,26), Vector4(10170,17.5500,-.65,24),
    Vector4(10960,25.9200,.72,26), Vector4(11570,18.2400,.64,24), Vector4(11900,19.5000,-.65,24)
]
const JUNCTIONS := [1550.,3440.,4780.,7710.,9700.,11280.]
const STONE := Color("#948a7c")
const STEEL := Color("#737a7c")
const DARK := Color("#3f4442")
const ROAD := Color("#505252")
const KERB := Color("#968f83")
const RAILBED := Color("#6a6761")

@export_storage var collision_boxes: Array[Transform3D] = []
@export_storage var coords := PackedVector3Array()
var batches := {} # "mesh|section" -> [transforms, colours, custom data], waiting for flush().
var rng := RandomNumberGenerator.new()
var shutters := 0 # Their colour on the house that is being built: one of SHUTTERS in street_kit.gdshader.
@export_storage var weather_environment: Environment
@export_storage var daylight: DirectionalLight3D
@export_storage var crossing_cars: Array[Node3D] = []
@export_storage var crossing_lenses: Array[StandardMaterial3D] = []
@export_storage var ground: ShaderMaterial # Of the boxes that make the ground. Only this one holds the mirror's pictures: a mirror may not look into itself.

func heading(s: float) -> float:
    var angle := 0.0
    for c in CURVES:
        if s<c.x-c.y: break
        angle += c.z*smoothstep(c.x-c.y,c.x+c.y,s)
    return angle

func curvature(s: float) -> float:
    var value := 0.0
    for c in CURVES:
        var u: float = (s - c.x + c.y) / (2.0 * c.y)
        if u > 0.0 and u < 1.0: value += c.z * 6.0 * u * (1.0 - u) / (2.0 * c.y)
    return value

func project_distance(point: Vector3, guess: float) -> float:
    var s := guess
    for i in 4:
        var tangent := Vector3(sin(heading(s)), 0, cos(heading(s)))
        s += clampf((point - position_at(0,0,s)).dot(tangent), -20.0, 20.0)
    return clampf(s, START, END - STEP)

func turn_at(s: float,lookahead := 0.) -> int:
    for i in CURVES.size():
        var c: Vector4 = CURVES[i]
        if s>=c.x-c.y*.66-lookahead and s<=c.x+c.y*.66:
            return i
    return -1

## How dark it is, 0..1, when the rain is this strong: lamps, windows and the saloon light up with it.
static func dusk(wet: float) -> float:
    return smoothstep(.10,.80,wet)

## 0 is a clear day with crisp shadows, 1 a downpour under a low dark sky.
func apply_weather(wet: float) -> void:
    var dark := dusk(wet)
    (weather_environment.sky.sky_material as ShaderMaterial).set_shader_parameter("wet",dark)
    RenderingServer.global_shader_parameter_set("dusk",dark)
    weather_environment.fog_density = lerpf(.0026,.0065,wet)
    weather_environment.tonemap_exposure = lerpf(1.15,1.2,dark)
    weather_environment.fog_light_color = Color("#aebcc6").lerp(Color("#a4adb3"),dark)
    if daylight!=null:
        daylight.light_energy = lerpf(1.8,0.0,dark)
        # Behind the clouds it casts no shadows. It is never hidden: for a street without a sun every shader is built anew.
        daylight.shadow_caster_mask = 0xFFFFF if daylight.light_energy>.01 else 0

func position_at(x: float, y: float, s: float) -> Vector3:
    var u := clampf((s-START)/STEP,0,coords.size()-1.001)
    var a := floori(u)
    return coords[a].lerp(coords[a+1],u-a) + Vector3(x,y,0).rotated(Vector3.UP,heading(s))

func lamp_at(number: int,side: int) -> Vector3:
    return position_at(side*6.1,3.62,LAMPS.x+LAMPS.y*number)

func frame(s: float) -> Transform3D:
    return Transform3D(Basis(Vector3.UP,heading(s)),position_at(0,0,s))

func section(s: float) -> int:
    for i in STOPS.size():
        if s < STOPS[i] + 115.0:
            return i
    return STOPS.size()-1

func speed_limit(s: float) -> int:
    return SPEEDS[section(s)]

## What a box can be made of, as street.gdshader numbers it.
const STUFF := {"paint":0,"asphalt":1,"setts":2,"slabs":3,"plaster":4,"rail":5,"rustic":6,"kerb":7,"grass":8,"roof":9,"marking":10,"grate":11,"door":12}
const LAMPS := Vector2(-15.0,34.0) # Where the first street lamp stands and how far it is to the next, on both sides of the street.
const AROUND := 204.0 # The shaders count metres along the street modulo this: see STREET in street_light.gdshaderinc.

func place(x: float,y: float,s: float,dim: Vector3,color: Color,kind := "paint",yaw := 0.) -> void:
    var placed := Transform3D(Basis(Vector3.UP,heading(s)+yaw).scaled_local(dim),position_at(x,y,s))
    # The ground is drawn apart from what stands on it: a puddle mirrors only the latter.
    add("ground" if y+dim.y*.5<.33 else "box",s,placed,color,Color(STUFF[kind],x,fposmod(s,AROUND),0.))
    if (dim.y >= 4.0 and dim.x >= 3.0 and dim.z >= 3.0) or (dim.y >= 2.0 and dim.x < 0.2 and dim.z < 0.2) or (dim.y >= 0.2 and dim.y <= 0.35 and dim.z >= 6.0):
        collision_boxes.append(placed)

func add(mesh: String,s: float,placed: Transform3D,color: Color,custom: Color) -> void:
    var key := "%s|%d" % [mesh,floori(s/SECTION)]
    if not batches.has(key): batches[key] = [[],[],[]]
    batches[key][0].append(placed)
    batches[key][1].append(color)
    batches[key][2].append(custom)

## One node for every mesh and section, in the middle of its instances.
func flush() -> void:
    var kit := StreetKit.new()
    var pieces: Dictionary = kit.meshes
    ground = street_material()
    var plain := {"tree":StreetTree.new().build(kit.material),"ground":cube(ground),"box":cube(street_material()),"halo":halo()}
    for key: String in batches:
        var name := key.get_slice("|",0)
        if not plain.has(name) and not pieces.has(name):
            push_error("Missing Blender street module " + name)
            continue
        var transforms: Array = batches[key][0]
        var middle := Vector3.ZERO
        for placed: Transform3D in transforms: middle += placed.origin/transforms.size()
        var batch := MultiMesh.new()
        batch.transform_format = MultiMesh.TRANSFORM_3D
        batch.use_colors = plain.has(name)
        batch.use_custom_data = true
        batch.mesh = plain.get(name,pieces.get(name))
        batch.instance_count = transforms.size()
        for i in transforms.size():
            batch.set_instance_transform(i,transforms[i].translated(-middle))
            if batch.use_colors: batch.set_instance_color(i,batches[key][1][i])
            batch.set_instance_custom_data(i,batches[key][2][i])
        var node := MultiMeshInstance3D.new()
        node.multimesh = batch
        node.position = middle
        if name=="ground": node.layers = Mirror.GROUND
        if name=="halo":
            node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            node.extra_cull_margin = 4.0
        var box := batch.mesh is BoxMesh
        node.visibility_range_end = 250. if box else 195.
        node.visibility_range_end_margin = 14. if box else 10.
        add_child(node)
    batches.clear()

func cube(material: Material) -> Mesh:
    var mesh := BoxMesh.new()
    mesh.material = material
    return mesh

func halo() -> Mesh:
    var mesh := QuadMesh.new()
    mesh.material = ShaderMaterial.new()
    (mesh.material as ShaderMaterial).shader = load("res://halo.gdshader")
    return mesh

func street_material() -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.shader = load("res://street.gdshader")
    material.set_shader_parameter("surfaces",load("res://assets/surfaces/street.jpg"))
    material.set_shader_parameter("reliefs",load("res://assets/surfaces/street_relief.png"))
    material.set_shader_parameter("grain",load("res://assets/surfaces/noise.png"))
    return material

func label_at(label: String,x: float,y: float,s: float,rotation_local: float,pixels: float,ink: Color) -> void:
    var node := Label3D.new()
    node.text = label
    node.font_size = 50
    node.pixel_size = pixels
    node.outline_size = 0
    node.modulate = ink
    node.double_sided = false
    node.visibility_range_end = 120. # The letters are smaller than a pixel by then.
    add_child(node)
    node.position = position_at(x,y,s)
    node.rotation.y = heading(s)+rotation_local

func detail(name: String,x: float,y: float,s: float,yaw: float) -> void:
    var piece := 1 if name in ["window","arch"] else 2 if name=="shop" else 3 if name in ["ratusha","station"] else 0
    add(name,s,Transform3D(Basis(Vector3.UP,heading(s)+yaw),position_at(x,y,s)),Color.WHITE,Color(x,fposmod(s,AROUND),yaw,piece+.1*shutters))

func setup() -> void:
    rng.seed = 1928
    coords.append(Vector3(0,0,START))
    for i in range(1,roundi((END-START)/STEP)+1):
        var a := heading(START+(i-.5)*STEP)
        coords.append(coords[-1]+Vector3(sin(a),0,cos(a))*STEP)
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var dome := ShaderMaterial.new()
    dome.shader = load("res://sky.gdshader")
    dome.set_shader_parameter("grain",load("res://assets/surfaces/noise.png"))
    env.sky = Sky.new()
    env.sky.sky_material = dome
    env.sky.radiance_size = Sky.RADIANCE_SIZE_128
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.tonemap_mode = Environment.TONE_MAPPER_AGX
    env.tonemap_agx_contrast = 1.36
    env.fog_enabled = true
    env.fog_aerial_perspective = .55
    env.fog_sky_affect = 0.0
    env.ssao_enabled = true
    env.ssao_radius = 1.4
    env.ssao_intensity = 2.6
    env.glow_enabled = true
    env.glow_hdr_threshold = .92
    env.glow_intensity = .5
    var world := WorldEnvironment.new()
    weather_environment = env
    world.environment = env
    add_child(world)
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-42,-27,0)
    light.light_color = Color("#ffe3bd")
    light.shadow_enabled = true
    light.directional_shadow_max_distance = 88
    daylight = light
    add_child(light)

    for s in range(-75,int(END)-17,6):
        place(0,-.26,s,Vector3(43,.36,6.45),STONE,"setts")
        var historic := s>STOPS[4]-220. and s<STOPS[4]+330.
        place(0,-.055,s,Vector3(12,.17,6.25),RAILBED if historic else ROAD,"setts" if historic else "asphalt")
        place(0,.025,s,Vector3(3.22,.024,6.15),RAILBED,"setts")
        for x in [-.755,.755]:
            place(x,.058,s,Vector3(.071,.028,6.13),STEEL,"rail")
            place(x+.087,.046,s,Vector3(.028,.013,6.13),Color("#252522"))
        for side in [-1,1]:
            place(side*7.23,.055,s,Vector3(2.56,.24,6.28),STONE,"slabs")
            place(side*5.98,.07,s,Vector3(.22,.22,6.23),KERB,"kerb")
            if s%12==3:
                place(side*4.92,.037,s,Vector3(.085,.013,2.85),Color("#b3aa96"),"marking")
            if s%24==21:
                place(side*5.5,.04,s,Vector3(.24,.015,.38),Color("#343936"),"grate")
        place(0,4.43,s,Vector3(.023,.024,6.19),Color("#465151"))

    for s in range(-36,int(END)-44,19):
        var district := section(s)
        var is_square := absf(s-STOPS[4])<47. or absf(s-STOPS[8])<53.
        for side in [-1,1]:
            if is_square and side==1:
                place(14.3,.062,s,Vector3(15.8,.16,19.2),Color("#ada192"),"setts")
                if absf(s-STOPS[4])>22. and absf(s-STOPS[8])>23.: street_tree(10.4,s+1.9)
            elif (s<180. or district in [2,6] and posmod(s,570)<210) and side==1:
                place(15.7,-.058,s,Vector3(17.,.14,19.3),Color("#7e8565"),"grass")
                street_tree(9.9,s+2.8)
                street_tree(14.1,s+7.0)
                street_tree(18.3,s-3.8)
            elif junction_near(s,13.)<0 and s%95!=2:
                building(side,s,district)
            else:
                for line in range(7):
                    place(side*5.02,.041,s-3.9+line*.7,Vector3(1.80,.01,.30),Color("#d1c7b1"),"marking")
                street_tree(side*7.1,s-3)
    shutters = 0
    for i in [4,8]:
        var plaza_center: float = STOPS[i]+5.0
        for j in [-2,-1,0,1,2]:
            var z := plaza_center+float(j)*17.0
            place(23.8,.036,z,Vector3(15.5,.16,17.5),Color("#a59985"),"setts")
            var h := 9.6+float((j+3)%3)*1.5
            var col: Color = [Color("#b6a187"),Color("#bca88f"),Color("#9d8171")][(j+3)%3]
            place(29.2,h*.5,z,Vector3(6.3,h,16.7),col,"plaster")
            place(29.2,h+.12,z,Vector3(6.7,.30,17.0),Color("#715951"),"roof")
            for k in [-2,-1,0,1,2]:
                for y in [3.75,6.35,8.70]:
                    if y+1.12<h: detail("arch" if y==3.75 else "window",26.02,y,z+k*2.8,-PI/2)
    detail("ratusha",14.65,.142,STOPS[4]+5.,-PI/2)
    detail("station",14.85,.142,STOPS[8]+5.,-PI/2)
    for i in [0,4,8]:
        var label_name: String = ["ПОГУЛЯНКА","ПЛОЩА РИНОК","ЛЬВІВ · ВОКЗАЛ"][[0,4,8].find(i)]
        var z: float = STOPS[i]+10.6
        place(5.04,2.83,z,Vector3(3.13,.46,.13),Color("#314e64"))
        for side in [-1,1]: label_at(label_name,5.04,2.83,z+side*.074,0. if side==1 else PI,.0044,Color("#f0ead9"))
    for s in range(-20,int(END)-31,34):
        for side in [-1,1]:
            place(side*6.10,2.33,s,Vector3(.087,4.56,.085),DARK)
            detail("lamp",side*6.81,.175,s+5.0,PI if side==1 else 0.0)
            add("halo",s,Transform3D(Basis.IDENTITY,position_at(side*6.1,3.55,s+5.0)),Color.WHITE,Color())
        place(0,4.55,s,Vector3(12.3,.017,.020),DARK)
    for i in STOPS.size():
        platform(i)
    for i in JUNCTIONS.size():
        build_crossing(i)
    for c in CURVES:
        var z: float = c.x-c.y*.66-89.
        place(4.62,1.00,z,Vector3(.085,2.0,.087),DARK)
        place(4.62,2.02,z,Vector3(.75,.39,.096),Color("#d4ae65"))
        label_at("КРИВА",4.62,2.02,z-.056,PI,.0041,Color("#443322"))
    for i in [1770.,3530.,6410.,9530.]:
        for side in [-1,1]:
            for k in range(10):
                var z: float = i+k*3.6
                place(side*3.92,.57,z,Vector3(.10,1.08,.18),Color("#8d552e"))
                place(side*3.91,.72,z,Vector3(.14,.11,2.95),Color("#bf8e48"))

    flush()
    update_crossings(0.,0.)

func junction_near(s: float,radius: float) -> int:
    for i in JUNCTIONS.size():
        if absf(JUNCTIONS[i]-s)<=radius: return i
    return -1

func junction_phase(index: int,time: float) -> float:
    return fposmod(time+index*4.3,23.)

func crossing_red(index: int,time: float) -> bool:
    return junction_phase(index,time)<10.5

func traffic_box(parent: Node3D,pos: Vector3,dim: Vector3,m: Material) -> void:
    var n := MeshInstance3D.new()
    var block := BoxMesh.new()
    block.size = dim
    block.material = m
    n.mesh = block
    parent.add_child(n)
    n.position = pos

func traffic_material(color: Color) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = color
    m.roughness = .5
    return m

func build_crossing(i: int) -> void:
    var s: float = JUNCTIONS[i]
    place(0,-.062,s,Vector3(38.,.16,8.1),ROAD,"asphalt")
    for lane in [-1,1]:
        for j in range(10):
            place(-5.2+j*1.15,.037,s+lane*5.0,Vector3(.55,.012,1.78),Color("#d3c7ae"),"marking")
    place(4.4,1.5,s-8.,Vector3(.115,3,.115),DARK)
    place(4.4,3.14,s-8.,Vector3(.39,.47,.25),DARK)
    var signal_light := Node3D.new()
    add_child(signal_light)
    signal_light.transform = frame(s-8.)
    var lens := traffic_material(Color("#ef6f56"))
    lens.emission_enabled = true
    lens.emission_energy_multiplier = 1.4
    crossing_lenses.append(lens)
    traffic_box(signal_light,Vector3(4.4,3.14,-.136),Vector3(.21,.26,.038),lens)
    var car := Node3D.new()
    add_child(car)
    crossing_cars.append(car)
    var paint := traffic_material([Color("#594745"),Color("#324d5a"),Color("#a18d63")][i%3])
    var rubber := traffic_material(Color("#262a2d"))
    traffic_box(car,Vector3(0,.55,0),Vector3(1.65,.55,3.48),paint)
    traffic_box(car,Vector3(0,.95,-.23),Vector3(1.37,.43,1.90),traffic_material(Color("#47545c")))
    traffic_box(car,Vector3(0,1.18,-.23),Vector3(1.39,.09,1.88),paint)
    for x in [-.79,.79]:
        for z in [-1.04,1.04]:
            traffic_box(car,Vector3(x,.31,z),Vector3(.21,.52,.54),rubber)
    for x in [-.50,.50]:
        traffic_box(car,Vector3(x,.67,1.746),Vector3(.29,.14,.037),traffic_material(Color("#f2ddb7")))
    car.hide()

## A saved copy of the city (the browser version) comes back without its links to the sun
## and the crossing cars. Find them again among the children.
func relink() -> void:
    if daylight==null:
        for child in get_children():
            if child is DirectionalLight3D: daylight = child
    var linked := crossing_cars.size()==JUNCTIONS.size()
    for car in crossing_cars:
        if car==null: linked = false
    if linked: return
    crossing_cars.clear()
    for child in get_children():
        # A car is a bare group of nine boxes; the signal head next to it has only one.
        if child.get_class()=="Node3D" and child.get_child_count()>=5: crossing_cars.append(child)

func update_crossings(time: float,tram: float) -> void:
    if crossing_cars.size()<JUNCTIONS.size() or crossing_lenses.size()<JUNCTIONS.size(): return
    for i in JUNCTIONS.size():
        var s: float = JUNCTIONS[i]
        var phase := junction_phase(i,time)
        var red := crossing_red(i,time)
        var color := Color("#ef624c") if red else Color("#6fca7a")
        var lens := crossing_lenses[i]
        lens.albedo_color = color
        lens.emission = color
        var car := crossing_cars[i]
        car.visible = absf(s-tram)<175. and phase>.7 and phase<9.6
        if car.visible:
            var direction := 1. if i%2==0 else -1.
            car.position = position_at(direction*lerpf(-20.,20.,(phase-.7)/8.9),.035,s)
            car.rotation.y = heading(s)+direction*PI/2

func building(side: int,s: float,district: int) -> void:
    var row := floori(s/19)
    var scheme := [Color("#ba9c83"),Color("#b7a48c"),Color("#9e7867"),Color("#aaa591"),Color("#b7a792"),Color("#ac9181"),Color("#af9b86"),Color("#9c8575"),Color("#b5a69a")]
    var col: Color = scheme[(row+district+2)%scheme.size()]
    shutters = posmod(row*3+side*2+district,5)
    var height := rng.randf_range(8.2,16.6)
    var length := rng.randf_range(14.6,18.2)
    var face := 8.63+float(district%3)*.24
    var roof := Color("#69514a") if row%3!=0 else Color("#5c5c53")
    place(side*(face+3.8),height*.5,s,Vector3(7.6,height,length),col,"plaster")
    place(side*(face+3.8),height+.11,s,Vector3(7.92,.30,length+.27),roof,"roof")
    place(side*(face+3.9),height+.43,s,Vector3(7.3,.44,length-.6),roof.lightened(.075),"roof")
    place(side*(face-.03),2.99,s,Vector3(.29,.20,length),col.lightened(.21),"plaster")
    place(side*(face-.07),1.32,s,Vector3(.16,2.63,length),col.darkened(.15),"rustic")
    var bays := 4 if length<16.1 else 5
    var levels := clampi(floori((height-3.0)/2.7),2,5)
    for k in bays:
        var z := s+(float(k)-(bays-1)*.5)*2.68
        if row%3!=0 and k%2==0:
            detail("shop",side*(face-.02),.17,z,-side*PI/2)
        else:
            place(side*(face-.14),1.39,z,Vector3(.125,2.14,1.64),Color("#61564a"),"door")
            place(side*(face-.23),1.46,z,Vector3(.034,1.75,1.28),Color("#62523d"),"door")
        for floor_number in levels:
            var y := 4.07+floor_number*2.44
            if y+1.24>=height: continue
            detail("arch" if floor_number==0 or (row+district)%3==0 else "window",side*(face-.017),y,z,-side*PI/2)
            if k%2==1 and floor_number==0 and row%3==0:
                place(side*(face-.45),y-.88,z,Vector3(.93,.13,1.63),STONE)
                place(side*(face-.88),y-.48,z,Vector3(.048,.62,1.57),DARK)
                for j in range(5):
                    place(side*(face-.88),y-.48,z-.63+j*.31,Vector3(.061,.59,.031),Color("#64574b"))
    if row%4==0 and s>0:
        var shop: String = ["КАВ’ЯРНЯ","ПЕКАРНЯ","КНИГАРНЯ","КВІТИ","АПТЕКА"][district%5]
        label_at(shop,side*(face-.27),2.76,s,-side*PI/2,.0036,Color("#edddbb"))

func street_tree(x: float,s: float) -> void:
    var luck := fposmod(sin(s*12.9898+x*78.233)*43758.5453,1.0)
    var paved := absf(x)<9.
    var tall := lerpf(.88,1.08,luck) if paved else lerpf(1.1,1.65,luck) # In the park they have had more room to grow.
    var wide := tall*lerpf(.92,1.12,fposmod(luck*7.3,1.0))
    var yaw := luck*TAU
    add("tree",s,Transform3D(Basis(Vector3.UP,heading(s)+yaw).scaled_local(Vector3(wide,tall,wide)),position_at(x,0,s)),Color(1,1,1).lerp(Color(1.07,1.0,.84),fposmod(luck*3.1,1.0)),Color(x,fposmod(s,AROUND),yaw,0.))
    if paved:
        place(x,.168,s,Vector3(1.25,.03,1.25),Color("#5a4c3c"),"grass")
        for side in [-1,1]:
            place(x+side*.66,.18,s,Vector3(.09,.05,1.41),KERB,"kerb")
            place(x,.18,s+side*.66,Vector3(1.23,.05,.09),KERB,"kerb")

func platform(i: int) -> void:
    var s: float = STOPS[i]
    place(2.99,.135,s+3.8,Vector3(3.51,.30,25.5),Color("#b0a58f"),"slabs")
    place(1.31,.295,s+3.8,Vector3(.12,.026,25.1),Color("#c3a46d"),"marking")
    detail("shelter",4.02,.286,s,PI/2)
    place(4.52,2.28,s+.2,Vector3(.090,.39,3.30),Color("#334440"))
    label_at(NAMES[i],4.46,2.28,s+.2,-PI/2,.0044,Color("#eee0bd"))
    label_at(NAMES[i],4.58,2.28,s+.2,PI/2,.0044,Color("#eee0bd"))
    place(-1.47,.57,s+6.7,Vector3(.07,1.16,.075),Color("#6d5b4b"))
    place(-1.46,1.19,s+6.7,Vector3(.26,.30,.065),Color("#d7c4a4"))
    label_at("F", -1.46,1.19,s+6.66,PI,.0037,Color("#422f26"))
    place(-3.50,1.45,s+64,Vector3(.095,2.95,.095),DARK)
    place(-3.50,2.96,s+64,Vector3(.30,.29,.09),Color("#c7bfa6"))
    label_at(str(SPEEDS[i]),-3.50,2.96,s+63.945,PI,.0035,Color("#262724"))



