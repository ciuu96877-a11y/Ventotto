extends Node
## «Крамниця»: tram liveries, bells, things for the cab and a radio station, bought with the wallet in shift.gd.
## What is owned and what is in use is kept in career.cfg, section [shop].

const Events = preload("res://passenger_events.gd")
const Souvenirs = preload("res://souvenirs.gd")

const GROUPS := {"livery":"ФАРБУВАННЯ","bell":"ДЗВІНОК","cab":"У КАБІНУ","radio":"РАДІО"}
enum {GROUP,NAME,PRICE,ABOUT,BODY,UPPER,SOUND=BODY}
# Id -> group, name, price in hryvnias, what it is; then the body and upper colours of a livery, or a bell's file in assets/scenery.
const GOODS := {
    "yellow":["livery","Жовтий",0,"Рідні кольори вагона 1565.",Color("#e2a324"),Color("#e5d8b8")],
    "blue":["livery","Синьо-жовтий",250,"Як у міських трамваїв Львова.",Color("#1f4f9c"),Color("#ecc355")],
    "cherry":["livery","Вишневий",300,"Темна вишня й вершки, давня класика.",Color("#701522"),Color("#eee0c0")],
    "emerald":["livery","Смарагдовий",350,"Зелений, як дерева на Погулянці.",Color("#12694a"),Color("#e6dfc4")],
    "night":["livery","Нічний",500,"Синій, як небо над Ратушею вночі.",Color("#18213f"),Color("#9fb0cc")],
    "festive":["livery","Святковий",700,"Білий із золотом, для урочистих днів.",Color("#f1ece0"),Color("#d9a93e")],
    "plain":["bell","Звичайний",0,"З ним вагон вийшов із депо.","bell"],
    "double":["bell","Подвійний дзвінок",120,"Два швидкі удари поспіль.","bell_double"],
    "town_hall":["bell","Дзвін ратуші",180,"Низький і довгий, як на вежі.","bell_town_hall"],
    "melody":["bell","Мелодія",260,"Чотири ноти «Щедрика».","bell_melody"],
    "flag":["cab","Прапорець",100,"Синьо-жовтий, на підставці."],
    "flowers":["cab","Квіти",150,"Маки, волошки й ромашки у вазочці."],
    "lion":["cab","Левеня",350,"Бронзове. Лев — символ Львова."],
    "jazz":["radio","Станція «Джаз-депо»",400,"Свінг і блюз на 92.1. Вмикати — T."],
}
# The shop's own views: the eye and what it looks at in tram space, and the vertical angle.
const OUTSIDE := [Vector3(5.5,1.4,12.7),Vector3(-.2,1.66,2.4),42.5] # Low enough to pass under the sign with the stop's name.
const DESK := [Vector3(.03,2.46,5.12),Vector3(-.03,1.98,6.47),54.0]
const ASIDE := .245 # The window covers the left of the screen: the views are centred this part of its width further right.
const SLATE := Color("#46536b") # Buttons that cost nothing.
const CALM := 500 # Milliseconds after a click in which another one in the same place is taken for its double.

## A little tram in the two colours of a livery.
class Swatch extends Control:
    var body: Color
    var upper: Color

    func _draw() -> void:
        draw_rect(Rect2(4,1,38,3),Color("#494c4e"))
        draw_rect(Rect2(2,4,42,14),upper)
        for i in 4: draw_rect(Rect2(5.5+i*9.3,7,7,8),Color("#293842"))
        draw_rect(Rect2(1,18,44,10),body)
        for x in [12.0,34.0]: draw_circle(Vector2(x,29),3.6,Color("#0f141d"))

