extends SceneTree
## Saves the finished city as outputs/Ventotto/web_world.scn. The browser build loads it instead of building it.
## Run after every change to route.gd, street_kit.gd, street_tree.gd or the .glb files of the street. Shaders are
## referred to by name, so a change in their text alone does not need it:
##   godot --path outputs/Ventotto --script <full path to this file>
## A window opens for a moment. With --headless the batches would be saved empty.

const FILE := "res://web_world.scn"

func _initialize() -> void:
    if DisplayServer.get_name()=="headless":
        printerr("Run this without --headless.")
        quit(1)
        return
    var city: Node3D = load("res://route.gd").new()
    city.name = "City"
    root.add_child(city)
    city.setup()
    for node in city.find_children("*","",true,false): node.owner = city # Only nodes with an owner are saved.
    var scene := PackedScene.new()
    scene.pack(city)
    var error := ResourceSaver.save(scene,FILE,ResourceSaver.FLAG_COMPRESS)
    print("%s: %s, %d nodes, %.1f MB" % [FILE,error_string(error),city.get_child_count(),FileAccess.get_file_as_bytes(FILE).size()/1e6])
    quit(error)
