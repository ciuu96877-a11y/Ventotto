shader_type spatial;
// Hair, brows and lashes: person.gdshader with transparency.
render_mode cull_disabled, depth_prepass_alpha;
#include "res://headlight.gdshaderinc"
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
void fragment() {
    vec4 texel=texture(atlas,UV);
    ALBEDO=texel.rgb;
    // The shadow map looks at far mipmaps, where the hair would be full of holes.
    ALPHA=IN_SHADOW_PASS?step(.5,texel.a):texel.a;
    ROUGHNESS=COLOR.b;
    EMISSION=headlight_on((INV_VIEW_MATRIX*vec4(VERTEX,1.0)).xyz,mat3(INV_VIEW_MATRIX)*NORMAL,mat3(INV_VIEW_MATRIX)*VIEW,ALBEDO,1.0);
}
