extends Node3D
## The radio on the driver's desk. T or a click goes to the next station and, after the last one, switches it off.

# Name, frequency on the dial, and tracks: file in assets/radio and title. A station with a fourth item is sold in the shop under that id.
const STATIONS := [
    ["Хвиля Погулянки","98.4",[["shchedryk","Щедрик"],["kolomyika","Коломийка"]]],
    ["Тиха колія","101.2",[["night_run","Нічний рейс"],["rain_on_glass","Дощ на склі"]]],
    ["Рейка FM","104.7",[["last_tram","Останній трамвай"],["square_dance","Площа танцює"]]],
    ["Джаз-депо","92.1",[["coffee_swing","Кава на Вірменській"],["empty_tram_blues","Блюз порожнього вагона"]],"jazz"],
]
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
var needle: Node3D # On the scale. The set itself belongs to the cab: assets/import/cab_parts.gd builds it.

func setup(owner_game: Node3D) -> void:
    game = owner_game
    needle = game.cab.cabin.find_child("NEEDLE_radio",true,false)
    transform = needle.get_parent_node_3d().transform # The sound comes from where the set stands.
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
    game.cab.glow(2,on())
    needle.position.x = .063+(remap(float(STATIONS[station][1]),90.0,107.0,-.05,.05) if on() else -.05)
