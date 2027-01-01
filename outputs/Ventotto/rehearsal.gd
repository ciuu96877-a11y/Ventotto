extends Node
## Draws once, before the first picture is shown, everything that can turn up later: rain and puddles, the street from
## outside, the headlight, a person under every kind of lamp. The shader of each is built when it is drawn for the first
## time, and for a browser that is long enough to stop the tram for seconds. Behind the loading screen nobody notices.
const EYES := [[Vector3(-6.0,3.4,21.0),Vector3(1.0,.8,0.0)],[Vector3(0.0,2.3,5.7),Vector3(0.0,1.6,30.0)]] # From where to where, in tram space: in front of the tram, and the driver's seat.
const PLACES := [Vector3(0.0,.9,0.0),Vector3(1.7,.2,7.6),Vector3(2.5,.2,13.0),Vector3(4.0,.2,-13.0)] # Under the lamps, by the headlight, in its beam, in daylight.
static var played := false # After a new shift in the same window everything is ready.
var game: Node3D

func setup(owner_game: Node3D) -> void:
    game = owner_game
    set_process(not played)

func _process(_dt: float) -> void:
    set_process(false)
    play()

## The settings ask for it too: another quality level needs other versions of the shaders, and one stop in the menu is
## better than many on the way.
func play() -> void:
    if DisplayServer.get_name()=="headless": return
    played = true
    var before := get_viewport().get_camera_3d()
    var eye := Camera3D.new()
    game.add_child(eye)
    eye.far = game.view.far
    eye.make_current()
    var crowd: Array[Node3D] = []
    for place: Vector3 in PLACES: crowd.append(game.make_person(0,game.vehicle.to_global(place)))
    game.beam.visible = not OS.has_feature("web")
    game.weather.set_weather(1.0,1.0)
    for shot: Array in EYES:
        eye.look_at_from_position(game.vehicle.to_global(shot[0]),game.vehicle.to_global(shot[1]))
        game.weather.update_weather(0.0,eye,false,true)
        game.mirror._process(0.0)
        for node: Node3D in game.find_children("*","Node3D",true,false): node.force_update_transform()
        RenderingServer.force_draw(false)
    for person in crowd: person.queue_free()
    eye.queue_free()
    before.make_current()
    game.shine_ahead()
    game.weather.update_weather(0.0,before,false,true)
    game.weather.set_weather(game.rain,game.puddles)
