@tool
extends RefCounted
## Builds the driver's cab while driver_cab.glb is being imported: an old tram's workplace out of the shapes of
## cab_shapes.gd. Everything that never moves becomes one mesh; levers, needles, clock hands and the gate are nodes of
## their own with the names cab.gd and radio.gd look for (CTRL_, NEEDLE_, CLOCK_, GATE). Of the Blender model only the
## wooden frames around the windshield are kept, as the places where new ones go.
## Godot does not notice when this file changes: delete .godot/imported/driver_cab.glb-* then.
##
## Places are given in the tram: x across, +x towards the front door, which is the driver's left; y up from the rails;
## z along, forwards. What the driver reads or touches is described from the seat instead: see desk() and panel().
const Shapes := preload("res://assets/import/cab_shapes.gd")
const MATERIAL := "res://cab.tres"

# Colours, in linear light.
const OAK := Color(1,1,1)
const PALE := Color(1.25,1.22,1.12) # Wood that has never been varnished dark.
const WALNUT := Color(.72,.60,.52)
const BLACK_IRON := Color(.046,.050,.048)
const GREEN_IRON := Color(.050,.084,.068)
const YELLOW_BRASS := Color(1,1,1)
const RED_BRASS := Color(1.0,.80,.62) # Bronze.
const COPPER := Color(1.0,.66,.50)
const BARE_STEEL := Color(1,1,1)
const BLACK := Color(.012,.012,.013)
const CHERRY := Color(.33,.020,.014)
const PORCELAIN := Color(.72,.68,.57)
const DARK_LEATHER := Color(.030,.040,.032)
const BROWN_LEATHER := Color(.125,.052,.022)
const IVORY := Color(.56,.47,.31)
const CREAM := Color(.92,.84,.67) # The paint of the walls.
const GREY := Color(.16,.18,.18)
const LINO := Color(.088,.064,.046)

const TABLE := 1.644 # Height of the table top.
const SHELF := 1.990 # Height of the shelf over the instruments: the radio and the souvenirs stand on it.
const TILT := .175 # The instrument panel leans back by this much.
const DIALS := {"speed":[.120,.103],"pressure":[-.151,.091],"amps":[-.367,.076]} # Where across and how wide.
const DIAL_Y := 1.786
const CLOCK_AT := [-.548,.064]
const GATE := Vector3(.645,0,4.83) # The hinge of the half-door between the cab and the saloon.
const RADIO := Transform3D(Basis(Vector3(-.91309,0,-.40776),Vector3.UP,Vector3(.40776,0,-.91309)),Vector3(-.44,1.9915,6.455)) # Turned towards the driver by .42.

var s: Shapes
var scene: Node3D
var material: Material

func build(owner_scene: Node3D) -> void:
    scene = owner_scene
    material = load(MATERIAL)
    var frames := old_frames()
    for child in scene.get_children(): child.free()
    s = sheet(1)
    woodwork(frames)
    table()
    instruments()
    controller()
    gearbox()
    switches()
    buttons()
    brake_valve()
    underfoot()
    hand_brake()
    pipes()
    over_the_window()
    seat()
    partitions()
    radio()
    belongings()
    var around := shell()
    var rays := Shapes.rays(80)
    var started := Time.get_ticks_msec()
    s.bake(around,rays)
    var still := s
    hang(s,"Cab",scene,Vector3.ZERO,0.0,1)
    hang(s,"Cab behind",scene,Vector3.ZERO,0.0,-1)
    print("The cab: %d triangles, %d for its shadow, %.1f s of looking around" % [s.indices.size()/3,s.casts.size()/3,(Time.get_ticks_msec()-started)*.001])
    for i in still.indices: around.append(still.points[i])
    moving(around,rays)

func sheet(seed_: int) -> Shapes:
    var out := Shapes.new()
    out.prints = JSON.parse_string(FileAccess.get_file_as_string("res://assets/import/cab_print.json"))
    out.dice.seed = seed_
    return out

## `side`: see mesh() in cab_shapes.gd.
func hang(shapes: Shapes,name: String,parent: Node3D,place: Vector3,lean := 0.0,side := 0) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.name = name
    node.mesh = shapes.mesh(material,side!=0,side)
    if shapes.casts.is_empty(): node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(node)
    node.position = place
    node.rotation.x = lean
    node.owner = scene
    return node

## Standing on something level, described as the driver sees it: +X to the right, +Z towards the driver.
func desk(x: float,y: float,z: float) -> Transform3D:
    return Transform3D(Basis(Vector3.UP,PI),Vector3(x,y,z))

## On the instrument panel: +Y comes out of it, +X is the driver's right, +Z runs down.
func panel(x: float,y: float,out := 0.0) -> Transform3D:
    var face := Basis(Vector3.LEFT,Vector3(0,sin(TILT),-cos(TILT)),Vector3(0,-cos(TILT),-sin(TILT)))
    return Transform3D(face,Vector3(x,y,6.400+(y-1.79)*tan(TILT))+face.y*out)

## On an upright wall that looks along `out`.
func wall(at: Vector3,out: Vector3) -> Transform3D:
    return Transform3D(Basis(Vector3.UP.cross(out),out,Vector3.DOWN),at)

func moved(to: Vector3,turn := Basis.IDENTITY) -> Transform3D:
    return Transform3D(turn,to)

## The frames, mouldings and panels of the Blender model, each as [its middle with its directions, its size].
func old_frames() -> Array:
    var out := []
    for part in scene.find_children("*","MeshInstance3D",true,false):
        var name := str(part.name)
        for start: String in ["Colonna in legno","Cornice","Traversa frontale","Faccia del banco","Inserto","Zoccolo","Bordo finestrino","Pannello sagomato","Profilo di gomma"]:
            if not name.begins_with(start): continue
            var box: AABB = part.mesh.get_aabb()
            var place: Transform3D = part.transform
            var size := box.size*place.basis.get_scale()
            out.append([name,Transform3D(place.basis.orthonormalized(),place*box.get_center()),size])
    return out

func woodwork(frames: Array) -> void:
    for frame: Array in frames:
        var name: String = frame[0]
        var size: Vector3 = frame[2]
        s.at = frame[1]
        if "gomma" in name:
            s.use(s.GLOSS,BLACK)
            s.box(size,.002)
            continue
        if "Traversa" in name: size.x = 1.40 # Longer, its ends would stick out of the front.
        if "Zoccolo" in name or "Bordo" in name or "Pannello" in name: s.use(s.WOOD,WALNUT)
        else: s.use(s.WOOD,OAK)
        s.box(size,minf(.007,minf(size.x,minf(size.y,size.z))*.25),size.max_axis_index(),2,.12)
    # Lining under the window on the right, and the corner beside the door on the left.
    panelled(Transform3D(Basis(Vector3.BACK,Vector3.UP,Vector3.LEFT),Vector3(-1.062,0,0)),5.275,6.415,1.104,1.748,3,false)
    s.use(s.WOOD,OAK,.35)
    s.at = moved(Vector3(-1.066,1.775,5.845))
    s.box(Vector3(.066,.030,1.140),.011,2,3,.14)
    s.use(s.WOOD,OAK)
    s.at = moved(Vector3(1.066,1.424,6.262))
    s.box(Vector3(.034,.640,.305),.005,1,2,.10)
    s.at = moved(Vector3(1.066,1.765,6.262))
    s.box(Vector3(.056,.050,.305),.010,2,3,.10)

func table() -> void:
    s.at = moved(Vector3(0,TABLE-.072,0))
    s.use(s.WOOD,OAK,.25)
    var corners := PackedVector2Array([Vector2(.99,6.08),Vector2(.96,6.48),Vector2(.74,6.63),Vector2(.31,6.71),Vector2(-.31,6.71),Vector2(-.74,6.63),Vector2(-.96,6.48),Vector2(-.99,6.08),Vector2(-.62,5.95),Vector2(.62,5.95)])
    s.slab(s.rounded(corners,.018,4),.072,.011,.009,0,3,.055)

func plate(name: String,w: float,h: float,thick := .0022,what := -1,colour := BLACK) -> void:
    s.use(s.GLOSS if what<0 else what,colour,.2)
    s.slab(s.rectangle(w,h,minf(.003,h*.2),2),thick,.0006)
    s.use(s.ETCHED if what==s.BRASS else s.PRINT,Color.WHITE,.55)
    s.picture(name,w-.0022,h-.0022,thick+.0002)

func screws(places: Array,r := .0045,y := 0.0) -> void:
    var keep := s.at
    s.use(s.BRASS,YELLOW_BRASS,.1)
    for p: Vector2 in places:
        s.at = keep*moved(Vector3(p.x,y,p.y))
        s.screw(r)
    s.at = keep

func bolts(places: Array,r := .008,y := 0.0,what := Shapes.STEEL,colour := BARE_STEEL) -> void:
    var keep := s.at
    s.use(what,colour,.0)
    for p: Vector2 in places:
        s.at = keep*moved(Vector3(p.x,y,p.y))
        s.bolt(r)
    s.at = keep