var game: Node3D
var opened := false
var owned := {} # Keys are the ids of what has been bought.
var chosen := {"livery":"yellow","bell":"plain"} # One of each is always in use.
var placed := {} # Keys are the ids of the things standing in the cab.
var pointed := "" # The row under the mouse shows itself on the tram...
var tried := "" # ...and one that was clicked goes on doing so after the mouse has left it.
var paints := {"Giallo ocra":[],"Avorio":[]} # Body and upper materials of tram.glb.
var things: Node3D
var eye: Camera3D
var before: Camera3D # Whose view it was when the shop opened.
var calm_until := 0
var calm_row := "" # Where the last click was; "" stands for the button that opened the shop.
var on_close := Callable()
var open_button: Button
var screen: CanvasLayer
var purse: Label
var list: ScrollContainer
var rows := {}

func setup(owner_game: Node3D) -> void:
    game = owner_game
    remember()
    for id: String in GOODS:
        if GOODS[id][GROUP]=="bell": game.sounds[GOODS[id][SOUND]] = load("res://assets/scenery/%s.wav" % GOODS[id][SOUND])
    things = Souvenirs.new()
    game.cab.add_child(things)
    things.setup(game)
    eye = Camera3D.new()
    game.vehicle.add_child(eye)
    open_button = game.ui.menu_button("")
    game.ui.shop_slot.add_child(open_button)
    open_button.pressed.connect(open_window)
    build_window()
    game.ui.menu.visibility_changed.connect(refresh)
    refresh()

## Reads the career file. Whatever in it is unknown, damaged or not paid for is left out.
func remember() -> void:
    var career := ConfigFile.new()
    career.load(Events.career_file)
    for id in saved_list(career,"owned"): owned[id] = true
    for id in saved_list(career,"cab"):
        if owned.has(id) and GOODS[id][GROUP]=="cab": placed[id] = true
    for group: String in chosen:
        var id: Variant = career.get_value("shop",group,"")
        if id is String and owns(id) and GOODS[id][GROUP]==group: chosen[group] = id

func saved_list(career: ConfigFile,key: String) -> Array:
    var saved: Variant = career.get_value("shop",key,[])
    return saved.filter(func(id): return id is String and GOODS.has(id)) if saved is Array else []

func store() -> void:
    var career := ConfigFile.new()
    career.load(Events.career_file)
    career.set_value("shop","owned",owned.keys())
    career.set_value("shop","cab",placed.keys())
    for group: String in chosen: career.set_value("shop",group,chosen[group])
    career.save(Events.career_file)

func owns(id: String) -> bool:
    return owned.has(id) or (GOODS.has(id) and GOODS[id][PRICE]==0)

## Puts whatever has been bought and chosen to work.
func apply() -> void:
    for mesh: MeshInstance3D in game.model.find_children("*","MeshInstance3D",true,false):
        if mesh.mesh==null: continue
        for surface in mesh.mesh.get_surface_count():
            var material := mesh.get_active_material(surface)
            for paint: String in paints:
                if material is StandardMaterial3D and material.resource_name.begins_with(paint) and not paints[paint].has(material): paints[paint].append(material)
    dress()

## Name of the current bell in game.sounds.
func bell() -> String:
    return GOODS[chosen.bell][SOUND]

## The tram and the cab show what is in use, and on top of it whatever the player is looking at in the list.
func dress() -> void:
    var seen := pointed if pointed!="" else tried
    var livery: String = seen if seen!="" and GOODS[seen][GROUP]=="livery" else chosen.livery
    # The materials outlive the scene when a new shift reloads it, so both colours are always set.
    for material: StandardMaterial3D in paints["Giallo ocra"]: material.albedo_color = GOODS[livery][BODY]
    for material: StandardMaterial3D in paints["Avorio"]: material.albedo_color = GOODS[livery][UPPER]
    var standing := placed.duplicate()
    if seen!="" and not owned.has(seen): standing[seen] = true
    things.arrange(standing)
    if seen!="": look(GOODS[seen][GROUP]=="livery")
    for id: String in rows: rows[id].line.self_modulate.a = 1.0 if id==seen else 0.0

func point_at(id: String) -> void:
    if not opened: return
    pointed = id
    dress()

