shader_type spatial;
render_mode cull_disabled; // Sheet iron and canvas are seen from inside too.
// The body of the tram after many years of work: enamel that the sun has bleached, rust that comes through at the
// seams and runs down with the rain, scratches, mud from the wheels. In the rain it gets wet and mirrors the street.
// Places are given in the tram: x across, y up from the rails, z along, forwards.
#include "res://street_light.gdshaderinc"
const int BODY=0, UPPER=1, ROOF=2, FRAME=3;
uniform int part = 0;
uniform vec4 paint : source_color = vec4(1.0);
global uniform float tram_along; // Where the tram is on its route: the houses that it mirrors go by.
uniform sampler2D worn : filter_linear_mipmap, repeat_enable; // Red: where paint flakes first, green: run-off, blue: scratches.
uniform sampler2D worn_relief : filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
varying vec3 at;
varying vec3 facing;

void vertex() {
    at = VERTEX;
    facing = NORMAL;
}

// Distance to the nearest upright seam of the side, in metres: the sheets meet under the posts between the windows.
float seam(vec3 p, bool side) {
    if (!side) return 9.0;
    float step_ = p.x<0.0 ? 1.16 : 1.02;
    float from = p.x<0.0 ? .58 : .72;
    return (fract((p.z-from)/step_+.5)-.5)*step_;
}

