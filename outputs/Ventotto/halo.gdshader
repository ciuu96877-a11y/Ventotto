shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;
// The glow that hangs around a street lamp in wet air: a soft disc that always faces the eye.
#include "res://street_light.gdshaderinc"
varying flat float strength;

void vertex() {
    vec3 middle = MODEL_MATRIX[3].xyz;
    vec3 look = middle-CAMERA_POSITION_WORLD;
    float away = length(look);
    middle -= look/away*min(1.1,away*.5); // A little nearer, so that the wall behind does not cut it.
    float size = mix(1.5,3.0,rain_falling)*(1.0+away*.012);
    vec3 p = middle+(INV_VIEW_MATRIX[0].xyz*(UV.x-.5)+INV_VIEW_MATRIX[1].xyz*(.5-UV.y))*size*2.0;
    strength = dusk*mix(.35,1.0,rain_falling)*smoothstep(1.5,5.0,away)*exp(-away*.011);
    VERTEX = (inverse(MODEL_MATRIX)*vec4(p,1.0)).xyz;
    if (strength<.004) VERTEX = vec3(0.0);
}

void fragment() {
    float r = length(UV*2.0-1.0);
    float glow = max(1.0-r,0.0);
    ALBEDO = LAMP*(glow*glow*glow*.42+exp(-r*r*55.0)*.6)*strength;
}