func instruments() -> void:
    # The case: a walnut board in an oak frame, two cheeks and a cover of leather over oak.
    s.use(s.WOOD,WALNUT)
    s.at = panel(-.045,1.800,-.016)
    s.slab(s.rectangle(1.372,.292,.004,1),.016,.002,.002,0,1,.030)
    s.use(s.WOOD,OAK)
    for y: float in [1.668,1.938]:
        s.at = panel(-.045,y,.004)
        s.box(Vector3(1.372,.018,.022),.007,0,2,.08,false)
    for x: float in [.631,-.721]:
        s.at = panel(x,1.803,.004)
        s.box(Vector3(.022,.017,.262),.007,2,2,.08,false)
    for x: float in [.650,-.740]:
        s.at = moved(Vector3(x,1.800,6.505))
        s.box(Vector3(.018,.312,.235),.004,1,2)
    s.at = moved(Vector3(-.045,SHELF-.0220,6.4895))
    s.use(s.WOOD,OAK,.15)
    s.slab(s.rectangle(1.418,.275,.022),.0135,.006,.006,0,3,.08)
    s.use(s.LEATHER,DARK_LEATHER,.12)
    s.at = moved(Vector3(-.045,SHELF-.0090,6.4915))
    s.slab(s.rectangle(1.390,.246,.014),.0090,.0045,0.0,0,3,.05)
    s.use(s.BRASS,YELLOW_BRASS,.3)
    for i in 31: # Upholstery nails.
        s.at = moved(Vector3(.638-i*1.366/30.0,SHELF-.0012,6.3745))
        s.lathe([Vector2(.0046,0),Vector2(.0036,.0022),Vector2(0,.0034)],.0001,7)
    for side: float in [.640,-.730]:
        for i in range(1,6):
            s.at = moved(Vector3(side,SHELF-.0012,6.3745+i*.044))
            s.lathe([Vector2(.0046,0),Vector2(.0036,.0022),Vector2(0,.0034)],.0001,7)
    s.at = Transform3D.IDENTITY
    s.use(s.BRASS,YELLOW_BRASS,.55)
    s.tube([Vector3(.640,SHELF-.0152,6.3505),Vector3(-.730,SHELF-.0152,6.3505)],.0032,.01,8)
    # The instruments stand out of the panel as brass drums.
    for which: String in DIALS: gauge(DIALS[which][0],DIALS[which][1],which)
    gauge(CLOCK_AT[0],CLOCK_AT[1],"clock")
    # Lamps, each with its name under it.
    for lamp: Array in [[.461,"label_живлення",Color(.045,.110,.060),0.0],[.326,"label_двері",Color(.230,.095,.022),.1]]:
        s.at = panel(lamp[0],1.796)
        s.use(s.BRASS,YELLOW_BRASS,.2)
        s.lathe([Vector2(0,0),Vector2(.0255,0),Vector2(.0255,.003),Vector2(.0205,.0048),Vector2(.0200,.0120),Vector2(.0170,.0140),Vector2(.0150,.0125),Vector2(.0150,.004)],.0008)
        s.use(s.BULB,lamp[2],lamp[3])
        s.at = panel(lamp[0],1.796,.0085)
        s.lathe([Vector2(.0146,0),Vector2(.0138,.0055),Vector2(.0110,.0100),Vector2(.0064,.0130),Vector2(0,.0142)],.0002,20)
        s.at = panel(lamp[0],1.746)
        plate(lamp[1],.086,.0273)
        screws([Vector2(-.0375,0),Vector2(.0375,0)],.0026,.0022)
    s.at = panel(.392,1.868)
    plate("number",.236,.0454,.003,s.BRASS,YELLOW_BRASS)
    screws([Vector2(-.109,-.013),Vector2(.109,-.013),Vector2(-.109,.013),Vector2(.109,.013)],.0030,.003)
    for x: float in [.605,-.695]:
        for y: float in [1.690,1.916]:
            s.at = panel(x,y)
            screws([Vector2.ZERO],.0055)

func gauge(x: float,r: float,name: String) -> void:
    s.at = panel(x,DIAL_Y)
    s.use(s.BRASS,YELLOW_BRASS,.28)
    s.lathe([Vector2(r+.0135,0),Vector2(r+.0135,.0035),Vector2(r+.0035,.0055),Vector2(r+.0020,.0100),Vector2(r+.0020,.0270),
        Vector2(r+.0050,.0300),Vector2(r+.0050,.0370),Vector2(r+.0015,.0405),Vector2(r-.0035,.0400),Vector2(r-.0062,.0350),Vector2(r-.0070,.0215)],.0011,48)
    s.use(s.DIAL,Color.WHITE,1.0)
    s.disc(name,r-.0068,.0215,0.0,48)
    screws([Vector2.from_angle(.785)*(r+.0083),Vector2.from_angle(2.356)*(r+.0083),Vector2.from_angle(3.927)*(r+.0083),Vector2.from_angle(5.498)*(r+.0083)],.0034,.0036)

## A stack of cast and machined parts: a case on a foot, a cover with cooling ribs, a lid and the crown with the numbers.
func controller() -> void:
    var foot := desk(.666,TABLE,6.155)
    s.at = foot
    s.use(s.IRON,BLACK_IRON)
    s.slab(s.rectangle(.334,.352,.030),.015,.004,0.0,0,2)
    bolts([Vector2(.148,.156),Vector2(-.148,.156),Vector2(.148,-.156),Vector2(-.148,-.156)],.0085,.015)
    s.use(s.IRON,BLACK_IRON)
    s.at = foot*moved(Vector3(0,.013,0))
    s.slab(s.rectangle(.284,.306,.058,7),.250,.008,0.0,0,2,.035)
    # The cover that is taken off for repairs, held by two wing nuts, with the maker's plate.
    var front := foot*moved(Vector3(0,.140,.152),Basis(Vector3.RIGHT,PI*.5))
    s.at = front
    s.slab(s.rectangle(.212,.196,.020),.011,.004,0.0,0,2,.03)
    s.at = front*moved(Vector3(0,.011,-.008))
    plate("maker",.126,.0634,.0022,s.BRASS,YELLOW_BRASS)
    screws([Vector2(-.057,-.0255),Vector2(.057,-.0255),Vector2(-.057,.0255),Vector2(.057,.0255)],.0030,.0022)
    for x: float in [-.085,.085]:
        s.at = front*moved(Vector3(x,.011,.066))
        wing_nut()
    # Ribs on both sides.
    for side: float in [1.0,-1.0]:
        s.use(s.IRON,BLACK_IRON)
        for i in 5:
            s.at = foot*moved(Vector3(side*.144,.140,-.078+i*.039))
            s.box(Vector3(.016,.176,.0095),.003,1,2,.08,false)
    s.at = foot*moved(Vector3(0,.258,0))
    s.use(s.IRON,BLACK_IRON)
    s.slab(s.rectangle(.300,.322,.064,7),.0185,.0065,.003,0,3,.03)
    bolts([Vector2(.122,.133),Vector2(-.122,.133),Vector2(.122,-.133),Vector2(-.122,-.133)],.0070,.0185)
    # The crown: numbers on enamel under the handle.
    s.at = foot*moved(Vector3(0,.2765,0))
    s.use(s.BRASS,YELLOW_BRASS,.35)
    s.lathe([Vector2(.121,0),Vector2(.121,.0065),Vector2(.1165,.0120),Vector2(.1085,.0125),Vector2(.1065,.0090)],.0012,48)
    s.use(s.PRINT,Color.WHITE,.85)
    s.disc("traction",.1078,.0092,.040,48)
    s.use(s.BRASS,RED_BRASS,.25)
    s.lathe([Vector2(.043,.0090),Vector2(.043,.0160),Vector2(.0395,.0195),Vector2(.0385,.0420),Vector2(.0350,.0480),Vector2(.032,.0500),Vector2(.032,.0640),Vector2(0,.0640)],.0015)
    # A stop on either end of the handle's way.
    for turn: float in [-.70-.20,-.70+1.175+.20]:
        s.at = foot*moved(Vector3(sin(-turn)*.088,.2850,cos(turn)*.088))
        s.lathe([Vector2(.0055,0),Vector2(.0055,.0090),Vector2(.0035,.0120),Vector2(0,.0125)],.0008,12)

func wing_nut() -> void:
    s.use(s.BRASS,YELLOW_BRASS,.5)
    s.lathe([Vector2(.0125,0),Vector2(.0125,.0020),Vector2(.0075,.0030),Vector2(.0065,.0110),Vector2(.0040,.0135),Vector2(0,.0140)],.0006,16)
    var keep := s.at
    for side: float in [-1.0,1.0]:
        s.at = keep*moved(Vector3(side*.0115,.0105,0),Basis(Vector3.BACK,-side*.45))
        s.box(Vector3(.0165,.0085,.0034),.0016,0,2)
    s.at = keep

func gearbox() -> void:
    var foot := desk(.416,TABLE,6.148)
    s.at = foot*moved(Vector3(0,0,.020))
    s.use(s.IRON,BLACK_IRON)
    s.slab(s.rectangle(.176,.214,.018),.029,.006,0.0,0,3,.03)
    s.at = foot*moved(Vector3(0,.029,.020))
    s.use(s.BRASS,YELLOW_BRASS,.25)
    s.slab(s.rectangle(.158,.196,.010),.0022,.0007)
    screws([Vector2(-.071,-.090),Vector2(.071,-.090),Vector2(-.071,.090),Vector2(.071,.090)],.0036,.0022)
    s.at = foot*moved(Vector3(0,.0312,0))
    s.use(s.BRASS,RED_BRASS,.3)
    s.lathe([Vector2(.030,0),Vector2(.030,.0045),Vector2(.0235,.0070),Vector2(.0225,.0120),Vector2(0,.0120)],.001)
    for label: Array in [["label_назад",.43],["label_нейтраль",0.0],["label_вперед",-.43]]:
        s.at = foot*moved(Vector3(sin(-label[1])*.102,.0312,cos(label[1])*.088),Basis(Vector3.UP,label[1]*.55))
        plate(label[0],.0420,.01335,.0010)

func switches() -> void:
    var foot := desk(-.388,TABLE,6.184)
    s.at = foot
    s.use(s.WOOD,WALNUT,.2)
    s.slab(s.rectangle(.242,.226,.014),.062,.007,0.0,0,3,.03)
    s.at = foot*moved(Vector3(0,.062,0))
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.slab(s.rectangle(.212,.196,.008),.0024,.0008)
    screws([Vector2(-.096,-.088),Vector2(.096,-.088),Vector2(-.096,.088),Vector2(.096,.088)],.0040,.0024)
    s.at = foot*moved(Vector3(.056,.0644,-.002))
    s.use(s.GLOSS,PORCELAIN,.8)
    s.lathe([Vector2(.0375,0),Vector2(.0375,.0070),Vector2(.0325,.0165),Vector2(.0265,.0215),Vector2(.0230,.0225),Vector2(0,.0225)],.0015)
    s.at = foot*moved(Vector3(-.060,.0644,-.001))
    s.use(s.BRASS,YELLOW_BRASS,.45)
    s.lathe([Vector2(.0300,0),Vector2(.0300,.0030),Vector2(.0265,.0055),Vector2(.0255,.0200),Vector2(.0232,.0225),Vector2(.0205,.0210),Vector2(.0205,.0120)],.001)
    s.use(s.GLOSS,CHERRY,.7)
    s.lathe([Vector2(.0200,.0120),Vector2(.0200,.0430),Vector2(.0195,.0480),Vector2(.0165,.0530),Vector2(.0110,.0565),Vector2(.0050,.0582),Vector2(0,.0586)],.001)
    for label: Array in [[.056,"label_живлення"],[-.060,"label_двері"]]:
        s.at = foot*moved(Vector3(label[0],.0644,.066))
        plate(label[1],.070,.02225,.0014)
    s.at = foot*moved(Vector3(.056,.0644,-.066))
    plate("label_вимкнено",.052,.01653,.0012)