## Shows the tram from the platform or the desk from the driver's seat. Out on the line a wall may stand where
## the outside eye would be, so there the player keeps their own view for that one.
func look(outside: bool) -> void:
    var own: bool = not game.derailed and not game.encounters.interacting and not (outside and game.driving and not game.finished)
    if own:
        var shot: Array = OUTSIDE if outside else DESK
        var near := .05
        var height := 2.0*near*tan(deg_to_rad(shot[2])*.5)
        eye.set_frustum(height,Vector2(-ASIDE*height*16.0/9.0,0),near,game.view.far)
        eye.look_at_from_position(game.vehicle.to_global(shot[0]),game.vehicle.to_global(shot[1]))
        eye.make_current()
    else:
        before.make_current()
    # From outside the driver is whole; over the desk his own body would be in the way.
    game.driver.visible = outside or not own
    game.driver.set_exterior(outside if own else game.third_person)

## What the button of a row says and whether it can be pressed.
func offer(id: String) -> Array:
    var price: int = GOODS[id][PRICE]
    var missing: int = price-game.shift.wallet
    if not owns(id): return ["Бракує %d грн" % missing,false] if missing>0 else ["Купити · %d грн" % price,true]
    match GOODS[id][GROUP]:
        "cab": return ["Прибрати" if placed.has(id) else "Поставити",true]
        "radio": return ["Куплено",false]
    return ["Обрати",true] if chosen[GOODS[id][GROUP]]!=id else ["Обрано",false]

func press(id: String) -> void:
    if Time.get_ticks_msec()<calm_until and calm_row in ["",id]: return
    calm_until = Time.get_ticks_msec()+CALM
    calm_row = id
    use(id)

## Buys a thing, which also puts it to work, or switches between what is already owned.
func use(id: String) -> void:
    var group: String = GOODS[id][GROUP]
    var fresh := not owns(id)
    if fresh:
        if not game.shift.spend(GOODS[id][PRICE]): return
        owned[id] = true
    if group=="cab":
        if fresh or not placed.has(id): placed[id] = true
        else: placed.erase(id)
    elif chosen.has(group):
        chosen[group] = id
    tried = ""
    store()
    if group=="bell": game.sound(bell())
    refresh()
    dress()

func refresh() -> void:
    open_button.text = "Крамниця · %d грн" % game.shift.wallet
    purse.text = "У гаманці %d грн" % game.shift.wallet
    for id: String in rows:
        var button: Button = rows[id].button
        var says := offer(id)
        var fresh := not owns(id)
        button.text = says[0]
        button.disabled = not says[1]
        if rows[id].fresh!=fresh:
            rows[id].fresh = fresh
            paint_button(button,game.ui.AMBER if fresh else SLATE,Color("#273142") if fresh else game.ui.WHITE)
            button.add_theme_color_override("font_disabled_color",game.ui.FAINT if fresh else game.ui.GREEN)
        # While the button says how much is missing, the price stands by the name.
        rows[id].title.text = GOODS[id][NAME]+("  ·  %d грн" % GOODS[id][PRICE] if fresh and button.disabled else "")

func paint_button(button: Button,fill: Color,ink: Color) -> void:
    for state in ["normal","hover","pressed","disabled"]:
        var tint := fill.lightened(.14) if state=="hover" else (Color(fill,0) if state=="disabled" else fill)
        button.add_theme_stylebox_override(state,game.ui.style(tint,8,10,4,false))
        if state!="disabled": button.add_theme_color_override("font_color" if state=="normal" else "font_%s_color" % state,ink)
    button.add_theme_color_override("font_focus_color",ink)

