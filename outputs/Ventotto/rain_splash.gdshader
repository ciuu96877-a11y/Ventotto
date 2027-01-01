shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, world_vertex_coords;
// Drops that burst on the ground and on the tram's roof, and the spray that turning wheels throw up from a wet rail.
#include "res://street_light.gdshaderinc"
global uniform float headlight;
uniform float rolling = 0.0; // How fast the tram goes, metres a second.
varying flat vec4 tone;
varying flat float age;
varying flat float luck;
varying flat float spray;

void vertex() {
    vec4 seed = INSTANCE_CUSTOM;
    spray = step(seed.w,.20);
    float beat = weather_time*mix(4.6,2.4,spray)*(.8+.4*seed.x)+seed.y*31.0;
    float turn = floor(beat);
    age = fract(beat);
    vec2 jump = vec2(hash(vec2(seed.x*91.0,turn)),hash(vec2(seed.z*77.0,turn+.5)));
    luck = jump.x;
    vec3 eye = CAMERA_POSITION_WORLD;
    mat3 to_world = transpose(mat3(tram_inverse));
    vec3 p;
    vec2 size;
    float solid;
    if (spray>.5) { // Behind the wheels, out and upwards.
        float speed = clamp(rolling,0.0,12.0);
        float wheel = (seed.x<.5 ? -3.15 : 3.15)+(fract(seed.x*8.0)<.5 ? -.9 : .9);
        vec3 local = vec3((seed.z<.5 ? -1.0 : 1.0)*(.86+age*(.25+.55*jump.y)),.10+age*(1.0-age)*speed*.13*(.4+jump.x),wheel-age*speed*.16);
        p = (inverse(tram_inverse)*vec4(local,1.0)).xyz;
        size = vec2(.16+age*.55)*(.7+.6*jump.y);
        solid = .16*smoothstep(1.5,7.0,speed)*(1.0-age)*smoothstep(0.0,.12,age)*wetness;
    } else {
        vec3 front = -normalize(vec3(INV_VIEW_MATRIX[2].x,0.0,INV_VIEW_MATRIX[2].z)+1e-5);
        p = vec3(eye.x,0.0,eye.z)+front*7.0+vec3(jump.x-.5,0.0,jump.y-.5)*17.0;
        vec3 local = (tram_inverse*vec4(p,1.0)).xyz;
        bool roof = abs(local.x)<1.12 && abs(local.z)<6.7;
        p.y = roof ? 3.24-local.x*local.x*.09 : (abs(local.x)>5.87 ? .18 : .04);
        size = vec2(.030+.070*age,.030+.034*age)*(.6+.8*seed.z);
        solid = .5*(1.0-age)*rain_falling;
        if (roof && eye.y<3.0) solid = 0.0;
    }
    vec3 right = INV_VIEW_MATRIX[0].xyz;
    vec3 up = mix(vec3(0.0,1.0,0.0),INV_VIEW_MATRIX[1].xyz,.35);
    float away = distance(p,eye);
    VERTEX = p+right*(UV.x-.5)*size.x*1.6+up*((1.0-UV.y)-(spray>.5 ? .5 : .1))*size.y*1.6;
    vec3 inside = (tram_inverse*vec4(p,1.0)).xyz;
    float ahead = inside.z-6.9;
    vec3 warm = vec3(1.0,.84,.58)*headlight*1.6*step(0.0,ahead)*smoothstep(.7,.1,abs(inside.x)/(ahead+.6))/(1.0+ahead*.16);
    tone = vec4(mix(vec3(.90,.94,.97),vec3(.60,.635,.665),dusk)+warm,solid*smoothstep(.4,1.2,away)*smoothstep(18.0,11.0,away));
}

void fragment() {
    vec2 p = vec2(UV.x*2.0-1.0,1.0-UV.y);
    float shape;
    if (spray>.5) shape = smoothstep(1.0,.1,length(UV*2.0-1.0));
    else { // A crown: thin walls that lean outwards, torn at the top, and a few drops above it.
        float lean = .20+.34*p.y*(1.0+.8*(hash(vec2(step(0.0,p.x),luck))-.5));
        float torn = .18+.45*hash(vec2(floor(p.x*3.0+luck*5.0),luck));
        shape = smoothstep(.20,.02,abs(abs(p.x)-lean))*smoothstep(torn,torn-.20,p.y)*.7+smoothstep(.8,0.0,abs(p.x))*smoothstep(.14,0.0,p.y);
        vec2 cell = vec2(floor(p.x*3.5),floor(p.y*3.5));
        vec2 off = fract(p*3.5)-.3-.4*vec2(hash(cell+luck),hash(cell.yx+luck*3.0));
        shape += smoothstep(.19,.05,length(off))*step(.45,hash(cell+luck*7.0))*step(.25,p.y)*smoothstep(1.0,.5,length(p));
    }
    ALBEDO = tone.rgb;
    ALPHA = min(shape,1.0)*tone.a;
}
