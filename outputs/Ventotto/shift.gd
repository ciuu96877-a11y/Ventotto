extends Node
## The driver's shift as a whole: where the money came from, what is already safe in the wallet,
## the report at the end, and carrying on from the last stop after a crash.

const Events = preload("res://passenger_events.gd")
const CRASH_FINE := 50
const CRASH_RATING := 10
const REPORT_AFTER := 2.5 # Seconds from the doors closing at the terminus, so a banner can be read first.
const ENDINGS := {"finished":"Рейс завершено","derailed":"Схід з рейок","beaten":"Водій постраждав у бійці"}
const SOURCES := {"ticket":"Квитки","tip":"Чайові","timetable":"За розклад","fine":"Штрафи"}
# Variables of main.gd and passenger_events.gd that go on after a crash as they were.
const KEPT := ["boarded","delivered","rain","rain_target","puddles","weather_left","voice_enabled"]
const KEPT_EVENTS := ["cash","reputation","encountered"]

static var carry := {} # Filled before the scene reloads to continue an interrupted shift; empty for a new one.

var game: Node3D
var ledger := {"ticket":0,"tip":0,"timetable":0,"fine":0} # This shift's money by source; fines are negative.
var wallet := 0 # Saved between shifts and spent in the shop.
var banked := 0 # How much of this shift's cash is already in the wallet.
var best := 0 # The most a finished shift has earned so far.
var record := false # This shift has just beaten it.
var crashes := 0
var resumed := false # This shift goes on after a crash.
var ending := "" # One of ENDINGS once the shift is over.
var road_time := 0.0 # The clock at that moment: the world behind the report does not stop.
var report_in := REPORT_AFTER
var opened := false # The report is on screen and takes the keys.
var layer: Control
var reason: Label
var heading: Label
var note: Label
var total: Label
var sources: VBoxContainer
var facts: VBoxContainer
var awards: Label
var main_button: Button
var other_button: Button

func setup(owner_game: Node3D) -> void:
    game = owner_game
    var career := ConfigFile.new()
    career.load(Events.career_file)
    # Pay earned before the wallet existed is not lost.
    wallet = maxi(0,int(career.get_value("career","wallet",career.get_value("career","total_income",0))))
    best = int(career.get_value("career","best_cash",0))
    build()

## Called by begin_run() for a new shift and for one carried over a crash.
func begin() -> void:
    if carry.is_empty(): return
    var kept := carry
    carry = {}
    resumed = true
    for what: String in KEPT: game.set(what,kept[what])
    for what: String in KEPT_EVENTS: game.encounters.set(what,kept[what])
    ledger = kept.ledger
    banked = game.encounters.cash
    crashes = kept.crashes
    game.clock = kept.clock
    game.next_stop = kept.next_stop
    game.distance = game.Route.STOPS[maxi(0,game.next_stop-1)]
    game.move_vehicle()
    game.roster.restore(kept.roster)
    game.achievements.restore(kept.achievements)
    game.timetable.restore(kept.timetable)
    if game.next_stop>0: game.timetable.depart()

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
    career.set_value("career","best_cash",best)
    career.save(Events.career_file)

func tick(dt: float) -> void:
    if not game.finished or game.paused or report_in<=0.0: return
    if ending.is_empty(): end("finished")
    report_in -= dt
    if report_in<=0.0: open_report()

## Closes the books of the shift.
func end(how: String) -> void:
    ending = how
    road_time = game.clock
    if how=="derailed": crashes += 1
    bank()
    if how=="finished" and game.encounters.cash>best:
        best = game.encounters.cash
        record = true
        store()

## The shift cannot go on: `how` is "derailed" or "beaten".
func interrupt(how: String) -> void:
    if opened: return
    end(how)
    open_report()

## The stop ahead once the shift goes on. A stop where the doors are open already counts as served.
func stop_ahead() -> int:
    return game.next_stop+int(game.doors_open and game.next_stop<game.Route.STOPS.size()-1)

## The same shift from the last stop: the fine is paid and everyone who was aboard has walked away.
func resume() -> void:
    var events: Node = game.encounters
    events.reputation = maxi(0,events.reputation-CRASH_RATING)
    pay("fine",-CRASH_FINE)
    bank()
    var kept := {"ledger":ledger,"crashes":crashes,"clock":road_time,"next_stop":stop_ahead(),
        "roster":game.roster.save(),"achievements":game.achievements.save(),"timetable":game.timetable.save()}
    for what: String in KEPT: kept[what] = game.get(what)
    for what: String in KEPT_EVENTS: kept[what] = events.get(what)
    game.restart_run(kept)

## Keys while the report is open. Returns true when nobody else should get the key.
func key(code: int) -> bool:
    match code:
        KEY_ENTER:
            if ending=="finished": game.restart_run()
            else: resume()
        KEY_N: game.restart_run()
        KEY_ESCAPE:
            if ending=="finished": close_report()
        KEY_R: return ending!="derailed" # The wreck can still be seen from outside.
    return true

