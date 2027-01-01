shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;
// Any shader that samples the screen makes a browser wait for the GPU in every frame. Here a bead
// shows what a drop really does, the view upside down: bright sky below, dark street above.
vec3 behind(vec2 screen, vec2 bead, float wet) {
    vec3 sky=mix(vec3(.80,.85,.87),vec3(.46,.54,.64),wet);
    return sky*mix(.45,1.6,smoothstep(-.12,.12,bead.y));
}
#include "res://rain_glass.gdshaderinc"
