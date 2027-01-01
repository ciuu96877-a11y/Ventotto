shader_type spatial;
// Skin, clothes, shoes and eyes of a person, packed by assets/import/pack_people.gd.
// Vertex colour: red = cloth, blue = roughness.
render_mode cull_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bumps : hint_normal, filter_linear_mipmap, repeat_disable;
uniform vec3 dye : source_color = vec3(1.0);
void fragment() {
    ALBEDO=texture(atlas,UV).rgb*mix(vec3(1.0),dye,COLOR.r);
    NORMAL_MAP=texture(bumps,UV).rgb;
    ROUGHNESS=COLOR.b;
}
