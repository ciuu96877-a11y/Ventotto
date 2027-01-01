shader_type sky;
// The sky over the city: a clear day with drifting clouds closes into a low dark ceiling when it pours.
// The light of the street comes from here too, so for that the houses on both sides are painted in.
#include "res://street_light.gdshaderinc"
uniform sampler2D grain : filter_linear_mipmap, repeat_enable; // Four independent noises, see art/street_textures.py.
uniform float wet = 0.0; // 0 a clear day, 1 a downpour. Not the global one: only a change here redraws the light of the sky.

float billow(vec2 p) {
    return texture(grain,p*.036).a*.60+texture(grain,p*.105+.31).r*.28+texture(grain,p*.34+.7).g*.12;
}

void sky() {
    vec3 to = EYEDIR;
    vec3 clear = air(to,wet);
    // Clouds lie on a plane far above, so they crowd together towards the horizon.
    vec2 p = to.xz/(max(to.y,0.0)+.12)*1.25+vec2(.010,.006)*weather_time;
    float depth = billow(p);
    float from = mix(.50,.12,wet);
    float cover = smoothstep(from,from+mix(.26,.5,wet),depth);
    float lit = clamp((depth-billow(p+SUN.xz*.45))*2.6+.55,0.0,1.0);
    vec3 cloud = mix(mix(vec3(.50,.56,.63),vec3(1.06,1.02,.95),lit),mix(vec3(.335,.370,.405),vec3(.72,.755,.78),lit*.55+depth*.45),wet);
    COLOR = mix(clear,cloud,cover*smoothstep(.0,.20,to.y)*.94);
    if (AT_CUBEMAP_PASS) {
        // Looking away from the sun one sees the walls that it shines on.
        float sunny = smoothstep(-.25,.75,dot(normalize(to.xz+1e-5),-normalize(SUN.xz)));
        vec3 wall = mix(mix(vec3(.20,.185,.17),vec3(.86,.70,.50),sunny),vec3(.27,.275,.27),wet);
        vec3 road = mix(vec3(.36,.32,.27),vec3(.20,.21,.22),wet);
        COLOR = mix(mix(road,wall,smoothstep(-.06,.06,to.y)),COLOR,smoothstep(.34,.70,to.y));
        COLOR *= mix(2.3,2.9,wet); // How a camera would expose it; the energy of ambient light does nothing for a sky.
    } else {
        COLOR += vec3(9.0,7.6,5.6)*smoothstep(.99988,.99995,dot(to,SUN))*(1.0-wet)*(1.0-cover);
        COLOR = mix(COLOR,mix(vec3(.27,.255,.23),vec3(.20,.21,.22),wet),smoothstep(-.06,-.35,to.y));
    }
}
