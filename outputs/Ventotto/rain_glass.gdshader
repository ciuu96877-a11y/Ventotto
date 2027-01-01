shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;
uniform sampler2D scene_color : hint_screen_texture, filter_linear;
vec3 behind(vec2 screen, vec2 bead, float wet) { return texture(scene_color,screen).rgb; }
#include "res://rain_glass.gdshaderinc"
