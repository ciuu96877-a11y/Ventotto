extends RefCounted
## Who boards where in this shift, where they get off, and which of them make a scene.
## A "slot" is a regular passenger in boarding order; GROUP says which slots belong to which stop.

const GROUP := [0,3,5,8,11,15,17,20,22,22] # First slot of each stop.
const SIZE := 22
const BABUSIA := 8 # Index in main.gd's CAST of the only grandmother...
const DIDUS := 11 # ...and of the only grandfather.

var order: Array[int] = [] # Slot -> index in CAST.
var rides: Array[int] = [] # Slot -> stop where they get off.
var roles := {} # Slot -> "grandmother" (runs after the tram), "grandfather" (wants off early), "drunk" or "fare" (no ticket).
var calls := {} # Scene "drunk", "fare" or "grandma" -> value of main.gd's next_stop from which it may start.

func deal() -> void:
    order.clear()
    rides.clear()
    for slot in SIZE:
        order.append(slot)
        rides.append(mini(GROUP.size()-2,stop_of(slot)+1+slot%3))
    roles = {8:"grandmother",11:"grandfather",2:"drunk",4:"fare"}
    calls = {"drunk":1,"fare":2,"grandma":4}

func stop_of(slot: int) -> int:
    for stop in GROUP.size()-1:
        if slot<GROUP[stop+1]: return stop
    return GROUP.size()-2

func role(slot: int) -> String:
    return roles.get(slot,"")

## Cast members due at the stops from `first` up to but not including `last`.
func due(first: int,last: int) -> Array[int]:
    var out: Array[int] = []
    for slot in range(GROUP[mini(first,GROUP.size()-1)],GROUP[mini(last,GROUP.size()-1)]): out.append(order[slot])
    return out

func save() -> Dictionary:
    return {"order":order.duplicate(),"rides":rides.duplicate(),"roles":roles.duplicate(),"calls":calls.duplicate()}

func restore(data: Dictionary) -> void:
    order.assign(data.order)
    rides.assign(data.rides)
    roles = data.roles.duplicate()
    calls = data.calls.duplicate()
