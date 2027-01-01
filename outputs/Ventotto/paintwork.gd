extends Node
## The outside of the tram: swaps the plain materials of tram.glb for the worn enamel of tram.gdshader.
## The shop paints it in other colours.
const PARTS := {"Giallo ocra":0,"Avorio":1,"Tetto in tela":2,"Acciaio brunito":3} # As tram.gdshader numbers them.
var materials := {} # Name of the old material -> the new one.

func setup(game: Node3D) -> void:
    for node: MeshInstance3D in game.model.find_children("*","MeshInstance3D",true,false):
        for surface in node.mesh.get_surface_count():
            var old := node.get_active_material(surface) as StandardMaterial3D
            if old==null: continue
            for name: String in PARTS:
                if not old.resource_name.begins_with(name): continue
                if not materials.has(name): materials[name] = worn(name,old.albedo_color)
                node.set_surface_override_material(surface,materials[name])

func worn(name: String,colour: Color) -> ShaderMaterial:
    var material := ShaderMaterial.new()
    material.resource_name = name
    material.shader = load("res://tram.gdshader")
    material.set_shader_parameter("part",PARTS[name])
    material.set_shader_parameter("paint",colour)
    material.set_shader_parameter("worn",load("res://assets/surfaces/worn.jpg"))
    material.set_shader_parameter("worn_relief",load("res://assets/surfaces/worn_relief.png"))
    material.set_shader_parameter("grain",load("res://assets/surfaces/noise.png"))
    return material

func repaint(body: Color,upper: Color) -> void:
    materials["Giallo ocra"].set_shader_parameter("paint",body)
    materials["Avorio"].set_shader_parameter("paint",upper)
