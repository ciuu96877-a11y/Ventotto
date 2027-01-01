shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never;
// Any shader that samples the screen makes a browser wait for the GPU in every frame. Here a bead
// shows what a drop really does, the view upside down: bright sky below, dark street above.
#include "res://street_light.gdshaderinc"
vec3 behind(vec2 screen, vec2 bead, float wet) {
    vec3 sky=mix(vec3(.70,.77,.82),vec3(.58,.62,.65),dusk);
    vec3 street=mix(vec3(.24,.22,.19),vec3(.10,.105,.11),dusk);
    return mix(street,sky,smoothstep(-.35,.45,bead.y))*(1.0-.25*dot(bead,bead));
}
#include "res://rain_glass.gdshaderinc"