void fragment() {
    vec3 n = normalize(facing)*(FRONT_FACING ? 1.0 : -1.0);
    bool side = abs(n.x)>abs(n.z) && abs(n.x)>abs(n.y);
    bool flat_ = abs(n.y)>max(abs(n.x),abs(n.z));
    vec2 uv = flat_ ? at.xz : vec2(side ? at.z*sign(n.x) : -at.x*sign(n.z),-at.y);
    vec3 right = flat_ ? vec3(1.0,0.0,0.0) : (side ? vec3(0.0,0.0,sign(n.x)) : vec3(-sign(n.z),0.0,0.0));
    vec3 down = flat_ ? vec3(0.0,0.0,1.0) : vec3(0.0,-1.0,0.0);
    vec3 away = n*sign(at); // Positive where a face looks away from the middle of the tram.
    bool outside = part==FRAME || (part==ROOF ? min(min(away.x,away.z),n.y)>-.1
        : (away.x>.25 && abs(at.x)>1.13) || (away.z>.25 && abs(at.z)>6.35) || (n.y>.3 && at.y>2.9) || (n.y<-.3 && at.y<.95));

    vec3 w = texture(worn,uv*.5).rgb;
    vec4 broad = texture(grain,uv/5.3+.17);
    vec4 fine = texture(grain,uv/.9);
    vec2 slope = (texture(worn_relief,uv*.5).rg*2.0-1.0)*.5;
    vec3 body = paint.rgb;
    float rough = .36;
    float metal = 0.0;
    float open = 1.0;

    if (part==FRAME) { // Iron under the floor: brake dust, old oil, road mud.
        float dust = smoothstep(.35,.75,broad.r*.6+fine.g*.4);
        body = mix(vec3(.050,.050,.052),vec3(.135,.092,.062),dust*.75);
        if (at.y>1.8) body = mix(vec3(.060,.062,.066),vec3(.10,.062,.042),smoothstep(.58,.70,w.r)); // The pantograph and the window frames.
        else body = mix(body,vec3(.21,.18,.145),smoothstep(.45,.8,w.g)*.45);
        rough = .62+.25*dust;
        metal = .25;
        open = mix(.55,1.0,smoothstep(.2,1.2,at.y));
    } else if (!outside) { // Inside: yellowed by smoke and lamps, rubbed by shoulders, here and there chipped by a bag.
        if (part==BODY) body = vec3(.150,.088,.050); // Below the windows brown, whatever the colour outside.
        float smoke = smoothstep(1.2,2.9,at.y)*.55+smoothstep(.35,.70,broad.b)*.45;
        body *= mix(vec3(1.0),vec3(.90,.82,.66),smoke*.75)*(.88+.18*broad.g);
        if (!flat_) body *= 1.0-.13*smoothstep(.52,.74,texture(grain,vec2(uv.x*1.3,uv.y*.11)).g)*smoothstep(.38,.60,broad.a); // Damp has run down from the windows.
        float rubbed = smoothstep(.50,.0,abs(at.y-1.45))*smoothstep(.35,.60,fine.g*.5+broad.r*.5);
        body *= 1.0-.16*rubbed;
        float chip = smoothstep(.812,.832,w.r*.70+broad.r*.30+.05*smoothstep(1.25,.95,at.y));
        body = mix(body,vec3(.27,.215,.155),chip*.8);
        rough = mix(.42+.20*broad.b,.34,rubbed);
        slope *= .07;
        open = mix(.70,1.0,smoothstep(0.0,.20,1.19-abs(at.x)+max(2.72-at.y,0.0)*.35)); // The corners under the ceiling.
    } else if (part==ROOF) { // Painted canvas, sewn from strips.
        float stitch = abs(fract(at.z/1.45)-.5)*1.45;
        float dust = smoothstep(.30,.75,broad.b*.55+fine.r*.45);
        body = paint.rgb*(.72+.5*broad.g)*mix(vec3(1.0),vec3(1.34,1.24,1.08),dust*.7);
        body *= 1.0-.35*smoothstep(.030,.0,abs(stitch-.02));
        body = mix(body,vec3(.19,.10,.055),smoothstep(.56,.66,w.r+.16*smoothstep(1.3,.2,length(at.xz-vec2(0.0,1.2))))*.7); // Rust from the pantograph's feet.
        slope = (texture(worn_relief,uv*1.7).rg*2.0-1.0)*.9+vec2(0.0,smoothstep(.05,.0,abs(stitch-.02))*sign(stitch-.02)*.3);
        rough = .78;
    } else {
        bool low = part==BODY;
        float foot = low ? .845 : 1.79; // Lower and upper edge of the painted belt.
        float head = low ? 1.765 : 2.86;
        // The sun takes the colour out, unevenly, and the cloth of the washers polishes it in strokes.
        vec3 chalk = mix(body,vec3(dot(body,vec3(.3,.55,.15))),.35)*1.12+.022;
        body = mix(body,chalk,.10+.50*smoothstep(.42,.70,broad.b))*.90;
        body *= .88+.24*broad.g;
        rough = .30+.22*broad.b+.10*fine.r;
        float s = seam(at,side);
        float line = low ? smoothstep(.0045,.0015,abs(s)) : 0.0;
        // Rivets on both sides of a seam and along the lower edge.
        vec2 rivet = vec2(9.0);
        if (low && side) {
            vec2 a = vec2(abs(s)-.022,(fract(at.y/.064)-.5)*.064);
            vec2 b = vec2((fract(at.z/.072)-.5)*.072,at.y-foot-.045);
            rivet = dot(a,a)<dot(b,b) ? vec2(a.x*sign(s)*sign(n.x),-a.y) : vec2(b.x*sign(n.x),-b.y);
        } else if (low) rivet = vec2((fract(at.x/.072)-.5)*.072*-sign(n.z),-(at.y-foot-.045));
        float r = length(rivet)/.0062;
        float dome = smoothstep(1.0,.75,r);
        if (r<1.0) slope += rivet/.0062*.75*dome;
        slope.x += line*sign(s)*sign(n.x)*.5;
        // Where iron shows: at the lower edge, along seams, around corners, and here and there for no reason at all.
        float edge = smoothstep(.16,.0,at.y-foot)*.20+smoothstep(.07,.0,head-at.y)*.10+smoothstep(.055,.0,abs(s))*.12*step(0.0,float(low))+smoothstep(.30,.0,6.83-abs(at.z))*.05+smoothstep(1.3,.9,r)*.05;
        float weak = w.r*.60+broad.r*.26+edge*(low ? 1.0 : .55)-(low ? 0.0 : .03);
        float primer = smoothstep(.700,.712,weak);
        float iron = smoothstep(.728,.746,weak);
        vec3 rust = mix(vec3(.100,.042,.022),vec3(.33,.135,.045),smoothstep(.3,.7,fine.b*.6+w.g*.4));
        // Rust and soot run down from above: from the seams, from under the windows, from the gutter.
        float from_top = (head-at.y)/(head-foot);
        float run = smoothstep(.50,.80,w.g)*smoothstep(1.0,.1,from_top)*smoothstep(.35,.65,broad.a);
        body = mix(body,body*vec3(.62,.47,.33),run*(low ? .55 : .62));
        // Mud from the wheels dries on the lower half.
        float mud = smoothstep(.95,.0,(at.y-foot)/(low ? .92 : 3.0))*(.28+.85*smoothstep(.35,.75,broad.a*.45+fine.r*.55));
        float splash = texture(grain,uv*vec2(4.2,2.6)).b*.6+texture(grain,uv*vec2(9.0,5.0)).g*.4;
        mud = max(mud,smoothstep(.60,.72,splash+.20*smoothstep(.45,.0,at.y-foot)-.06)*.75*smoothstep(.62,.30,at.y-foot));
        body = mix(body,vec3(.245,.205,.158),clamp(mud,0.0,1.0)*(low ? .50 : .16));
        rough = mix(rough,.85,clamp(mud,0.0,1.0)*.7);
        // Scratches show the lighter paint below.
        float scratch = w.b*smoothstep(.35,.6,broad.r);
        body = mix(body,body*1.25+.06,scratch*.55);
        body = mix(body,vec3(.30,.125,.075),primer*.9); // Red lead.
        body = mix(body,rust,iron);
        body *= (1.0-.62*line)*(1.0-.30*smoothstep(1.5,1.0,r)*step(1.0,r));
        rough = mix(rough,.90,max(primer,iron));
        open = mix(.72,1.0,smoothstep(0.0,.14,at.y-foot))*mix(.70,1.0,smoothstep(0.0,low ? .05 : .16,head-at.y));
    }

    float wet = wetness*float(outside);
    vec3 normal = vec3(slope,1.0);
    if (wet>.01) {
        body *= mix(1.0,part==ROOF ? .50 : .92,wet);
        rough = mix(rough,part==FRAME ? .35 : (part==ROOF ? .24 : .10),wet*.9);
        normal.xy *= 1.0-.6*wet;
        // Water clings in beads and runs down in threads.
        if (!flat_ && part<ROOF) {
            float thread = texture(grain,vec2(uv.x*1.9,uv.y*.16-weather_time*.045)).r;
            float bead = texture(grain,uv*6.1).b;
            normal.x += (smoothstep(.50,.56,thread)-smoothstep(.56,.62,thread))*.35*wet;
            normal.xy += (texture(grain,uv*6.1+vec2(.004,0.0)).b-bead)*vec2(5.0,3.0)*wet*smoothstep(.5,.62,bead);
        } else if (part==ROOF && rain_falling>.01) {
            vec2 q = at.xz*9.0;
            vec2 cell = floor(q);
            float beat = weather_time*2.2+hash(cell)*7.0;
            vec2 away = fract(q)-.3-.4*vec2(hash(cell+floor(beat)),hash(cell.yx+floor(beat)));
            float ring = (length(away)-fract(beat)*.3)/.09;
            normal.xy += normalize(away+1e-4)*ring*exp(-ring*ring)*(1.0-fract(beat))*.5*rain_falling;
        }
    }
    mat3 to_view = mat3(VIEW_MATRIX)*mat3(MODEL_MATRIX);
    vec3 bent = normalize(right*normal.x+down*normal.y+n*normal.z);
    NORMAL = normalize(to_view*bent);
    ALBEDO = body;
    ROUGHNESS = rough;
    METALLIC = metal;
    SPECULAR = .5;
    AO = open;
    AO_LIGHT_AFFECT = .4;
    if (outside && part<ROOF) {
        // The other side of the street, as enamel gives it back: a haze on dry paint, a picture on wet.
        vec3 eye = normalize((inverse(MODEL_MATRIX)*vec4(CAMERA_POSITION_WORLD,1.0)).xyz-at);
        vec3 back = reflect(-eye,bent);
        vec3 seen = street_reflection(vec3(at.x,at.y,tram_along+at.z),back,grain);
        RADIANCE = vec4(seen*(1.0+.6*wet),1.0)*smoothstep(.55,.12,rough)*mix(.45,1.0,wet);
    }
    if (dusk>.01) EMISSION = body*lamp_light(vec3(at.x,at.y,mod(tram_along+at.z,STREET)),bent)*(outside ? 1.0 : .15);
}
