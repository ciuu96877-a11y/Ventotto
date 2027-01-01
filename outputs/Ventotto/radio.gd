extends Node3D
## The radio on the driver's desk. T or a click goes to the next station and, after the last one, switches it off.

# Name, frequency on the dial, and tracks: file in assets/radio and title. A station with a fourth item is sold in the shop under that id.
const STATIONS := [
    ["Хвиля Погулянки","98.4",[["shchedryk","Щедрик"],["kolomyika","Коломийка"]]],
    ["Тиха колія","101.2",[["night_run","Нічний рейс"],["rain_on_glass","Дощ на склі"]]],
    ["Рейка FM","104.7",[["last_tram","Останній трамвай"],["square_dance","Площа танцює"]]],
    ["Джаз-депо","92.1",[["coffee_swing","Кава на Вірменській"],["empty_tram_blues","Блюз порожнього вагона"]],"jazz"],
]
const PLACE := Vector3(-.44,1.992,6.455) # On top of the instrument case, to the driver's right.
const LOUDNESS := -7.0
const DUCK := -13.0 # While somebody speaks the music steps back.
const TUNING := .45 # Seconds of noise between stations.

var game: Node3D
var station := -1
var track := 0
var gain := 0.0 # From the «Радіо» slider in the settings.
var quiet := 0.0
var held := false
var time_left := 0.0
var tuning_left := 0.0
var start_from := 0.0
var on_air: Array[float] = [] # Where each station's programme is now: they keep playing while not listened to.
var music: AudioStreamPlayer3D
var hiss: AudioStreamPlayer3D
var dial: StandardMaterial3D
var digits: Label3D
var needle: MeshInstance3D

func setup(owner_game: Node3D) -> void:
    game = owner_game
    position = PLACE
    rotation.y = PI-.42 # Turned towards the driver.
    build()
    music = speaker()
    hiss = speaker()
    hiss.stream = load("res://assets/radio/tuning.mp3")
    for i in STATIONS.size(): on_air.append(randf()*110.0)
    show_dial()

func speaker() -> AudioStreamPlayer3D:
    var out := AudioStreamPlayer3D.new()
    out.unit_size = 1.6
    out.max_db = 0.0
    out.max_distance = 45.0
    out.attenuation_filter_cutoff_hz = 9000.0
    add_child(out)
    return out

func block(size: Vector3,at: Vector3,color: Color,metal := 0.0,rough := .6) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    var shape := BoxMesh.new()
    shape.size = size
    node.mesh = shape
    var paint := StandardMaterial3D.new()
    paint.albedo_color = color
    paint.metallic = metal
    paint.roughness = rough
    node.material_override = paint
    node.position = at
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(node)
    return node

## A small valve set of the tram's own age: walnut case, cloth grille, lit dial and two brass knobs.
func build() -> void:
    block(Vector3(.27,.135,.10),Vector3(0,.0675,0),Color("#5a3822"),0.0,.42)
    block(Vector3(.28,.012,.11),Vector3(0,.141,0),Color("#6d4629"),0.0,.38)
    block(Vector3(.118,.096,.004),Vector3(-.066,.068,.051),Color("#a98d5f"),0.0,.95)
    for i in 5: block(Vector3(.118,.004,.006),Vector3(-.066,.032+i*.018,.053),Color("#4a2d1b"),0.0,.5)
    var glass := block(Vector3(.112,.046,.004),Vector3(.063,.090,.051),Color("#2a2119"),0.0,.25)
    dial = glass.material_override
    needle = block(Vector3(.0022,.017,.002),Vector3(.063,.075,.054),Color("#c8402a"))
    digits = Label3D.new()
    digits.font_size = 48
    digits.pixel_size = .00046
    digits.outline_size = 0
    digits.modulate = Color("#3a2410")
    digits.position = Vector3(.063,.097,.0545)
    add_child(digits)
    for side in [-1.0,1.0]:
        var knob := block(Vector3.ONE,Vector3(.063+side*.034,.036,.058),Color("#b98f45"),.75,.35)
        var turned := CylinderMesh.new()
        turned.top_radius = .0125
        turned.bottom_radius = .014
        turned.height = .016
        turned.radial_segments = 20
        turned.rings = 1
        knob.mesh = turned
        knob.rotation.x = PI*.5

func on() -> bool:
    return station>=0

func title() -> String:
    return STATIONS[station][2][track][1] if on() else ""

func available(which: int) -> bool:
    return STATIONS[which].size()<4 or game.shop.owns(STATIONS[which][3])

## To the next station, passing over what has not been bought; past the last one the set switches off.
func next() -> void:
    station += 1
    while station<STATIONS.size() and not available(station): station += 1
    music.stop()
    if station>=STATIONS.size():
        station = -1
        tuning_left = 0.0
        hiss.stop()
        show_dial()
        game.notify("Радіо вимкнено")
        return
    # Join the programme wherever it has got to, as on a real radio.
    tuning_left = TUNING
    hiss.play()
    show_dial()
    var length := programme(station)
    var at := fposmod(on_air[station],length)
    track = 0
    while at>=duration(station,track):
        at -= duration(station,track)
        track += 1
    if duration(station,track)-at<6.0: at = 0.0 # Not worth joining the last seconds of a tune.
    start_from = at
    game.notify("Радіо %s · «%s» — «%s»" % [STATIONS[station][1],STATIONS[station][0],title()])

func stream(which: int,index: int) -> AudioStream:
    return load("res://assets/radio/%s.mp3" % STATIONS[which][2][index][0])

func duration(which: int,index: int) -> float:
    return stream(which,index).get_length()

func programme(which: int) -> float:
    var total := 0.0
    for i in STATIONS[which][2].size(): total += duration(which,i)
    return total

func play_track(from: float) -> void:
    music.stream = stream(station,track)
    time_left = duration(station,track)-from
    music.volume_db = LOUDNESS+gain+quiet
    music.play(from)

func someone_speaks() -> bool:
    return game.announcements.playing or game.encounters.voice_player.playing or game.encounters.interacting

func tick(dt: float) -> void:
    var now_held: bool = game.paused or not game.driving
    if now_held!=held:
        # Only on a change: in the browser every call restarts the sound from a fresh copy of the whole tune.
        held = now_held
        music.stream_paused = held
        hiss.stream_paused = held
    if held: return
    for i in on_air.size(): on_air[i] += dt
    if not on(): return
    if game.derailed:
        fall_silent()
        return
    quiet = move_toward(quiet,DUCK if someone_speaks() else 0.0,dt*30.0)
    var level := LOUDNESS+gain+quiet
    if not is_equal_approx(level,music.volume_db):
        music.volume_db = level
        hiss.volume_db = level
    if tuning_left>0.0:
        tuning_left -= dt
        if tuning_left<=0.0: play_track(start_from)
        return
    time_left -= dt
    if time_left<=0.0:
        track = (track+1)%STATIONS[station][2].size()
        play_track(0.0)

## The crash knocks the set dead: a burst of noise and silence.
func fall_silent() -> void:
    station = -1
    tuning_left = 0.0
    music.stop()
    hiss.play()
    show_dial()

func show_dial() -> void:
    dial.emission_enabled = on()
    dial.albedo_color = Color("#e8b867") if on() else Color("#2a2119")
    dial.emission = Color("#f0a848")
    dial.emission_energy_multiplier = .85
    digits.text = STATIONS[station][1] if on() else ""
    needle.position.x = .063+(remap(float(STATIONS[station][1]),90.0,107.0,-.05,.05) if on() else -.05)
