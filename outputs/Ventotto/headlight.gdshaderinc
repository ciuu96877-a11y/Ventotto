#ifndef HEADLIGHT_PAINTED
#define HEADLIGHT_PAINTED
// The tram's headlight for the browser. For every kind of lamp that reaches a thing one more version of its shader is
// built, which there takes seconds. So the surfaces work this light out themselves, just as Godot does for a real one.
global uniform mat4 tram_inverse; // From the world into the tram.
global uniform float headlight; // 1 while it burns.
global uniform float headlight_painted; // 1 in the browser, 0 where a real lamp shines: see shine_ahead() in main.gd.

// The light that a surface throws back, for its EMISSION. `world`, `normal` and `to_eye` are in the world.
vec3 headlight_on(vec3 world, vec3 normal, vec3 to_eye, vec3 colour, float roughness) {
    vec3 to = vec3(0.0,1.42,6.98)-(tram_inverse*vec4(world,1.0)).xyz;
    float far = length(to);
    to /= far;
    vec3 n = mat3(tram_inverse)*normal;
    vec3 v = mat3(tram_inverse)*to_eye;
    float reach = max(1.0-pow(far/32.0,4.0),0.0);
    float edge = min((1.0+to.z)/(1.0-cos(radians(33.0))),1.0);
    float lit = max(dot(n,to),0.0);
    vec3 middle = normalize(to+v);
    float a = roughness*roughness;
    float facing = clamp(dot(n,middle),0.0,1.0);
    float grains = a/(1.0-facing*facing*(1.0-a*a));
    float fresnel = .04+.96*pow(1.0-clamp(dot(to,middle),0.0,1.0),5.0);
    float seen = max(dot(n,v),.0001);
    float glare = grains*grains*fresnel*.5/mix(2.0*lit*seen,lit+seen,a);
    vec3 light = vec3(1.0,.723,.352)*1.22*headlight*headlight_painted*reach*reach*(1.0-edge)/far*lit*(colour+glare);
    // Godot lays a lamp with shadows over the finished picture, and so it looks brighter on dark things. `under` is a guess at that picture.
    vec3 under = colour*.4+.015;
    return pow(pow(under,vec3(.4545))+pow(light,vec3(.4545)),vec3(2.2))-under;
}
#endif
