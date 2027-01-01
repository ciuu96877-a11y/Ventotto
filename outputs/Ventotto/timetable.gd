extends Node
## The timetable: how long each leg may take, the bonus for being on time and the price of being very late.

# Seconds from closing the doors at one stop to opening them at the next. Each is 1.25 times what a simulated driver
# needs, plus 10, rounded up to 5. That driver works the game's own levers, never exceeds operating_limit(), brakes
# at 0.7 m/s2 for curves, red lights and F, and here has wet rails and the worst luck with the lights: 155, 162,
# 190, 188, 161, 209, 183 and 218 s. So neither rain nor a red light costs the bonus, and three quarters of the
# speed limit are enough to earn it. Work the numbers out again after changing stops, limits, curves or physics.
const PLAN := [205,215,250,245,215,275,240,285]
const BONUS := 10
const HURRY := 15 # The time turns amber for these last seconds.
const FORGIVEN := 45 # Seconds of delay that cost nothing but the bonus.
const LATE_RATING := 2 # Reputation lost for a longer delay.
const READING := 2.0 # Seconds the verdict has to be on screen to be read.

var game: Node3D
var arrived := 0 # Stops reached during this shift, not counting the first one.
var on_time := 0 # Of those, reached in time.
var late := 0 # Of those, reached so late that it cost reputation.
var running := false # On the way between two stops.
var left := 0.0 # Seconds until the planned arrival; below zero when late.
var verdict := "" # What the player is told about the last arrival...
var unread := 0.0 # ...and for how long it still has to be shown.

func setup(owner_game: Node3D) -> void:
    game = owner_game

## The doors have closed and the tram may go; game.next_stop is already the stop ahead.
func depart() -> void:
    left = PLAN[game.next_stop-1]
    running = true

## The doors have opened at game.next_stop.
func arrive() -> void:
    if not running: return # At the first stop no leg has been run yet.
    running = false
    arrived += 1
    var delay := behind()
    if delay<=0:
        on_time += 1
        game.shift.pay("timetable",BONUS)
        verdict = "Вчасно! +%d грн" % BONUS
    elif delay<=FORGIVEN or game.preferences.tutorial: # A beginner following the guide loses nothing.
        verdict = "Запізнення %s · без премії" % minutes(delay)
    else:
        late += 1
        game.encounters.reputation = maxi(0,game.encounters.reputation-LATE_RATING)
        verdict = "Запізнення %s · репутація −%d" % [minutes(delay),LATE_RATING]
    unread = READING
    game.notify(verdict)

func tick(dt: float) -> void:
    var talking: bool = game.encounters.interacting
    # Dealing with a passenger does not cost the timetable.
    if running and not talking and game.encounters.phase!="help": left -= dt
    # Another notice may cover the verdict, and none are visible during a talk: show it again until it has been read.
    if unread>0.0 and not talking:
        if game.notice_left<=0.0: game.notify(verdict)
        elif game.route_log==verdict: unread -= dt

## Whole seconds behind the plan, the same number the HUD shows; below zero while there is time.
func behind() -> int:
    return -ceili(left)

func minutes(seconds: int) -> String:
    return "%d:%02d" % [seconds/60,seconds%60]

## Added to the «Наступна зупинка» line of the HUD.
func text() -> String:
    if not running: return ""
    return "  ·  "+("−" if behind()>0 else "")+minutes(absi(behind()))

func tint() -> Color:
    if not running or behind()<-HURRY: return Color.WHITE
    return game.ui.ALERT if behind()>0 else game.ui.AMBER

func save() -> Dictionary:
    return {"arrived":arrived,"on_time":on_time,"late":late}

func restore(data: Dictionary) -> void:
    arrived = data.arrived
    on_time = data.on_time
    late = data.late