func buttons() -> void:
    var foot := desk(0,TABLE,6.135)
    s.at = foot
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.slab(s.rectangle(.292,.094,.012),.0042,.0014)
    screws([Vector2(-.136,-.037),Vector2(.136,-.037),Vector2(-.136,.037),Vector2(.136,.037)],.0036,.0042)
    for knob: Array in [[-.086,CHERRY,"label_дзвінок"],[0.0,BLACK,"label_склоочисник"],[.086,BLACK,"label_фара"]]:
        s.at = foot*moved(Vector3(knob[0],.0042,-.010))
        s.use(s.BRASS,YELLOW_BRASS,.45)
        s.lathe([Vector2(.0225,0),Vector2(.0225,.0026),Vector2(.0190,.0045),Vector2(.0180,.0165),Vector2(.0158,.0185),Vector2(.0135,.0170),Vector2(.0135,.0060)],.0009)
        s.use(s.GLOSS,knob[1],.7)
        s.lathe([Vector2(.0130,.0060),Vector2(.0130,.0320),Vector2(.0122,.0362),Vector2(.0092,.0396),Vector2(.0048,.0414),Vector2(0,.0420)],.0008)
        s.at = foot*moved(Vector3(knob[0],.0042,.0305))
        plate(knob[2],.0640,.02035,.0012)

func brake_valve() -> void:
    var foot := desk(-.668,TABLE,6.146)
    s.at = foot
    s.use(s.IRON,GREEN_IRON)
    s.lathe([Vector2(.116,0),Vector2(.116,.0120),Vector2(.084,.0165),Vector2(.072,.0260),Vector2(.066,.0420),Vector2(.063,.0600),Vector2(.066,.0800),Vector2(.073,.0980),
        Vector2(.080,.1140),Vector2(.083,.1300),Vector2(.083,.1480),Vector2(.078,.1620),Vector2(.068,.1740),Vector2(.060,.1850),Vector2(.058,.2000),Vector2(.066,.2130),Vector2(.084,.2210),Vector2(.084,.2240)],.0025,44)
    var spots := []
    for i in 6: spots.append(Vector2.from_angle(i*TAU/6.0+.26)*.100)
    bolts(spots,.0078,.0130)
    s.use(s.BRASS,RED_BRASS,.25)
    for y: float in [.1060,.1520]: # Two bands of bronze round the body.
        s.at = foot*moved(Vector3(0,y,0))
        s.lathe([Vector2(.0770,0),Vector2(.0862,.0008),Vector2(.0862,.0068),Vector2(.0770,.0076)],.0010,44)
    s.at = foot*moved(Vector3(0,.2235,0))
    s.use(s.BRASS,YELLOW_BRASS,.35)
    s.lathe([Vector2(.0800,0),Vector2(.0925,.0006),Vector2(.0925,.0105),Vector2(.0890,.0145),Vector2(.0830,.0150),Vector2(.0812,.0120)],.0012,48)
    s.use(s.PRINT,Color.WHITE,.85)
    s.disc("brake",.0820,.0122,.026,44)
    s.use(s.BRASS,RED_BRASS,.3)
    s.lathe([Vector2(.0285,.0120),Vector2(.0285,.0185),Vector2(.0260,.0215),Vector2(.0245,.0430),Vector2(.0220,.0460),Vector2(0,.0460)],.0014)
    # Air comes in on one side and goes to the brakes on the other, in copper pipes with brass unions.
    for side: float in [1.0,-1.0]:
        var port := foot*moved(Vector3(side*.066,.0640,0),Basis(Vector3.BACK,-side*PI*.5))
        s.at = port
        s.use(s.IRON,GREEN_IRON)
        s.lathe([Vector2(.0230,-.012),Vector2(.0230,.0160),Vector2(.0200,.0180)],.0015,18)
        s.at = port*moved(Vector3(0,.0165,0))
        s.use(s.BRASS,YELLOW_BRASS,.15)
        s.nut(.0240,.0190)
        s.at = port*moved(Vector3(0,.0355,0))
        s.lathe([Vector2(.0185,0),Vector2(.0165,.0060),Vector2(.0125,.0090)],.0010,18)
        s.at = foot
        s.use(s.BRASS,COPPER,.05)
        s.tube([Vector3(side*.1000,.0640,0),Vector3(side*.1400,.0640,0),Vector3(side*.1400,-.0100,0)],.0108,.026,12)
        s.at = foot*moved(Vector3(side*.1400,0,0))
        s.use(s.BRASS,YELLOW_BRASS,.1)
        s.lathe([Vector2(.0220,0),Vector2(.0220,.0030),Vector2(.0135,.0055)],.0008,18)

func underfoot() -> void:
    # Oak slats over the linoleum: the driver's boots stay dry on them.
    s.at = moved(Vector3(0,1.0995,5.66))
    s.use(s.LINO,LINO)
    s.box(Vector3(1.90,.008,1.46),.002,0,1,.09)
    s.use(s.WOOD,PALE,.1)
    for i in 12:
        s.at = moved(Vector3(0,1.117,5.462+i*.072))
        s.box(Vector3(.88,.016,.056),.004,0,2,.15,false)
    s.use(s.WOOD,WALNUT)
    for x: float in [-.36,0.0,.36]:
        s.at = moved(Vector3(x,1.106,5.858))
        s.box(Vector3(.040,.008,.84),.002,2,1,.3,false)
    for pedal: Array in [[.313,"label_дзвінок"],[-.306,"label_пісок"]]:
        var foot := desk(pedal[0],1.150,6.116)*moved(Vector3.ZERO,Basis(Vector3.RIGHT,.30))
        s.at = foot
        s.use(s.IRON,BLACK_IRON,.7)
        s.slab(s.rectangle(.150,.190,.022),.012,.003,.003,0,2)
        s.use(s.STEEL,BARE_STEEL,.6)
        for i in 6:
            s.at = foot*moved(Vector3(0,.0125,-.070+i*.028))
            s.box(Vector3(.126,.007,.010),.002,0,1,.1,false)
        s.at = foot*moved(Vector3(0,-.020,-.085))
        s.use(s.IRON,BLACK_IRON)
        s.box(Vector3(.090,.050,.030),.004,0,2)
        s.at = desk(signf(pedal[0])*.46,1.462,5.9925)*moved(Vector3.ZERO,Basis(Vector3.RIGHT,PI*.5))
        plate(pedal[1],.090,.0286)

func hand_brake() -> void:
    var foot := moved(Vector3(-.865,1.1035,5.560))
    s.at = foot
    s.use(s.IRON,BLACK_IRON)
    s.lathe([Vector2(.082,0),Vector2(.082,.014),Vector2(.056,.020),Vector2(.040,.036),Vector2(.034,.070),Vector2(.030,.130),Vector2(.028,.420),Vector2(.033,.440),Vector2(.033,.462),Vector2(.027,.475)],.002,24)
    var spots := []
    for i in 4: spots.append(Vector2.from_angle(i*TAU/4.0+.785)*.068)
    bolts(spots,.0075,.0145)
    # Ratchet: what keeps the brake wound up.
    s.at = foot*moved(Vector3(0,.475,0))
    s.use(s.STEEL,BARE_STEEL,.2)
    var teeth := PackedVector2Array()
    for i in 20: teeth.append(Vector2.from_angle(TAU*i/20.0)*(.047 if i%2==0 else .039))
    s.slab(s.rounded(teeth,0.0),.010,.001)
    s.at = foot*moved(Vector3(.052,.480,.022),Basis(Vector3.UP,.9))
    s.use(s.BRASS,YELLOW_BRASS,.2)
    s.box(Vector3(.058,.009,.014),.003,0,2)
    s.at = foot*moved(Vector3(0,.485,0))
    s.use(s.STEEL,BARE_STEEL,.2)
    s.lathe([Vector2(.0165,0),Vector2(.0165,.090),Vector2(.0130,.094)],.001,16)
    # The wheel: a brass rim on five bent spokes, and a knob to spin it by.
    var hub := foot*moved(Vector3(0,.560,0))
    s.at = hub
    s.use(s.BRASS,YELLOW_BRASS,.4)
    s.lathe([Vector2(.0300,-.012),Vector2(.0330,.004),Vector2(.0330,.018),Vector2(.0240,.026),Vector2(.0160,.029),Vector2(.0160,.038),Vector2(.0090,.046),Vector2(0,.048)],.0015,24)
    for i in 5:
        s.at = hub*moved(Vector3.ZERO,Basis(Vector3.UP,TAU*i/5.0+.3))
        s.tube([Vector3(.026,.008,0),Vector3(.075,.010,.018),Vector3(.118,.026,.020),Vector3(.158,.030,0)],.0072,.06,9,false)
    s.at = hub*moved(Vector3(0,.030,0))
    s.use(s.BRASS,YELLOW_BRASS,.85)
    s.ring(.163,.0110)
    s.at = hub*moved(Vector3(.163*cos(2.2),.038,.163*sin(2.2)))
    s.use(s.WOOD,WALNUT,1.0)
    s.lathe([Vector2(.0095,0),Vector2(.0125,.006),Vector2(.0125,.014),Vector2(.0100,.022),Vector2(.0125,.040),Vector2(.0165,.056),Vector2(.0150,.070),Vector2(.0080,.077),Vector2(0,.078)],.001,16,true)
    s.at = wall(Vector3(-1.0438,1.712,5.560),Vector3.RIGHT)
    plate("label_ручне_гальмо",.100,.0318)
    screws([Vector2(-.043,0),Vector2(.043,0)],.0028,.0022)