func build_window() -> void:
    var ui: CanvasLayer = game.ui
    screen = CanvasLayer.new()
    screen.layer = ui.layer+1
    add_child(screen)
    var space := Control.new()
    screen.add_child(space)
    space.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var window: PanelContainer = ui.card(space,Color("#222b3af5"))
    window.add_theme_stylebox_override("panel",ui.style(Color("#222b3af5"),16,20,16))
    ui.anchor(window,Control.PRESET_TOP_LEFT,32,32,612,688)
    window.mouse_filter = Control.MOUSE_FILTER_STOP
    var content: VBoxContainer = ui.col(window,10)
    var header: HBoxContainer = ui.row(content,10)
    var title: Label = ui.text("КРАМНИЦЯ",27,ui.WHITE,true)
    title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    header.add_child(title)
    purse = ui.text("",18,ui.AMBER,true)
    header.add_child(purse)
    list = ScrollContainer.new()
    list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    list.size_flags_vertical = Control.SIZE_EXPAND_FILL
    content.add_child(list)
    # The wheel moves the rows under a pointer that stands still.
    list.get_v_scroll_bar().value_changed.connect(func(_to: float): get_viewport().update_mouse_cursor_state.call_deferred())
    var shelves: VBoxContainer = ui.col(list,0) # No gaps, or the tram would flash its own colours between two rows.
    shelves.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for group: String in GROUPS:
        var heading: Label = ui.text(GROUPS[group],13,ui.AMBER,true)
        heading.custom_minimum_size.y = 26
        heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
        shelves.add_child(heading)
        for id: String in GOODS:
            if GOODS[id][GROUP]==group: add_row(shelves,id)
    var back: Button = ui.menu_button("Повернутися · Esc")
    content.add_child(back)
    back.pressed.connect(close_window)
    screen.hide()

func add_row(shelves: VBoxContainer,id: String) -> void:
    var ui: CanvasLayer = game.ui
    var line: PanelContainer = ui.card(shelves)
    line.add_theme_stylebox_override("panel",ui.style(Color("#3a465c"),8,8,6,false))
    line.mouse_filter = Control.MOUSE_FILTER_PASS # The wheel still reaches the list.
    line.mouse_entered.connect(point_at.bind(id))
    line.mouse_exited.connect(point_at.bind(""))
    line.gui_input.connect(func(event: InputEvent):
        if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
            tried = id
            dress()
    )
    var parts: HBoxContainer = ui.row(line,10)
    if GOODS[id][GROUP]=="livery":
        var swatch := Swatch.new()
        swatch.body = GOODS[id][BODY]
        swatch.upper = GOODS[id][UPPER]
        swatch.custom_minimum_size = Vector2(46,34)
        swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
        parts.add_child(swatch)
    var words: VBoxContainer = ui.col(parts,0)
    words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var title: Label = ui.text("",16,ui.WHITE,true)
    words.add_child(title)
    words.add_child(ui.text(GOODS[id][ABOUT],13,ui.FAINT))
    if GOODS[id][GROUP]=="bell":
        var listen: Button = ui.menu_button("Послухати")
        row_button(listen,parts,92)
        paint_button(listen,SLATE,ui.WHITE)
        listen.pressed.connect(func(): game.sound(GOODS[id][SOUND]))
    var button: Button = ui.menu_button("")
    row_button(button,parts,148)
    button.pressed.connect(press.bind(id))
    rows[id] = {"line":line,"title":title,"button":button,"fresh":null}

func row_button(button: Button,parts: HBoxContainer,width: float) -> void:
    button.custom_minimum_size = Vector2(width,32)
    button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    button.add_theme_font_size_override("font_size",14)
    button.mouse_filter = Control.MOUSE_FILTER_PASS # Pointing at a button is pointing at its row.
    parts.add_child(button)

## `back` is called when the window closes, so the shift report can open the shop over itself.
func open_window(back := Callable()) -> void:
    if opened: return
    opened = true
    on_close = back
    calm_until = Time.get_ticks_msec()+CALM
    calm_row = ""
    before = get_viewport().get_camera_3d()
    list.scroll_vertical = 0
    refresh()
    game.ui.hide() # The menu with its veil, the HUD or the report: all come back as they were.
    screen.show()
    look(true)

func close_window() -> void:
    if not opened: return
    opened = false
    pointed = ""
    tried = ""
    dress()
    screen.hide()
    game.ui.show()
    before.make_current()
    game.driver.show()
    game.driver.set_exterior(game.third_person)
    if on_close.is_valid(): on_close.call()
