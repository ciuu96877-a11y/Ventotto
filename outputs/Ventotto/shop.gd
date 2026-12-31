extends Node
## «Крамниця»: tram liveries, bells, things for the cab and a radio station, bought with the wallet in shift.gd.

var game: Node3D
var opened := false

func setup(owner_game: Node3D) -> void:
    game = owner_game

func owns(_id: String) -> bool:
    return false

## Puts whatever has been bought and chosen to work.
func apply() -> void:
    pass

## Name of the current bell in game.sounds.
func bell() -> String:
    return "bell"

## `back` is called when the window closes, so the shift report can open the shop over itself.
func open_window(_back := Callable()) -> void:
    pass

func close_window() -> void:
    pass