## Pipes and wires along the walls, as they have been added and painted over during many years.
func pipes() -> void:
    s.at = Transform3D.IDENTITY
    # Wires of the controller, in tubes up the left pillar to the box over the window.
    for i in 3:
        var z := 6.305+i*.034
        s.use(s.PAINT,IVORY if i<2 else GREY)
        s.tube([Vector3(.775,1.690+i*.030,6.300),Vector3(.775,1.690+i*.030,6.365),Vector3(.900,1.690+i*.030,6.420-i*.01),Vector3(1.040,1.700+i*.030,z),Vector3(1.040,2.640-i*.02,z),Vector3(.995,2.800,6.475),Vector3(.900,2.830,6.560)],.0100,.045,9)
    for y: float in [1.86,2.16,2.46]:
        s.at = wall(Vector3(1.0805,y,6.339),Vector3.LEFT)
        s.use(s.PAINT,IVORY)
        s.box(Vector3(.118,.0035,.020),.001,0)
        for i in 3:
            s.at = wall(Vector3(1.0805,y,6.305+i*.034),Vector3.LEFT)
            s.box(Vector3(.027,.1020,.020),.0100,2,3,.1,false)
        s.at = wall(Vector3(1.0805,y,6.339),Vector3.LEFT)
        screws([Vector2(-.0535,0),Vector2(.0535,0)],.0038,.0035)
    # Compressed air: a thick pipe up the right pillar with a tap, and a thin one to the gauge.
    s.at = Transform3D.IDENTITY
    s.use(s.PAINT,GREY)
    s.tube([Vector3(-1.036,1.250,6.408),Vector3(-1.036,2.680,6.408),Vector3(-.985,2.820,6.470),Vector3(-.900,2.850,6.560)],.0140,.05,12)
    s.use(s.BRASS,COPPER,.05)
    s.tube([Vector3(-1.036,1.735,6.408),Vector3(-.960,1.735,6.440),Vector3(-.800,1.735,6.470),Vector3(-.752,1.735,6.470)],.0055,.03,8)
    s.at = moved(Vector3(-1.036,1.735,6.408))
    s.use(s.BRASS,YELLOW_BRASS,.1)
    s.lathe([Vector2(.0140,-.026),Vector2(.0210,-.024),Vector2(.0210,-.010),Vector2(.0175,-.006),Vector2(.0175,.006),Vector2(.0210,.010),Vector2(.0210,.024),Vector2(.0140,.026)],.001,16)
    s.at = moved(Vector3(-1.036,1.880,6.408))
    s.lathe([Vector2(.0140,-.040),Vector2(.0225,-.038),Vector2(.0225,-.022),Vector2(.0175,-.018),Vector2(.0200,0),Vector2(.0175,.018),Vector2(.0225,.022),Vector2(.0225,.038),Vector2(.0140,.040)],.001,16)
    s.at = Transform3D(Basis(Vector3.BACK,-PI*.5),Vector3(-1.022,1.880,6.408))
    s.lathe([Vector2(.0100,0),Vector2(.0100,.0220),Vector2(.0070,.0240),Vector2(0,.0245)],.0008,12)
    s.at = moved(Vector3(-1.002,1.893,6.396),Basis(Vector3.RIGHT,-.45))
    s.use(s.STEEL,BARE_STEEL,.4)
    s.box(Vector3(.0045,.0120,.0720),.0015,2,2)
    for y: float in [1.82,2.12,2.42]:
        s.at = wall(Vector3(-1.0805,y,6.408),Vector3.RIGHT)
        s.use(s.PAINT,GREY)
        s.box(Vector3(.036,.1200,.022),.0150,2,3,.1,false)
        s.box(Vector3(.070,.0035,.022),.001,0)
        screws([Vector2(-.0285,0),Vector2(.0285,0)],.0038,.0035)
    # The gong of the pedal, on the right pillar.
    s.at = Transform3D(Basis(Vector3.BACK,-PI*.5),Vector3(-1.0805,1.985,6.322))
    s.use(s.WOOD,WALNUT)
    s.lathe([Vector2(.050,0),Vector2(.050,.010),Vector2(.042,.016),Vector2(0,.016)],.003,28)
    s.use(s.BRASS,YELLOW_BRASS,.45)
    s.lathe([Vector2(.0640,.0190),Vector2(.0660,.0200),Vector2(.0650,.0260),Vector2(.0600,.0370),Vector2(.0500,.0470),Vector2(.0350,.0545),Vector2(.0180,.0580),Vector2(0,.0590)],.0006,40)
    s.lathe([Vector2(.0090,.0580),Vector2(.0090,.0620),Vector2(.0060,.0665),Vector2(0,.0680)],.0006,14)

## The box for the sign with the route, and the breaker that cuts the current off, over the windshield.
func over_the_window() -> void:
    var front := Transform3D(Basis(Vector3.LEFT,Vector3.FORWARD,Vector3.DOWN),Vector3(0,2.960,6.552))
    var corners := PackedVector2Array([Vector2(-.930,.195),Vector2(.930,.195)]) # Further out it would stick through the front, which bends back there.
    for i in 17:
        var x := .930-i*1.860/16.0
        corners.append(Vector2(x,-(3.175-.135*x*x-2.960)))
    s.at = front
    s.use(s.WOOD,OAK)
    s.slab(s.rounded(corners,.004,1),.018,.004,0.0,0,2,.09)
    s.at = moved(Vector3(0,2.7640,6.625))
    s.slab(s.rounded(PackedVector2Array([Vector2(.90,-.075),Vector2(.90,-.005),Vector2(.70,.065),Vector2(-.70,.065),Vector2(-.90,-.005),Vector2(-.90,-.075)]),0.0),.016,.005,.005,0,2)
    s.use(s.WOOD,WALNUT)
    s.at = front*moved(Vector3(0,.0200,.1900))
    s.box(Vector3(1.86,.014,.020),.006,0,3)
    for side: float in [-1.0,1.0]: # Without these one looks past the box at the canvas of the roof from below.
        s.at = Transform3D(Basis(Vector3.UP,side*.702)*Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP),Vector3(side*1.012,2.860,6.468))
        s.use(s.PAINT,CREAM,0.0,0.0)
        s.slab(s.rounded(PackedVector2Array([Vector2(-.1215,0),Vector2(.1215,0),Vector2(.1215,.170-side*.035),Vector2(-.1215,.170+side*.035)]),0.0),.010,.001)
    # Two doors with brass knobs and hinges.
    for side: float in [-1.0,1.0]:
        var door := front*moved(Vector3(side*.555,.018,.045))
        s.at = door
        s.use(s.WOOD,OAK)
        s.slab(s.rectangle(.520,.250,.006,2),.012,.004,0.0,0,2,.09)
        s.at = door*moved(Vector3(0,.012,0))
        s.use(s.WOOD,WALNUT)
        s.slab(s.rectangle(.430,.165,.004,2),.005,.003,0.0,0,2,.09)
        s.at = door*moved(Vector3(-side*.236,.012,.010))
        s.use(s.BRASS,YELLOW_BRASS,.6)
        s.lathe([Vector2(.0130,0),Vector2(.0130,.0020),Vector2(.0055,.0040),Vector2(.0050,.0100),Vector2(.0105,.0150),Vector2(.0120,.0200),Vector2(.0095,.0245),Vector2(0,.0260)],.0006,18)
        for z: float in [-.070,.080]:
            s.at = door*moved(Vector3(side*.252,.012,z))
            s.use(s.BRASS,YELLOW_BRASS,.1)
            s.box(Vector3(.034,.003,.046),.001,2)
            s.at = door*moved(Vector3(side*.262,.0150,z-.023),Basis(Vector3.RIGHT,PI*.5))
            s.lathe([Vector2(.0040,0),Vector2(.0040,.046)],.0005,8)
    # The breaker between them.
    s.at = front*moved(Vector3(0,.018,.035))
    s.use(s.GLOSS,Color(.045,.048,.052))
    s.slab(s.rectangle(.440,.270,.006,2),.016,.003,0.0,0,2,.05)
    bolts([Vector2(-.204,-.118),Vector2(.204,-.118),Vector2(-.204,.118),Vector2(.204,.118)],.0070,.016,s.BRASS,YELLOW_BRASS)
    s.at = front*moved(Vector3(0,.034,.005))
    s.use(s.IRON,BLACK_IRON)
    s.slab(s.rectangle(.170,.150,.016),.060,.008,0.0,0,3,.04)
    for i in 5:
        s.at = front*moved(Vector3(-.056+i*.028,.0945,-.020))
        s.box(Vector3(.008,.010,.080),.003,2,2,.1,false)
    s.at = front*moved(Vector3(0,.0942,.050))
    plate("label_автомат",.092,.02925)
    s.at = front*moved(Vector3(.155,.0345,.005))
    plate("danger",.1180,.0594)
    screws([Vector2(-.053,-.0235),Vector2(.053,-.0235),Vector2(-.053,.0235),Vector2(.053,.0235)],.0028,.0022)
    for label: Array in [["label_вимкнено",-.055],["label_увімкнено",.062]]:
        s.at = front*moved(Vector3(-.155,.0345,label[1]))
        plate(label[0],.0860,.02734)
    # Its handle, pulled down towards the driver.
    s.at = front*moved(Vector3(0,.064,.092))
    s.use(s.BRASS,YELLOW_BRASS,.4)
    s.bar([[Vector3(0,0,-.020),.030],[Vector3(0,.012,.010),.026],[Vector3(0,.034,.050),.020],[Vector3(0,.044,.072),.018]],.0080,.002)
    s.at = front*moved(Vector3(0,.106,.156),Basis(Vector3.RIGHT,1.25))
    s.use(s.WOOD,WALNUT,.9)
    s.lathe([Vector2(.0090,0),Vector2(.0135,.006),Vector2(.0135,.020),Vector2(.0155,.050),Vector2(.0170,.072),Vector2(.0130,.088),Vector2(0,.092)],.001,16,true)
    # A rolled-up blind against the sun under the box.
    s.at = moved(Vector3(.560,2.7300,6.585),Basis(Vector3.BACK,PI*.5))
    s.use(s.CLOTH,Color(.060,.070,.050))
    s.lathe([Vector2(0,0),Vector2(.0240,.001),Vector2(.0245,1.118),Vector2(0,1.120)],.002,18)
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.lathe([Vector2(.0080,-.030),Vector2(.0080,1.150)],.001,10)
    for x: float in [.586,-.586]:
        s.at = moved(Vector3(x,2.7340,6.598))
        s.box(Vector3(.006,.052,.060),.002,1,2)

