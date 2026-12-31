extends Node
## Small things that make the ride feel physical: coins, rail joints, a slight jolt of the view.

var game: Node3D
var offset := Vector3.ZERO # Added to the driver's eyes in tram space.

func setup(owner_game: Node3D) -> void:
    game = owner_game

## A passenger has just paid.
func coins() -> void:
    pass

func tick(_dt: float) -> void:
    pass
