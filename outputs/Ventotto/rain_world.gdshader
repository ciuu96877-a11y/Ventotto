shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, world_vertex_coords;
// Falling drops. Near ones are single streaks, as long as a film frame lets them run past a moving eye; far ones
// come in sheets of many. They shine with the sky, and where a lamp, the headlight or a lit window is close, with that.
#include "res://street_light.gdshaderinc"
global uniform float headlight; // 1 while the tram's headlight burns.
uniform vec3 drift = vec3(0.0); // How the camera itself moves, metres a second.
uniform vec3 lamps[6]; // The street lamps nearest to the tram.
varying flat vec4 tone;
varying flat float sheet;
varying flat float luck;

void vertex() {
    vec4 seed = INSTANCE_CUSTOM;
    luck = seed.w;
    sheet = step(.64,seed.w);
    vec3 box = mix(vec3(17.0,8.0,17.0),vec3(64.0,19.0,64.0),sheet);
    vec3 wind = vec3(1.35,-9.4,.65)*(.85+.3*fract(seed.w*37.0));
    vec3 eye = CAMERA_POSITION_WORLD;
    // The boxes travel with the eye, the drops in them do not.
    vec3 from = vec3(eye.x-box.x*.5,.03,eye.z-box.z*.5);
    vec3 p = from+mod(seed.xyz*box+wind*weather_time-from,box);
    vec3 inside = (tram_inverse*vec4(p,1.0)).xyz;
    bool covered = abs(inside.x)<1.27 && abs(inside.z)<7.05 && inside.y<3.23;
    vec3 pass = wind-drift;
    float wide = .0034*(.6+.8*seed.x);
    float solid = .62;
    if (covered && sheet<.5) { // What falls on the roof runs off its edge in heavier drops.
        float edge = (inside.x>0.0 ? 1.28 : -1.28)+(seed.z-.5)*.03;
        p += (edge-inside.x)*vec3(tram_inverse[0].x,tram_inverse[1].x,tram_inverse[2].x);
        inside.x = edge;
        pass = vec3(0.0,-4.5,0.0)-drift;
        wide *= 1.5;
        solid = step(seed.x,.55)*.75;
    } else if (covered) solid = 0.0;
    float speed = length(pass);
    vec3 axis = pass/speed;
    vec3 look = p-eye;
    float away = length(look);
    vec3 right = normalize(cross(axis,look));
    float pixel = away*2.0/(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
    vec3 light = mix(vec3(.93,.97,1.0),vec3(.66,.70,.735),dusk);
    vec3 warm = vec3(0.0);
    for (int i=0; i<6; i++) {
        vec3 to = lamps[i]-p;
        warm += LAMP*dusk*2.6*max(1.0-dot(to,to)/64.0,0.0)/(.5+dot(to,to)*.45);
    }
    float ahead = inside.z-6.9;
    warm += vec3(1.0,.84,.58)*headlight*3.2*step(0.0,ahead)*smoothstep(.62,.12,length(inside.xy-vec2(0.0,1.42))/(ahead+.6))/(1.0+ahead*.16);
    vec2 window = vec2(abs(inside.x)-1.25,abs(inside.y-2.3));
    warm += LAMP*dusk*.9*step(abs(inside.z),6.9)*step(0.0,window.x)*smoothstep(1.7,0.0,window.x+window.y*.7);
    if (sheet>.5) {
        VERTEX = p+right*(UV.x-.5)*1.5+axis*(UV.y-.5)*5.0;
        solid *= .20*smoothstep(8.0,15.0,away)*smoothstep(32.0,25.0,away);
        light *= .86;
    } else {
        float shown = max(wide,pixel*1.15); // Thinner than a pixel, a streak would only flicker: it fades instead.
        VERTEX = p+right*(UV.x-.5)*shown+axis*(UV.y-.5)*speed*.030*(.7+.6*seed.y);
        solid *= wide/shown*smoothstep(.35,.9,away)*smoothstep(8.4,6.5,away);
    }
    tone = vec4(light+warm,solid*rain_falling);
}

void fragment() {
    float across = 1.0-abs(UV.x*2.0-1.0);
    float along = UV.y*(1.0-UV.y)*4.0;
    float shape = across*along;
    if (sheet>.5) {
        float lane = UV.x*34.0+luck*91.0;
        float h = hash(vec2(floor(lane),luck));
        float v = fract(UV.y*(3.4+h*1.6)+h*9.0+luck*13.0);
        shape = (1.0-abs(fract(lane)*2.0-1.0))*smoothstep(0.0,.2,v)*smoothstep(.62,.3,v)*min(along*2.0,1.0)*(.4+.9*h);
    }
    ALBEDO = tone.rgb;
    ALPHA = shape*tone.a;
}
