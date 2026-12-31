extends Node
## The timetable: how long each leg may take, the bonus for being on time and the price of being very late.

var game: Node3D
var arrived := 0 # Stops reached during this shift, not counting the first one.
var on_time := 0 # Of those, reached in time.
var late := 0 # Of those, reached so late that it cost reputation.

func setup(owner_game: Node3D) -> void:
    game = owner_game

## The doors have closed and the tram may go; game.next_stop is already the stop ahead.
func depart() -> void:
    pass

## The doors have opened at game.next_stop.
func arrive() -> void:
    pass

func tick(_dt: float) -> void:
    pass

## Added to the «Наступна зупинка» line of the HUD.
func text() -> String:
    return ""

func tint() -> Color:
    return Color.WHITE

func save() -> Dictionary:
    return {"arrived":arrived,"on_time":on_time,"late":late}

func restore(data: Dictionary) -> void:
    arrived = data.arrived
    on_time = data.on_time
    late = data.late