func seat() -> void:
    s.at = moved(Vector3(0,1.1035,5.420))
    s.use(s.IRON,BLACK_IRON)
    s.lathe([Vector2(.165,0),Vector2(.165,.012),Vector2(.110,.022),Vector2(.060,.040),Vector2(.042,.070),Vector2(.036,.120),Vector2(.036,.280),Vector2(.048,.302),Vector2(.095,.322),Vector2(.150,.332),Vector2(.150,.340)],.002,30)
    s.at = moved(Vector3(0,1.4430,5.420))
    s.use(s.WOOD,OAK,.3)
    s.slab(s.rectangle(.440,.400,.070,6),.026,.008,.008,0,3)
    s.at = moved(Vector3(0,1.4690,5.420))
    s.use(s.LEATHER,BROWN_LEATHER,.55)
    s.slab(s.rectangle(.430,.392,.080,7),.082,.034,.006,0,6,.03)
    s.use(s.BRASS,YELLOW_BRASS,.3)
    for i in 30:
        var turn := TAU*i/30.0
        var out := Vector2(cos(turn),sin(turn))
        var far := minf(.2165/maxf(absf(out.x),.001),.1975/maxf(absf(out.y),.001))
        far = minf(far,.262)
        s.at = Transform3D(Basis(Quaternion(Vector3.UP,Vector3(out.x,0,out.y))),Vector3(out.x*far,1.4780,5.420+out.y*far))
        s.lathe([Vector2(.0044,0),Vector2(.0034,.0021),Vector2(0,.0032)],.0001,7)
    # The back rest on two bent irons.
    s.use(s.IRON,BLACK_IRON)
    for x: float in [-.130,.130]:
        s.at = moved(Vector3(x,0,0))
        s.bar([[Vector3(0,1.438,5.350),.030],[Vector3(0,1.438,5.215),.030],[Vector3(0,1.460,5.190),.030],[Vector3(0,1.640,5.166),.030],[Vector3(0,1.840,5.142),.028]],.008,.002)
    s.at = Transform3D(Basis(Vector3.RIGHT,PI*.5-.10),Vector3(0,1.790,5.150))
    s.use(s.WOOD,OAK,.2)
    s.slab(s.rectangle(.430,.330,.060,6),.016,.005,.005,0,2)
    s.at = Transform3D(Basis(Vector3.RIGHT,PI*.5-.10),Vector3(0,1.790,5.150))*moved(Vector3(0,.016,0))
    s.use(s.LEATHER,BROWN_LEATHER,.5)
    s.slab(s.rectangle(.410,.310,.060,6),.052,.026,.004,0,5,.03)

## A wall of oak frames with a raised panel in each, from x0 to x1 and from `low` to `high` as seen from `base`.
## With `both` off it has no back: it stands against another wall.
func panelled(base: Transform3D,x0: float,x1: float,low: float,high: float,fields: int,both := true) -> void:
    var frame := .062
    var cell := (x1-x0-frame*(fields+1))/fields
    var foot := .110
    var head := .066
    s.use(s.WOOD,OAK,.1)
    for i in fields+1:
        s.at = base*moved(Vector3(x0+frame*.5+i*(cell+frame),(low+high)*.5,0))
        s.box(Vector3(frame,high-low,.036),.004,1,1,.18)
    for i in fields:
        var x := x0+frame+cell*.5+i*(cell+frame)
        s.use(s.WOOD,OAK,.1)
        for rail: Array in [[low+foot*.5,foot],[high-head*.5,head]]:
            s.at = base*moved(Vector3(x,rail[0],0))
            s.box(Vector3(cell,rail[1],.034),.003,0,1,.18)
        var tall := high-low-foot-head
        var middle := Vector3(x,low+foot+tall*.5,0)
        s.at = base*moved(middle)
        s.use(s.WOOD,WALNUT)
        s.box(Vector3(cell,tall,.010),.001,1,1,.18,false)
        for side: float in ([1.0,-1.0] if both else [1.0]):
            s.use(s.WOOD,WALNUT)
            s.at = base*Transform3D(Basis(Vector3.RIGHT,side*PI*.5),middle+Vector3(0,0,side*.004))
            s.slab(s.rectangle(cell-.056,tall-.056,.003,1),.009,.0075,0.0,2,1,.12)
            s.use(s.WOOD,OAK)
            for edge: float in [1.0,-1.0]: # A moulding around the field.
                s.at = base*moved(middle+Vector3(edge*(cell*.5-.005),0,side*.0105))
                s.box(Vector3(.010,tall,.012),.004,1,1,.30,false)
                s.at = base*moved(middle+Vector3(0,edge*(tall*.5-.005),side*.0105))
                s.box(Vector3(cell-.018,.010,.012),.004,0,1,.30,false)
    if not both: return
    s.use(s.WOOD,OAK,.55)
    s.at = base*moved(Vector3((x0+x1)*.5,high+.009,0))
    s.box(Vector3(x1-x0+.006,.024,.052),.009,0,2,.18)

func kick_plate(x: float,y: float,z: float,w: float) -> void:
    for side: float in [1.0,-1.0]:
        s.at = Transform3D(Basis(Vector3.RIGHT,side*PI*.5),Vector3(x,y,z+side*.018))
        s.use(s.BRASS,YELLOW_BRASS,.1)
        s.slab(s.rectangle(w,.088,.004,2),.0016,.0006)
        var spots := []
        for i in 5:
            for edge: float in [1.0,-1.0]: spots.append(Vector2((i/4.0-.5)*(w-.018),edge*.036))
        screws(spots,.0030,.0016)

## Behind the driver: the wall with the gate to the saloon, and a lower one where the jacket hangs.
func partitions() -> void:
    panelled(moved(Vector3(0,0,4.83)),-.632,.052,1.100,1.822,2)
    kick_plate(-.290,1.155,4.83,.640)
    panelled(moved(Vector3(0,0,5.235)),-1.078,-.270,1.100,1.690,2)
    s.use(s.BRASS,YELLOW_BRASS,.75)
    s.at = Transform3D.IDENTITY
    s.tube([Vector3(-.650,2.010,4.83),Vector3(.058,2.010,4.83)],.0135,.02,14)
    for post: Array in [[-.300,1.836,2.010],[.058,1.100,2.040]]:
        s.at = moved(Vector3(post[0],post[1],4.83))
        s.use(s.BRASS,YELLOW_BRASS,.4)
        s.lathe([Vector2(.0240,0),Vector2(.0240,.004),Vector2(.0140,.010),Vector2(.0125,.014)],.0008,18)
        s.at = Transform3D.IDENTITY
        s.tube([Vector3(post[0],post[1],4.83),Vector3(post[0],post[2],4.83)],.0120,.02,12)
    s.at = moved(Vector3(.058,2.036,4.83))
    s.lathe([Vector2(.0120,0),Vector2(.0165,.002),Vector2(.0165,.007),Vector2(.0095,.010),Vector2(.0150,.016),Vector2(.0185,.026),Vector2(.0165,.037),Vector2(.0095,.044),Vector2(0,.047)],.0005,18)
    s.at = moved(Vector3(-.300,2.010,4.83))
    s.lathe([Vector2(0,-.019),Vector2(.0120,-.016),Vector2(.0190,0),Vector2(.0120,.016),Vector2(0,.019)],.0004,16)
    # What passengers read.
    s.at = wall(Vector3(-.290,1.789,4.811),Vector3.FORWARD)
    plate("attention",.2600,.0482)
    screws([Vector2(-.123,0),Vector2(.123,0)],.0030,.0022)
    for side: float in [1.0,-1.0]: # On both sides of the brass plate over the passage.
        s.at = wall(Vector3(0,2.700,4.8005+side*.0095),Vector3.BACK*side)
        s.use(s.ETCHED,Color.WHITE,.5)
        s.picture("number",.440,.0846)
    extinguisher()

## Behind the driver, between the low wall and the bench.
func extinguisher() -> void:
    var foot := moved(Vector3(-.800,1.1000,5.118))
    s.at = foot
    s.use(s.GLOSS,Color(.300,.020,.014),.3)
    s.lathe([Vector2(.050,0),Vector2(.058,.004),Vector2(.060,.014),Vector2(.060,.330),Vector2(.056,.356),Vector2(.042,.380),Vector2(.026,.392),Vector2(.022,.400)],.002,28)
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.lathe([Vector2(.022,.398),Vector2(.026,.400),Vector2(.026,.412),Vector2(.018,.416),Vector2(.014,.440),Vector2(.019,.444),Vector2(.019,.456),Vector2(.008,.462),Vector2(0,.463)],.001,18)
    s.at = foot*moved(Vector3(0,.468,.020),Basis(Vector3.RIGHT,.30))
    s.use(s.IRON,BLACK_IRON,.5)
    s.box(Vector3(.022,.005,.105),.002,2,2,.2,false)
    s.at = foot
    s.use(s.GLOSS,BLACK,.2)
    s.tube([Vector3(0,.430,-.014),Vector3(0,.430,-.060),Vector3(.035,.400,-.078),Vector3(.045,.200,-.064)],.0075,.03,9)
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.tube([Vector3(.045,.205,-.064),Vector3(.046,.130,-.062)],.0085,.02,9)
    s.use(s.STEEL,BARE_STEEL,.1)
    for y: float in [.095,.290]:
        s.at = foot*moved(Vector3(0,y,0))
        s.lathe([Vector2(.0600,0),Vector2(.0618,.0004),Vector2(.0618,.0216),Vector2(.0600,.0220)],.0004,28)
    s.at = wall(Vector3(-.800,1.640,5.2165),Vector3.FORWARD)
    plate("label_вогнегасник",.110,.03497)
    screws([Vector2(-.048,0),Vector2(.048,0)],.0028,.0022)

