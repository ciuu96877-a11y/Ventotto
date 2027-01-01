// Water on a window: still beads, drops that gather and run down in fits and starts leaving a wet trail, and the fan
// that the wiper keeps clear. Included by the two glass shaders; each says in behind() what is seen through the water.
#include "res://street_light.gdshaderinc"
global uniform float glass_water; // How wet the windows are, 0..1.
global uniform float tram_along; // Where the tram is on its route: the houses that its windows mirror go by.
varying flat vec2 glass_size; // INSTANCE_CUSTOM holds it in xy,
varying flat vec2 from_pivot; // and in zw the way from the wiper's pivot to the middle of the pane, or 99 where no wiper reaches.
varying vec3 in_tram; // The place on the pane, and the pane's normal, as the tram sees them.
varying flat vec3 looks;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D wiped_at : filter_nearest; // weather_time when each strip was last wiped, a full circle of strips around the pivot.

// Each function returns which way the water slopes, and how much of the glass it covers. `at` is in metres, down.
vec3 beads(vec2 at, float scale) {
    vec2 grid = at*scale;
    vec2 cell = floor(grid);
    float seed = hash(cell+scale);
    vec2 p = fract(grid)-vec2(.25+.5*seed,.25+.5*hash(cell+8.7));
    float life = fract(weather_time*.045+seed*7.0); // They dry or get swallowed, and others take their place.
    float radius = (.10+.16*fract(seed*9.0))*smoothstep(0.0,.12,life);
    float r = length(p*vec2(1.0,.88));
    return vec3(p/max(radius,.01),1.0)*smoothstep(radius,radius*.72,r)*step(seed,.72);
}
vec3 runners(vec2 at, float wide, float speed) {
    float column = floor(at.x/wide);
    float luck = hash(vec2(column,wide*100.0));
    float tall = .42;
    float y = at.y-weather_time*speed*(.6+.8*luck)+luck*9.0;
    float cell = floor(y/tall);
    float seed = hash(vec2(column*1.7,cell));
    float beat = weather_time*(.5+seed)+seed*40.0;
    float slip = sin(beat+sin(beat+sin(beat)*.5)); // Sticks, then lets go.
    float wander = sin(at.y*23.0+seed*6.0)*sin(at.y*9.0+seed*11.0)*.13;
    vec2 p = vec2(fract(at.x/wide)-.5-(seed-.5)*.45-wander,fract(y/tall)-.5-slip*.30);
    vec2 metres = p*vec2(wide,tall);
    float radius = .0042+.0038*seed;
    float drop = smoothstep(radius,radius*.7,length(metres*vec2(1.0,.72)));
    // Above the drop the glass stays wet for a while, and small beads are left behind.
    float behind_ = smoothstep(.0,-.02,metres.y)*smoothstep(-.20,-.02,metres.y);
    float thin = radius*.55*(.4+.6*behind_);
    float trail = smoothstep(thin,thin*.5,abs(metres.x))*behind_;
    return (vec3(metres/radius,1.0)*drop+vec3(metres.x/thin*.55,.15,.55)*trail*(1.0-drop))*step(seed,.62);
}
// Rain fills a wiped strip again within REFILL seconds of weather.gd.
float refilled(int strip, int strips) {
    return min(1.0,.02+(weather_time-texelFetch(wiped_at,ivec2((strip+strips)%strips,0),0).r)*.085);
}
float wiper_fan(vec2 at) {
    int strips=textureSize(wiped_at,0).x;
    float strip=atan(-at.x,at.y)/TAU*float(strips)-.5;
    int left=int(floor(strip));
    float r=length(at);
    float reach=smoothstep(.08,.10,r)*(1.0-smoothstep(.755,.785,r));
    return mix(1.0,mix(refilled(left,strips),refilled(left+1,strips),fract(strip)),reach);
}
void vertex() {
    glass_size=INSTANCE_CUSTOM.xy;
    from_pivot=INSTANCE_CUSTOM.zw;
    in_tram=(tram_inverse*MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
    looks=normalize(mat3(tram_inverse)*MODEL_MATRIX[2].xyz);
}
// What the street throws back at somebody who stands outside. xyz is the picture, w how much of it there is.
vec4 mirrored(vec3 eye) {
    if (abs(eye.x)<1.22 && abs(eye.z)<6.8 && eye.y<3.3) return vec4(0.0);
    vec3 to=normalize(in_tram-eye);
    float facing=abs(dot(to,looks));
    return vec4(street_reflection(vec3(in_tram.xy,tram_along+in_tram.z),reflect(to,looks),grain),.15+.85*pow(1.0-facing,5.0));
}
void fragment() {
    float water=glass_water;
    if(from_pivot.x<50.0) water*=wiper_fan(from_pivot+(UV-.5)*vec2(glass_size.x,-glass_size.y));
    vec3 film=vec3(0.0);
    if (water>.01) {
        vec2 at=UV*glass_size;
        vec3 run=runners(at,.052,.050)+runners(at+.37,.031,.027);
        vec3 still=beads(at,62.0)*.8+beads(at+.13,118.0)*.5;
        film=mix(still,run,min(run.z,1.0));
        film*=smoothstep(0.0,.5,water);
    }
    float cover=min(film.z,1.0);
    vec3 refracted=behind(SCREEN_UV,film.xy,glass_water);
    vec4 seen=mirrored((tram_inverse*vec4(CAMERA_POSITION_WORLD,1.0)).xyz);
    float drops=cover*.93;
    float shine=seen.w*(1.0-drops);
    ALPHA=max(.045,drops+shine);
    ALBEDO=vec3(.02);
    EMISSION=(refracted*cover*drops+seen.rgb*shine)/ALPHA;
    ROUGHNESS=.05;
    SPECULAR=.5;
    NORMAL_MAP=normalize(vec3(film.x,-film.y,2.4))*.5+.5;
}
