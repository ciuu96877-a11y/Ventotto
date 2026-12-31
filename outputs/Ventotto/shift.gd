extends Node
## The driver's shift as a whole: where the money came from, what is already safe in the wallet,
## the report at the end, and carrying on from the last stop after a crash.

const Events = preload("res://passenger_events.gd")
const CRASH_FINE := 50
const CRASH_RATING := 10

static var carry := {} # Filled before the scene reloads to continue an interrupted shift; empty for a new one.

var game: Node3D
var ledger := {"ticket":0,"tip":0,"timetable":0,"fine":0} # This shift's money by source; fines are negative.
var wallet := 0 # Saved between shifts and spent in the shop.
var banked := 0 # How much of this shift's cash is already in the wallet.
var resumed := false # This shift goes on after a crash.
var opened := false # The report is on screen and takes the keys.

func setup(owner_game: Node3D) -> void:
    game = owner_game
    var career := ConfigFile.new()
    career.load(Events.career_file)
    # Pay earned before the wallet existed is not lost.
    wallet = maxi(0,int(career.get_value("career","wallet",career.get_value("career","total_income",0))))

## Called by begin_run() for a new shift and for one carried over a crash.
func begin() -> void:
    pass

## Every change of the shift's cash goes through here.
func pay(kind: String,amount: int) -> void:
    game.encounters.cash += amount
    ledger[kind] += amount

## Puts what has been earned since the last time into the wallet, so closing the game loses nothing.
func bank() -> void:
    var fresh: int = game.encounters.cash-banked
    if fresh==0: return
    banked = game.encounters.cash
    wallet = maxi(0,wallet+fresh)
    store()

func spend(amount: int) -> bool:
    if amount>wallet: return false
    wallet -= amount
    store()
    return true

func store() -> void:
    var career := ConfigFile.new()
    career.load(Events.career_file)
    career.set_value("career","wallet",wallet)
    career.save(Events.career_file)

## The shift cannot go on: `reason` is "derailed" or "beaten".
func interrupt(_reason: String) -> void:
    bank()
    game.ui.show_failure()
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

## Keys while the report is open. Returns true when the key was used.
func key(_code: int) -> bool:
    return false

func tick(_dt: float) -> void:
    pass
