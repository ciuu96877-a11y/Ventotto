shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;
// A drop is a small lens: through it one sees the street upside down and very small.
uniform sampler2D scene_color : hint_screen_texture, filter_linear;
vec3 behind(vec2 screen, vec2 bead, float wet) { return texture(scene_color,clamp(screen-bead*vec2(.10,.16),.01,.99)).rgb*1.12; }
#include "res://rain_glass.gdshaderinc"