func open_report() -> void:
    if ending.is_empty(): end("finished") # Enter came before the first tick after the doors closed.
    report_in = 0.0
    opened = true
    game.achievements.watch() # Whatever this very moment has earned goes into the report too.
    fill()
    game.ui.hud.hide()
    layer.show()
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close_report() -> void:
    opened = false
    layer.hide()
    game.ui.hud.show()
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## The shop takes the report's place and gives it back, with the wallet recounted.
func visit_shop() -> void:
    game.shop.open_window(open_report)
    layer.visible = not game.shop.opened

func build() -> void:
    var ui: CanvasLayer = game.ui
    layer = Control.new()
    ui.add_child(layer)
    layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var dim := ColorRect.new()
    dim.color = Color("#161923a9")
    layer.add_child(dim)
    dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var middle := CenterContainer.new()
    layer.add_child(middle)
    middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var window: PanelContainer = ui.card(middle)
    window.add_theme_stylebox_override("panel",ui.style(Color("#222b3af5"),16,24,18))
    var content: VBoxContainer = ui.col(window,12)
    reason = ui.text("РЕЙС ПЕРЕРВАНО",14,ui.ALERT,true)
    content.add_child(reason)
    heading = ui.text("",30,ui.WHITE,true)
    content.add_child(heading)
    note = paragraph(content,ui.FAINT)
    content.add_child(HSeparator.new())
    var halves: HBoxContainer = ui.row(content,36)
    var money: VBoxContainer = ui.col(halves,3)
    money.custom_minimum_size.x = 250
    money.add_child(ui.text("ЗАРОБЛЕНО ЗА РЕЙС",12,ui.AMBER,true))
    total = ui.text("",32,ui.WHITE,true)
    money.add_child(total)
    sources = ui.col(money,3)
    facts = ui.col(halves,5)
    facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    content.add_child(HSeparator.new())
    awards = paragraph(content,ui.WHITE)
    main_button = button(content)
    main_button.pressed.connect(key.bind(KEY_ENTER))
    var others: HBoxContainer = ui.row(content,10)
    other_button = button(others)
    other_button.pressed.connect(func(): key(KEY_ESCAPE if ending=="finished" else KEY_N))
    var shop_button := button(others)
    shop_button.text = "Крамниця"
    shop_button.pressed.connect(visit_shop)
    layer.hide()

func paragraph(parent: Control,tint: Color) -> Label:
    var label: Label = game.ui.text("",15,tint)
    label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    label.custom_minimum_size.x = 620
    parent.add_child(label)
    return label

func button(parent: Control) -> Button:
    var made: Button = game.ui.menu_button("")
    made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    made.focus_mode = Control.FOCUS_NONE # Enter is always the main button, whatever was clicked last.
    parent.add_child(made)
    return made

func line(parent: Control,caption: String,value: String,size := 15) -> Label:
    var ui: CanvasLayer = game.ui
    var pair: HBoxContainer = ui.row(parent,8)
    var name: Label = ui.text(caption,size,ui.FAINT)
    name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    pair.add_child(name)
    var figure: Label = ui.text(value,size,ui.WHITE,true)
    pair.add_child(figure)
    return figure

func hryvnias(amount: int) -> String:
    return ("−%d грн" if amount<0 else "%d грн") % absi(amount)

func fill() -> void:
    var events: Node = game.encounters
    var table: Node = game.timetable
    var over := ending=="finished"
    reason.visible = not over
    heading.text = ENDINGS[ending]
    note.visible = not over
    note.text = ("Резервний трамвай чекає на зупинці «%s»." if ending=="derailed" else "Лікар оглянув вас, трамвай чекає на зупинці «%s».") % game.Route.NAMES[maxi(0,stop_ahead()-1)]
    if not game.onboard.is_empty(): note.text += "\nПасажири пішли пішки."
    for list: Node in [sources,facts]:
        for child in list.get_children(): child.free()
    total.text = hryvnias(events.cash)
    for kind: String in SOURCES:
        if ledger[kind]!=0: line(sources,SOURCES[kind],hryvnias(ledger[kind]),14)
    line(facts,"Довезено пасажирів","%d з %d" % [game.delivered,game.boarded])
    line(facts,"Репутація","%d / 100" % events.reputation)
    if table.arrived>0: line(facts,"Зупинки за розкладом","%d з %d" % [table.on_time,table.arrived])
    line(facts,"Час у дорозі","%d хв %02d с" % [int(road_time)/60,int(road_time)%60])
    if crashes>0: line(facts,"Аварії",str(crashes))
    if record: line(facts,"Найкращий рейс","Новий рекорд!").modulate = game.ui.AMBER
    elif best>0: line(facts,"Найкращий рейс",hryvnias(best))
    line(facts,"У гаманці",hryvnias(wallet))
    var fresh: Array[String] = game.achievements.run_new
    awards.text = "Нові досягнення: "+"  ·  ".join(PackedStringArray(fresh)) if not fresh.is_empty() else "Нових досягнень немає"
    awards.text += "\nУсього досягнень: %d / %d" % [game.achievements.earned.size(),game.achievements.LIST.size()]
    main_button.text = "Новий рейс · Enter" if over else "Продовжити · −%d грн, −%d репутації · Enter" % [CRASH_FINE,CRASH_RATING]
    other_button.text = "Оглянутися · Esc" if over else "Новий рейс · N"
