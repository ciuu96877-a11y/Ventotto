extends RefCounted
## Who boards where in this shift, where they get off, and which of them make a scene.
## A "slot" is a regular passenger in boarding order; GROUP says which slots belong to which stop.
## A leg has the number of the stop it leads to, which is main.gd's next_stop while driving it.

const GROUP := [0,3,5,8,11,15,17,20,22,22] # First slot of each stop.
const SIZE := 22
const BABUSIA := 8 # Index in main.gd's CAST of the only grandmother...
const DIDUS := 11 # ...and of the only grandfather.
const WOMEN := [1,3,4,6,9,12,14,16,18,20] # The other women in CAST; everyone else there is a man.
const WAIT := 3 # A scene starts at most this many legs after its passenger has boarded.
const OFF_BY := [4,6,8] # Where the first, second and third to make a scene have got off at the latest.

var order: Array[int] = [] # Slot -> index in CAST.
var rides: Array[int] = [] # Slot -> stop where they get off.
var roles := {} # Slot -> "grandmother" (runs after the tram), "grandfather" (wants off early), "drunk" or "fare" (no ticket).
var calls := {} # Scene "drunk", "fare" or "grandma" -> the leg it starts on, earliest first.
var first_leg := 1 # The first leg that may have a scene.

## Every shift is different; a number always gives the same one.
func deal(number := -1) -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = number if number>=0 else randi()
    var hers := rng.randi_range(1,6)
    var his := rng.randi_range(1,5)
    if his>=hers: his += 1
    # The grandmother comes last, so that the others already wait when she runs up.
    roles = {GROUP[hers+1]-1:"grandmother",rng.randi_range(GROUP[his],GROUP[his+1]-1):"grandfather"}

    # Every way to put the scenes on three legs; `place` is the grandmother's among them.
    # The leg on which the grandfather calls out is left to him.
    var ways := []
    for a in range(first_leg,OFF_BY[0]):
        for b in range(a+1,OFF_BY[1]):
            for c in range(b+1,OFF_BY[2]):
                if his+1 in [a,b,c]: continue
                for place in 3:
                    var aboard: int = [a,b,c][place]-hers
                    if aboard>0 and aboard<=WAIT: ways.append([a,b,c,place])
    var way: Array = ways[rng.randi_range(0,ways.size()-1)]
    var scenes := ["drunk","fare"] if rng.randi_range(0,1)==0 else ["fare","drunk"]
    scenes.insert(way[3],"grandma")
    calls = {}
    for n in 3: calls[scenes[n]] = way[n]
    for which: String in ["drunk","fare"]:
        var leg: int = calls[which]
        var slots := range(GROUP[maxi(0,leg-WAIT)],GROUP[leg]).filter(func(slot: int) -> bool: return not roles.has(slot))
        roles[slots[rng.randi_range(0,slots.size()-1)]] = which

    var people: Array[int] = []
    for index in SIZE:
        if index!=BABUSIA and index!=DIDUS: people.insert(rng.randi_range(0,people.size()),index)
    # The drunk was recorded with a man's voice, the passenger without a ticket with a woman's.
    var cast := {"grandmother":BABUSIA,"grandfather":DIDUS}
    for index in people: cast["fare" if index in WOMEN else "drunk"] = index
    people.erase(cast["drunk"])
    people.erase(cast["fare"])
    order.clear()
    rides.clear()
    for slot in SIZE:
        order.append(cast[roles[slot]] if roles.has(slot) else people.pop_back())
        rides.append(mini(GROUP.size()-2,stop_of(slot)+rng.randi_range(1,3)))
    rides[roles.find_key("grandfather")] = his+2 # He will ask to be let out a stop earlier.
    # After the scene has begun its passenger rides on for one or two whole legs: there is a stop to put
    # them off at and time to keep a promise. Even if the driver ignores them they are gone in time for
    # the next scene, which then begins a little later.
    var gone := 0
    for n in 3:
        gone = mini(maxi(way[n],gone+1)+rng.randi_range(1,2),OFF_BY[n])
        rides[roles.find_key("grandmother" if scenes[n]=="grandma" else scenes[n])] = gone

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

## The last stop to which a cast member can ride as an extra passenger from `stop`:
## before the one where they board as a regular, or the terminus when that is over.
func free_until(index: int,stop: int) -> int:
    var own := stop_of(order.find(index))
    return own-1 if own>stop else GROUP.size()-2

func save() -> Dictionary:
    return {"order":order.duplicate(),"rides":rides.duplicate(),"roles":roles.duplicate(),"calls":calls.duplicate()}

func restore(data: Dictionary) -> void:
    order.assign(data.order)
    rides.assign(data.rides)
    roles = data.roles.duplicate()
    calls = data.calls.duplicate()
