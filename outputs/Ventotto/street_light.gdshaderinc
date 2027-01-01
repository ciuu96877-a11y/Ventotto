#ifndef STREET_LIGHT
#define STREET_LIGHT
// What the surfaces of the city share: the weather, the colours of the sky, the street lamps, the shade under
// the tram and a cheap reflection of the street. Places are given as the street sees them: metres across from
// the middle of the track, up, and along it (modulo STREET, so that a half float can hold it).
global uniform float weather_time;
global uniform float rain_falling; // Rain right now, 0..1.
global uniform float wetness; // Damp on everything under the sky, 0..1.
global uniform float puddle_level; // Water lying on the ground, 0..1.
global uniform float dusk; // 0 a clear day, 1 so dark that lamps and windows are lit.
global uniform mat4 tram_inverse; // From the world into the tram.

const float STREET = 204.0; // Lamps repeat every 34 m, setts every 2 m, slabs every 3 m.
const vec3 SUN = vec3(.337,.669,-.662); // Towards the sun, as route.gd hangs it.
const vec3 LAMP = vec3(1.0,.74,.43);

float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }

// The air without clouds. `to` points away from the eye.
vec3 air(vec3 to, float dark) {
    float facing = max(dot(to,SUN),0.0);
    vec3 zenith = mix(vec3(.19,.315,.475),vec3(.32,.355,.39),dark);
    vec3 horizon = mix(vec3(.70,.755,.775),vec3(.54,.58,.61),dark);
    return mix(zenith,horizon,pow(1.0-max(to.y,0.0),3.5))+vec3(1.0,.80,.52)*(pow(facing,7.0)*.16+pow(facing,70.0)*.4)*(1.0-dark);
}

// The lamps hang 6.1 m from the track on both sides, 3.7 m up, every 34 m.
vec3 lamp_light(vec3 at, vec3 normal) {
    float along = mod(at.z+32.0,34.0)-17.0;
    float sum = 0.0;
    for (float side=-1.0; side<2.0; side+=2.0) {
        vec3 to = vec3(side*6.1-at.x,3.62-at.y,-along);
        float d2 = dot(to,to);
        sum += max(dot(normal,to)*inversesqrt(d2)*.9+.1,0.0)*max(1.0-d2/300.0,0.0)/(.8+d2*.14);
    }
    return LAMP*sum*dusk*7.0;
}

// How much of the sky a place on the ground beside or under the tram still sees.
float tram_shade(vec3 world) {
    vec3 p = (tram_inverse*vec4(world,1.0)).xyz;
    vec2 away = abs(p.xz)-vec2(1.05,6.55);
    float d = length(max(away,0.0))+min(max(away.x,away.y),0.0);
    return smoothstep(-.9,1.5,d)*.86+.14;
}

// The other side of the street or the sky above it, as a pane or wet paint throws it back.
vec3 street_reflection(vec3 at, vec3 to, sampler2D grain) {
    vec3 sky = air(to,dusk);
    sky = mix(sky,mix(vec3(.80,.79,.76),vec3(.50,.535,.56),dusk),smoothstep(.45,.75,texture(grain,to.xz/(max(to.y,0.0)+.15)*.06).a)*smoothstep(0.0,.2,to.y));
    float reach = (sign(to.x)*8.7-at.x)/(abs(to.x)<.001 ? .001 : to.x);
    vec2 hit = at.zy+to.zy*reach;
    float house = floor((hit.x+9.5)/19.0);
    float roof = 8.2+8.4*hash(vec2(house,sign(to.x)*3.7));
    vec2 bay = vec2(fract(hit.x/2.68),fract((hit.y-2.9)/2.44));
    float pane = step(.33,bay.x)*step(bay.x,.67)*step(.25,bay.y)*step(bay.y,.78);
    vec3 wall = mix(vec3(.36,.29,.22),vec3(.28,.25,.21),hash(vec2(house,9.1)))*(sign(to.x)>0.0 ? 1.0 : .42);
    wall = mix(wall,vec3(.05,.06,.065),pane);
    wall = mix(wall,wall*.22+vec3(.95,.55,.20)*pane*step(.55,hash(floor(vec2(hit.x/2.68,(hit.y-2.9)/2.44)))),dusk);
    vec3 ground = mix(vec3(.16,.16,.155),vec3(.085,.09,.095),dusk);
    vec3 houses = mix(ground,wall,step(0.0,hit.y));
    return mix(houses,sky,smoothstep(roof-.1,roof+.1,hit.y))*mix(2.1,1.0,dusk); // By day as bright as sky.gdshader makes the light.
}
#endif
