extends Node
## Small things that make the ride feel physical: coins, rail joints, a slight jolt of the view.
## The sounds are made by art/ride_sounds.py. Its children are the players of these sounds and nothing else.

const JOINT := 15.0 # Metres of rail from one joint to the next.
const AXLES := [4.66,3.04,-3.04,-4.66] # Metres ahead of the middle of the tram, as in rail_dynamics.gd: BOGIE_HALF ± AXLE_SPACING / 2.
const SLOWEST := 10.0/3.6 # Up to this speed in m/s the joints are neither heard nor felt.
const FASTEST := 50.0/3.6 # From this one on the jolt does not grow.
const UNDER := -6.0 # The clack against the rolling sound: heard under it, never on top.
const JOLT := .003 # How far the eyes dip, metres...
const JOLT_TIME := .1 # ...and for how long, seconds.
const COINS := -21.0 # Loudness; a little quieter than the click of a lever.

var game: Node3D
var offset := Vector3.ZERO # Added to the driver's eyes in tram space.
var clack: AudioStreamPlayer
var purses: Array[AudioStreamPlayer] = []
var purse := 0
var rail_under: Array[int] = [0,0,0,0] # Number of the rail each axle is on.
var jolt := 0.0
var jolt_left := 0.0 # From 1 to 0 while a jolt lasts.

func setup(owner_game: Node3D) -> void:
    game = owner_game
    clack = speaker("joint")
    for i in 3: purses.append(speaker("coins_%d" % (i+1)))

## A player per sound: giving a player another stream would cut off what it still plays.
func speaker(sound: String) -> AudioStreamPlayer:
    var out := AudioStreamPlayer.new()
    out.stream = load("res://assets/scenery/%s.wav" % sound)
    out.max_polyphony = 2
    add_child(out)
    return out

func silent() -> bool:
    return game.paused or not game.driving or game.derailed or game.finished

## A passenger has just paid.
func coins() -> void:
    if silent(): return
    purse = (purse+randi_range(1,purses.size()-1))%purses.size() # Never the same sound twice running.
    purses[purse].pitch_scale = randf_range(.95,1.06)
    purses[purse].volume_db = COINS+randf_range(-2.0,0.0)
    purses[purse].play()

func tick(dt: float) -> void:
    if silent():
        # Stopped rather than paused: writing stream_paused restarts sounds in the browser.
        for player: AudioStreamPlayer in get_children():
            if player.playing: player.stop()
        jolt_left = 0.0
        offset = Vector3.ZERO
        return
    var speed := absf(game.velocity)
    for axle in AXLES.size():
        var rail := floori((game.distance+AXLES[axle])/JOINT)
        if rail==rail_under[axle]: continue
        rail_under[axle] = rail
        if speed>SLOWEST: cross_joint(axle,speed)
    jolt_left = maxf(0.0,jolt_left-dt/JOLT_TIME)
    offset.y = -jolt*sin(PI*jolt_left)

## The front wheels pass right under the driver; the rear ones are quieter and hardly felt.
func cross_joint(axle: int,speed: float) -> void:
    var near := axle<2
    clack.pitch_scale = randf_range(.97,1.03)*(1.0 if axle%2==0 else .92)
    clack.volume_db = game.audio_roll.volume_db+UNDER-(0.0 if near else 3.0)
    clack.play()
    jolt = JOLT*clampf(inverse_lerp(SLOWEST,FASTEST,speed),0.0,1.0)*(1.0 if near else .35)
    jolt_left = 1.0