## The gate, drawn around its hinge.
func gate() -> void:
    panelled(Transform3D.IDENTITY,-.570,-.026,1.100,1.822,1)
    kick_plate(-.298,1.155,0.0,.506)
    s.at = Transform3D.IDENTITY
    s.use(s.BRASS,YELLOW_BRASS,.75)
    s.tube([Vector3(-.566,2.010,0),Vector3(-.030,2.010,0)],.0135,.02,14)
    for x: float in [-.520,-.076]:
        s.at = moved(Vector3(x,1.836,0))
        s.use(s.BRASS,YELLOW_BRASS,.4)
        s.lathe([Vector2(.0240,0),Vector2(.0240,.004),Vector2(.0140,.010),Vector2(.0125,.014)],.0008,18)
        s.at = Transform3D.IDENTITY
        s.tube([Vector3(x,1.836,0),Vector3(x,2.010,0)],.0120,.02,12)
        s.at = moved(Vector3(x,2.010,0))
        s.lathe([Vector2(0,-.019),Vector2(.0120,-.016),Vector2(.0190,0),Vector2(.0120,.016),Vector2(0,.019)],.0004,16)
    for y: float in [1.290,1.700]: # Hinges.
        s.at = moved(Vector3(-.014,y-.045,.020))
        s.use(s.BRASS,YELLOW_BRASS,.3)
        s.lathe([Vector2(0,-.004),Vector2(.0055,-.002),Vector2(.0070,0),Vector2(.0070,.090),Vector2(.0055,.092),Vector2(0,.094)],.0006,12)
        s.at = Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3(-.055,y,.018))
        s.slab(s.rectangle(.070,.084,.006,2),.0020,.0007)
        screws([Vector2(-.022,-.028),Vector2(-.022,.028),Vector2(.006,0)],.0032,.0020)
    for side: float in [1.0,-1.0]: # A latch to open it by.
        s.at = Transform3D(Basis(Vector3.RIGHT,side*PI*.5),Vector3(-.539,1.730,side*.018))
        s.use(s.BRASS,YELLOW_BRASS,.3)
        s.slab(s.rectangle(.040,.086,.008,3),.0022,.0008)
        screws([Vector2(0,-.034),Vector2(0,.034)],.0028,.0022)
        s.use(s.BRASS,YELLOW_BRASS,.9)
        s.lathe([Vector2(.0100,.0022),Vector2(.0070,.0060),Vector2(.0065,.0160),Vector2(.0130,.0230),Vector2(.0165,.0310),Vector2(.0145,.0390),Vector2(.0070,.0430),Vector2(0,.0438)],.0005,20)

## A small valve set of the tram's own age: walnut, cloth over the loudspeaker, a scale that lights up, two knobs.
func radio() -> void:
    var front := func(x: float,y: float,z: float) -> Transform3D: return RADIO*Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3(x,y,z))
    s.at = RADIO*moved(Vector3(0,.0060,0))
    s.use(s.WOOD,WALNUT,.2)
    s.box(Vector3(.290,.012,.112),.004,0,2,.08)
    s.at = front.call(0.0,.0835,-.049)
    s.use(s.WOOD,OAK,.25)
    s.slab(s.rectangle(.280,.148,.030,6),.098,.007,.007,0,3,.05)
    s.at = front.call(0.0,.0835,.0475)
    s.use(s.WOOD,WALNUT,.2)
    s.slab(s.rectangle(.254,.124,.020,5),.0045,.0020,0.0,0,2,.05)
    # The loudspeaker behind its cloth.
    s.at = front.call(-.0640,.0835,.0516)
    s.use(s.CLOTH,Color(.34,.245,.125))
    s.slab(s.rectangle(.104,.098,.012,4),.0020,.0005)
    s.use(s.BRASS,YELLOW_BRASS,.35)
    for i in 6:
        s.at = front.call(-.0640+(i-2.5)*.0168,.0835,.0545)
        s.box(Vector3(.0030,.0030,.0980),.0010,2,1,.2,false)
    for edge: float in [1.0,-1.0]:
        s.at = front.call(-.0640,.0835+edge*.0490,.0545)
        s.box(Vector3(.1080,.0036,.0040),.0012,0,1,.2,false)
        s.at = front.call(-.0640+edge*.0525,.0835,.0545)
        s.box(Vector3(.0040,.0036,.0980),.0012,2,1,.2,false)
    # The scale; radio.gd lights it and moves the pointer.
    s.at = front.call(.0630,.1035,.0518)
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.slab(s.rectangle(.1240,.0500,.006,3),.0028,.0010)
    s.at = front.call(.0630,.1035,.0544)
    s.use(s.GLOSS,Color(.016,.012,.009),.9,0.0)
    s.slab(s.rectangle(.1170,.0430,.004,3),.0006,.0002)
    s.use(s.DIAL,Color.WHITE,0.0)
    s.at = front.call(.0630,.0955,.0551)
    s.picture("scale",.1122,.0150)
    s.at = front.call(.0630,.1155,.0551)
    s.use(s.ETCHED,Color.WHITE,.5)
    s.picture("number",.0620,.0119)
    for side: float in [-1.0,1.0]:
        s.at = front.call(.0630+side*.0340,.0480,.0518)
        s.use(s.BRASS,YELLOW_BRASS,.3)
        s.lathe([Vector2(.0190,0),Vector2(.0190,.0012),Vector2(.0165,.0020)],.0004,22)
        s.use(s.GLOSS,Color(.110,.030,.014),.8)
        s.lathe([Vector2(.0155,.0015),Vector2(.0150,.0120),Vector2(.0135,.0150),Vector2(.0100,.0160),Vector2(.0090,.0150),Vector2(0,.0148)],.0008,24)
        s.use(s.BRASS,YELLOW_BRASS,.7)
        s.lathe([Vector2(.0060,.0146),Vector2(.0055,.0162),Vector2(0,.0166)],.0003,14)

func belongings() -> void:
    # Timetable on a board by the window.
    var toward := Vector3(.955,0,-.296).normalized()
    var board := Transform3D(Basis(Vector3.UP.cross(toward),Vector3.UP,toward),Vector3(-.845,1.880,5.965))*moved(Vector3.ZERO,Basis(Vector3.RIGHT,.80))
    s.at = board*moved(Vector3(0,-.010,0))
    s.use(s.WOOD,OAK,.3)
    s.slab(s.rectangle(.232,.330,.012),.009,.0025,.0025,2,2)
    s.at = board*moved(Vector3(.001,0,.012),Basis(Vector3.UP,.012))
    s.use(s.PRINT,Color(.93,.93,.93),.0)
    s.picture("timetable",.1980,.2800,.0006)
    s.at = board*moved(Vector3(-.002,0,.010),Basis(Vector3.UP,-.014))
    s.use(s.PRINT,Color.WHITE,.0)
    s.picture("timetable",.1980,.2800,.0014,.007)
    s.at = board*moved(Vector3(0,.0005,-.142))
    s.use(s.BRASS,YELLOW_BRASS,.5)
    s.box(Vector3(.110,.004,.030),.0015,0,2)
    s.at = board*moved(Vector3(-.050,.0060,-.152),Basis(Vector3.BACK,-PI*.5))
    s.lathe([Vector2(.0055,0),Vector2(.0055,.100)],.0008,10)
    s.at = Transform3D.IDENTITY
    s.use(s.BRASS,YELLOW_BRASS,.1)
    for z: float in [5.880,6.040]: s.tube([Vector3(-1.046,1.735,z),Vector3(-.900,1.760,z-.006),Vector3(-.860,1.852,z-.010)],.0060,.03,8)
    # A thermos with its cup, next to the instruments.
    s.at = moved(Vector3(-.868,TABLE,6.372))
    s.use(s.STEEL,BARE_STEEL,.5)
    s.lathe([Vector2(0,0),Vector2(.0440,0),Vector2(.0440,.0160),Vector2(.0425,.0180)],.0012,30)
    s.use(s.GLOSS,Color(.030,.085,.060),.35)
    s.lathe([Vector2(.0425,.0180),Vector2(.0425,.1720),Vector2(.0415,.1760)],.0010,30)
    s.use(s.STEEL,BARE_STEEL,.5)
    s.lathe([Vector2(.0415,.1760),Vector2(.0400,.1840),Vector2(.0350,.1940),Vector2(.0335,.1980),Vector2(.0335,.2040)],.0010,30)
    s.use(s.GLOSS,Color(.60,.53,.38),.4)
    s.lathe([Vector2(.0350,.2040),Vector2(.0365,.2060),Vector2(.0380,.2560),Vector2(.0365,.2620),Vector2(.0300,.2650),Vector2(0,.2655)],.0012,30)
    s.at = Transform3D.IDENTITY
    s.tube([Vector3(-.868+.036,TABLE+.246,6.372),Vector3(-.868+.060,TABLE+.246,6.366),Vector3(-.868+.060,TABLE+.218,6.366),Vector3(-.868+.036,TABLE+.218,6.372)],.0036,.012,8)
    # Calendar on the left pillar, photograph and the driver's card on the right one and over the door.
    s.at = wall(Vector3(1.0795,2.235,6.190),Vector3.LEFT)
    s.use(s.PRINT,Color(.9,.9,.9),.0)
    s.box(Vector3(.1560,.0040,.2200),.0006,0)
    s.at = wall(Vector3(1.0770,2.235,6.190),Vector3.LEFT)
    s.picture("calendar",.1560,.2206,.0006,.005)
    s.at = wall(Vector3(1.0765,2.338,6.190),Vector3.LEFT)
    screws([Vector2.ZERO],.0045)
    s.at = wall(Vector3(-1.0795,2.235,6.318),Vector3.RIGHT)*moved(Vector3.ZERO,Basis(Vector3.UP,.05))
    s.use(s.PRINT,Color.WHITE,.75)
    s.picture("photo",.1330,.0959,.0012,.004)
    for x: float in [-.058,.058]:
        s.at = wall(Vector3(-1.0795,2.235,6.318),Vector3.RIGHT)*moved(Vector3(x,.0015,-.040))
        s.use(s.BRASS,YELLOW_BRASS,.3)
        s.lathe([Vector2(.0042,0),Vector2(.0036,.0016),Vector2(0,.0030)],.0001,9)
    s.at = Transform3D(Basis(Vector3.LEFT,Vector3.FORWARD,Vector3.DOWN),Vector3(-.470,2.6865,6.6255))
    s.use(s.BRASS,YELLOW_BRASS,.3)
    s.slab(s.rectangle(.2640,.0880,.004,2),.0050,.0015)
    s.at = s.at*moved(Vector3(0,.0050,0))
    s.use(s.PRINT,Color.WHITE,.7)
    s.picture("card",.2480,.0735,.0003)
    screws([Vector2(-.1275,0),Vector2(.1275,0)],.0026)
    jacket()

## The uniform jacket on its hook behind the seat: a bell of cloth in folds, two sleeves, a stand-up collar with red
## piping, brass buttons.
func jacket() -> void:
    var hook := Vector3(-1.0805,2.470,5.190)
    var back := -1.0790 # The wall it hangs against.
    var neck := hook.y-.066
    s.at = Transform3D(Basis(Vector3.BACK,-PI*.5),hook)
    s.use(s.BRASS,YELLOW_BRASS,.5)
    s.lathe([Vector2(.020,0),Vector2(.020,.004),Vector2(.008,.007)],.001,16)
    s.at = Transform3D.IDENTITY
    s.tube([hook+Vector3(.004,0,0),hook+Vector3(.034,-.006,0),hook+Vector3(.040,.024,0)],.0048,.02,8)
    s.at = moved(hook+Vector3(.040,.022,0))
    s.lathe([Vector2(0,-.007),Vector2(.0055,-.005),Vector2(.0078,0),Vector2(.0055,.005),Vector2(0,.007)],.0003,12)
    s.at = Transform3D.IDENTITY
    s.use(s.CLOTH,BLACK)
    s.tube([Vector3(back+.008,neck+.040,hook.z-.018),Vector3(back+.026,hook.y+.002,hook.z),Vector3(back+.008,neck+.040,hook.z+.018)],.0022,.01,6)
    var navy := Color(.058,.080,.140)
    # From the neck down: how far down, half its width, how far it stands off the wall. Shoulders, chest, waist, hem.
    var shape := [[0.0,.050,.062],[.030,.072,.080],[.070,.114,.090],[.110,.144,.094],[.160,.156,.098],[.320,.160,.104],[.460,.150,.100],[.600,.162,.112],[.700,.178,.122]]
    var place := func(turn: float,down: float) -> Vector3: # `turn`: round the front, from the wall to the wall.
        var size := Vector2(shape[-1][1],shape[-1][2])
        for i in range(1,shape.size()):
            if down>shape[i][0]: continue
            var t := smoothstep(shape[i-1][0],shape[i][0],down)
            size = Vector2(lerpf(shape[i-1][1],shape[i][1],t),lerpf(shape[i-1][2],shape[i][2],t))
            break
        var loose := smoothstep(.12,.62,down)
        var fold := (absf(sin(turn*4.1+.7+down*.9))-.62)*.021*loose+(absf(sin(turn*6.7-.5-down*1.7))-.62)*.010*loose
        fold += .007*sin(down*30.0+absf(turn)*6.0)*smoothstep(.45,1.0,absf(turn))*smoothstep(.06,.16,down)*(1.0-loose) # Creases under the arms.
        fold += .0035*smoothstep(-.01,.05,turn) # One half buttoned over the other.
        size += Vector2(fold,fold)
        return Vector3(back+pow(maxf(cos(turn),0.0),.55)*size.y,neck-down+.010*sin(turn*3.0)*loose,hook.z+sin(turn)*size.x)
    s.use(s.CLOTH,navy)
    var rows := []
    for r in 32:
        var row := []
        for c in 61: row.append(place.call(lerpf(-PI*.5,PI*.5,c/60.0),r/31.0*.700))
        rows.append(row)
    s.cloth(rows,Vector2(.55,.70))
    for side: float in [-1.0,1.0]:
        # A sleeve hangs from the round of the shoulder, a little bent at the elbow, and ends in a cuff.
        rows = []
        for r in 31:
            var dome := PI*.5*minf((r+.5)/5.5,1.0)
            var down := maxf(r-5.0,0.0)/25.0
            var thick := lerpf(.058,.041,down)*(1.0+.05*sin(down*34.0)*smoothstep(.25,.5,down)*(1.0-smoothstep(.55,.75,down)))*(1.07 if r>28 else 1.0)
            var middle := Vector3(back+.060+.020*sin(down*2.4),neck-.086-down*.540+.046*cos(dome),hook.z+side*(.144-.056*cos(dome)+.036*sin(down*1.7)))
            var row := []
            for c in 21:
                var turn := TAU*c/20.0
                var crease := 1.0+.10*sin(down*44.0+cos(turn*side+.6)*2.4)*smoothstep(.20,.45,down)*(1.0-smoothstep(.60,.80,down))
                row.append(middle+Vector3(cos(turn)*thick*crease*.82,.010*sin(turn*2.0),sin(turn)*thick*crease)*Vector3(sin(dome),1,sin(dome)))
            rows.append(row)
        s.cloth(rows,Vector2(.30,.56))
    # Collar: its two ends meet in front; the piping runs along its upper edge.
    var edge := []
    for side: float in [-1.0,1.0]:
        rows = []
        for r in 5:
            var up := r/4.0
            var row := []
            for c in 10:
                var turn := PI*.5*c/9.0*side
                var high := lerpf(.050,.040,smoothstep(0.0,.9,cos(turn)))-.010*smoothstep(.22,0.0,absf(turn))
                var size := Vector2(.050,.060)+Vector2(.006,.006)*up
                row.append(Vector3(back+pow(maxf(cos(turn),0.0),.7)*size.y,neck-.004+up*high,hook.z+sin(turn)*size.x+side*.0025))
            if side<0.0: row.reverse()
            rows.push_front(row)
        s.use(s.CLOTH,navy*1.15)
        s.cloth(rows,Vector2(.10,.05),true)
        edge = rows[0]
        s.use(s.CLOTH,CHERRY*.8)
        s.tube(edge,.0017,.004,5,false)
    s.use(s.CLOTH,CHERRY*.8)
    edge = []
    for r in 24: edge.append(place.call(.050,.004+r/23.0*.690)+Vector3(.0012,0,-.0006))
    s.tube(edge,.0014,.004,5,false)
    # Flaps of the breast pockets, and the buttons: each square to the cloth under it.
    var on_cloth := func(turn: float,down: float) -> Transform3D:
        var p: Vector3 = place.call(turn,down)
        var right: Vector3 = ((place.call(turn-.05,down) as Vector3)-(place.call(turn+.05,down) as Vector3)).normalized()
        var below: Vector3 = ((place.call(turn,down+.01) as Vector3)-(place.call(turn,down-.01) as Vector3)).normalized()
        var out := below.cross(right).normalized()
        return Transform3D(Basis(out.cross(below),out,below),p)
    for turn: float in [-.58,.62]:
        s.at = on_cloth.call(turn,.208)
        s.use(s.CLOTH,navy*1.15)
        s.box(Vector3(.078,.0060,.034),.0026,0,2,.05)
        s.at = s.at*moved(Vector3(0,.0030,.007))
        s.use(s.BRASS,YELLOW_BRASS,.4)
        s.lathe([Vector2(.0066,0),Vector2(.0060,.0018),Vector2(.0036,.0030),Vector2(0,.0034)],.0002,12)
    for i in 5:
        s.at = on_cloth.call(.115,.052+i*.122)
        s.use(s.BRASS,YELLOW_BRASS,.4)
        s.lathe([Vector2(.0104,0),Vector2(.0098,.0028),Vector2(.0060,.0050),Vector2(0,.0057)],.0003,14)

## Everything that the code turns or lights.
func moving(around: PackedVector3Array,rays: int) -> void:
    # Each is drawn around its own pivot, with the directions of the tram, in its first position.
    lever("CTRL_traction",Vector3(.666,1.985,6.155),around,rays,func() -> void:
        s.use(s.BRASS,YELLOW_BRASS,.75)
        s.bar([[Vector3(0,.0085,.034),.030],[Vector3(0,.0085,.018),.046],[Vector3(0,.0085,-.018),.048],[Vector3(.004,.0105,-.060),.034],[Vector3(.009,.0165,-.110),.027],[Vector3(.0125,.0200,-.152),.030],[Vector3(.0135,.0200,-.170),.022]],.0125,.0030)
        s.at = moved(Vector3(0,.0140,0))
        s.use(s.BRASS,RED_BRASS,.5)
        s.lathe([Vector2(.0250,0),Vector2(.0250,.0045),Vector2(.0215,.0070)],.001,22)
        s.at = moved(Vector3(0,.0195,0))
        s.use(s.STEEL,BARE_STEEL,.3)
        s.nut(.0165,.0120)
        s.at = moved(Vector3(0,.0315,0))
        s.lathe([Vector2(.0110,0),Vector2(.0095,.0060),Vector2(.0055,.0100),Vector2(0,.0112)],.0004,14)
        s.at = moved(Vector3(.0120,.0255,-.1530))
        s.use(s.BRASS,YELLOW_BRASS,.6)
        s.lathe([Vector2(.0165,0),Vector2(.0165,.0070),Vector2(.0135,.0100)],.0008,18)
        s.use(s.WOOD,WALNUT,1.0)
        s.lathe([Vector2(.0125,.0095),Vector2(.0160,.0150),Vector2(.0170,.0240),Vector2(.0155,.0360),Vector2(.0158,.0480),Vector2(.0185,.0620),Vector2(.0205,.0740),Vector2(.0195,.0850),Vector2(.0140,.0940),Vector2(.0060,.0980),Vector2(0,.0986)],.001,22,true)
        arrow(TABLE+.2857-1.985,.0430,.0615,-.08))
    lever("CTRL_brake",Vector3(-.668,1.923,6.146),around,rays,func() -> void:
        s.use(s.BRASS,YELLOW_BRASS,.75)
        s.bar([[Vector3(0,.0060,.026),.024],[Vector3(0,.0060,.012),.038],[Vector3(0,.0060,-.014),.038],[Vector3(-.004,.0090,-.046),.026],[Vector3(-.0075,.0160,-.078),.020],[Vector3(-.0100,.0205,-.106),.019]],.0115,.0028)
        s.at = moved(Vector3(0,.0110,0))
        s.use(s.STEEL,BARE_STEEL,.3)
        s.nut(.0150,.0110)
        s.at = moved(Vector3(0,.0220,0))
        s.lathe([Vector2(.0100,0),Vector2(.0085,.0055),Vector2(.0050,.0090),Vector2(0,.0100)],.0004,14)
        s.at = moved(Vector3(-.0098,.0207,-.1030),Basis(Vector3.RIGHT,-PI*.5)*Basis(Vector3.BACK,.045))
        s.use(s.BRASS,YELLOW_BRASS,.5)
        s.lathe([Vector2(.0120,0),Vector2(.0135,.0020),Vector2(.0135,.0090),Vector2(.0110,.0110)],.0008,18)
        s.use(s.GLOSS,CHERRY,.9,1.0)
        s.lathe([Vector2(.0105,.0105),Vector2(.0138,.0170),Vector2(.0150,.0300),Vector2(.0142,.0480),Vector2(.0158,.0680),Vector2(.0178,.0850),Vector2(.0168,.0980),Vector2(.0110,.1060),Vector2(0,.1090)],.001,22)
        arrow(TABLE+.2357-1.923,.0285,.0465,.095))
    lever("CTRL_reverser",Vector3(.416,1.687,6.148),around,rays,func() -> void:
        s.use(s.BRASS,YELLOW_BRASS,.7)
        s.lathe([Vector2(.0180,-.0005),Vector2(.0180,.0080),Vector2(.0140,.0120),Vector2(0,.0130)],.001,20)
        s.bar([[Vector3(0,.0040,.014),.014],[Vector3(0,.0070,-.014),.018],[Vector3(0,.0260,-.036),.013],[Vector3(0,.0450,-.048),.012]],.0080,.002)
        s.at = moved(Vector3(0,.0440,-.0475),Basis(Vector3.RIGHT,-.35))
        s.use(s.GLOSS,BLACK,.9)
        s.lathe([Vector2(.0060,0),Vector2(.0075,.0035),Vector2(.0125,.0100),Vector2(.0145,.0180),Vector2(.0125,.0260),Vector2(.0070,.0310),Vector2(0,.0325)],.0006,20))
    lever("CTRL_master",Vector3(-.444,1.739,6.186),around,rays,func() -> void:
        s.use(s.GLOSS,BLACK,.8)
        s.at = moved(Vector3(0,-.0080,0))
        s.lathe([Vector2(.0225,0),Vector2(.0225,.0070),Vector2(.0195,.0110),Vector2(0,.0120)],.001,24)
        s.at = moved(Vector3(0,.0160,0))
        s.box(Vector3(.0120,.0300,.0580),.0050,2,4)
        s.at = moved(Vector3(0,.0312,.0180)) # Away from the driver, where the plate says that the power is off.
        s.use(s.GLOSS,PORCELAIN,.3)
        s.box(Vector3(.0030,.0008,.0160),.0003,2))
    lever("CTRL_wiper",Vector3(.106,1.925,6.704),around,rays,func() -> void:
        s.use(s.STEEL,GREY)
        s.at = moved(Vector3(0,.1445,0))
        s.box(Vector3(.0090,.2890,.0050),.0015,1)
        s.use(s.GLOSS,BLACK)
        s.at = moved(Vector3(-.0015,.3320,.0060),Basis(Vector3.BACK,.195))
        s.box(Vector3(.0110,.2120,.0100),.0020,1))
    for which: String in DIALS:
        var long: float = DIALS[which][1]*.80
        needle("NEEDLE_"+which,DIALS[which],.0265,[[-.34*long,.0062],[-.20*long,.0050],[0.0,.0052],[.55*long,.0036],[.93*long,.0016],[long,.0004]],.0095)
    needle("CLOCK_hour",CLOCK_AT,.0245,[[-.012,.0050],[0.0,.0056],[.026,.0062],[.0345,.0004]],.0)
    needle("CLOCK_minute",CLOCK_AT,.0265,[[-.014,.0040],[0.0,.0044],[.038,.0042],[.0500,.0004]],.0)
    needle("CLOCK_second",CLOCK_AT,.0285,[[-.016,.0016],[0.0,.0014],[.0515,.0006]],.0042,CHERRY)
    lever("GATE",GATE,around,rays,gate)
    # The radio's pointer moves in the case that radio() has built.
    var set_ := Node3D.new()
    set_.name = "RADIO"
    set_.transform = RADIO
    scene.add_child(set_)
    set_.owner = scene
    s = sheet(5)
    s.use(s.HAND,CHERRY,0.0,0.0)
    s.box(Vector3(.0016,.0190,.0016),.0005)
    hang(s,"NEEDLE_radio",set_,Vector3(.063,.0915,.0570))

func lever(name: String,place: Vector3,around: PackedVector3Array,rays: int,draw: Callable) -> void:
    s = sheet(hash(name))
    draw.call()
    var near := PackedVector3Array()
    for p in around: near.append(p-place)
    s.bake(near,rays)
    hang(s,name,scene,place)

## The arrow that a handle turns right over the numbers, `low` from its place, around a boss as wide as `boss`. The handle
## itself stands so much higher that from the seat it seems to point past them. Its knob hangs aside by the angle `aside`.
func arrow(low: float,boss: float,tip: float,aside: float) -> void:
    s.use(s.GLOSS,BLACK,.6)
    s.at = moved(Vector3(0,low+.0005,0))
    s.lathe([Vector2(boss,0),Vector2(boss+.0035,.0003),Vector2(boss+.0035,.0030),Vector2(boss,.0036)],.0006,36)
    s.at = moved(Vector3(0,low+.0017,0),Basis(Vector3.UP,aside))
    s.bar([[Vector3(0,0,-boss-.002),.0134],[Vector3(0,0,-tip),.0012]],.0024,.0005)

## Flat hands that turn about the axis of `dial`, which is [where across, how wide]; they point up when not turned.
## The shader gets the dial's width as the polish: the glass over the hand is domed just like that over the dial.
func needle(name: String,dial: Array,out: float,path: Array,cap: float,colour := BLACK) -> void:
    s = sheet(3)
    s.at = Transform3D(Basis(Vector3.LEFT,Vector3.FORWARD,Vector3.DOWN),Vector3.ZERO)
    s.use(s.HAND,colour,dial[1]-.0068,0.0)
    s.fresh(.05)
    var first := s.points.size()
    for spot: Array in path:
        for side: float in [-1.0,0.0,1.0]:
            s.add(Vector3(side*spot[1]*.5,.0006 if side==0.0 else 0.0,-spot[0]),Vector3(side*.35,1,0).normalized(),Vector2(side,spot[0]))
    s.grid(first,path.size(),3)
    if cap>0.0: s.lathe([Vector2(cap,-.0010),Vector2(cap,.0016),Vector2(cap*.6,.0032),Vector2(0,.0036)],.0004,18)
    for i in s.points.size():
        s.shade.append(0.0)
        s.sky.append(.30)
    hang(s,name,scene,panel(dial[0],DIAL_Y,out).origin,TILT)

## What surrounds the cab, roughly, for the light: floor, ceiling, walls with their windows open, and the saloon behind.
func shell() -> PackedVector3Array:
    var boxes := [
        [-1.2,1.2,1.0,1.095,-7.0,6.75],[-1.2,1.2,2.99,3.05,-7.0,6.75], # Floor and ceiling.
        [-1.1,1.1,1.0,1.83,6.72,6.75],[-1.1,1.1,2.62,3.0,6.72,6.75],[.93,1.2,1.8,2.62,6.40,6.70],[-1.2,-.93,1.8,2.62,6.40,6.70],
        [-.63,.05,1.11,1.81,4.827,4.833], # The heart of the wall behind the driver: nothing of this may stand in front of what is shaded.
        [-1.14,-1.085,1.0,1.80,-7.0,6.5],[-1.14,-1.085,2.60,3.0,-7.0,6.5],[1.085,1.14,1.0,1.62,-7.0,6.5],[1.085,1.14,2.50,3.0,-7.0,6.5],
        [-1.14,-1.085,1.8,2.6,6.27,6.45],[-1.14,-1.085,1.8,2.6,5.10,5.34],[1.085,1.14,1.6,2.5,6.09,6.45],[1.085,1.14,1.6,2.5,4.75,5.17],
    ]
    for i in 9:
        boxes.append([-1.14,-1.085,1.8,2.6,4.06-i*1.16,4.06-i*1.16+.16])
        boxes.append([1.085,1.14,1.6,2.5,3.78-i*1.02,3.78-i*1.02+.16])
    var out := PackedVector3Array()
    for b: Array in boxes:
        var lo := Vector3(b[0],b[2],b[4])
        var hi := Vector3(b[1],b[3],b[5])
        for axis in 3:
            for side in 2:
                var a := lo
                if side==1: a[axis] = hi[axis]
                var i := (axis+1)%3
                var j := (axis+2)%3
                var p1 := a; p1[i] = hi[i]
                var p2 := p1; p2[j] = hi[j]
                var p3 := a; p3[j] = hi[j]
                out.append_array([a,p1,p2,a,p2,p3])
    return out
