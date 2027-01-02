shader_type spatial;
// The driver's cab and the wood of the saloon: varnished oak, cast iron, brass, leather, enamel and paper in one
// shader, because the browser pays for every material. What a piece is made of, how worn it is and how much light gets
// to it comes with its corners: assets/import/cab_shapes.gd puts it there.
// Directions are those of the tram: x across, y up, z along, forwards.
#include "res://street_light.gdshaderinc"
const vec3 LAMPS = vec3(0.0,2.72,5.55); // The one over the driver; in the saloon there is one every 2.4 m.
const int WOOD=0, IRON=1, BRASS=2, STEEL=3, GLOSS=4, PRINT=5, DIAL=6, LEATHER=7, LINO=8, CLOTH=9, PAINT=10, HAND=11, ETCHED=12, BULB=13;
uniform vec3 lit; // How brightly shine: the mains lamp, the lamp of the doors, the scale of the radio.
global uniform float tram_along; // Where the tram is on its route: the houses that shine in the varnish go by.
uniform sampler2D boards : filter_linear_mipmap_anisotropic, repeat_enable; // Red: how light the wood is, green: pores, blue: slope across the grain.
uniform sampler2D prints : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
// Little comes with the corners: on a weak card carrying it over to the pixels costs more than all that pixels do.
// What a piece is made of is not `flat` either: in the browser on Windows every triangle would take a detour for it.
varying vec4 marks; // Shade from things close by, light from the windows, wear of the edge; what it is made of and how rubbed.

void vertex() {
    marks = vec4(floor(mod(vec3(UV2.y)/vec3(65536.0,256.0,1.0)+.001,256.0))/255.0,UV2.x+.03);
    float glass = fract(UV2.x)/.9;
    if (int(UV2.x)==HAND && glass>.01) marks.z = length(VERTEX)/glass; // A needle lies under the glass of its dial: the same dome over it.
}

// What is outside a window in this direction, without any detail.
vec3 outside(vec3 to) {
    vec3 sky = mix(vec3(1.35,1.45,1.50),vec3(.52,.56,.60),dusk);
    vec3 street = mix(vec3(.58,.49,.38),vec3(.15,.145,.14),dusk);
    return mix(street,sky,smoothstep(.0,.42,to.y));
}

// What something polished in the tram mirrors: the windows all around with the street behind them, the light ceiling,
// the dark floor. `blur` is how rough it is, `haze` how little of the houses can be made out.
vec3 room(vec3 from, vec3 to, float blur, float haze) {
    vec3 side = mix(vec3(-1.08,1.10,-6.6),vec3(1.08,2.95,6.70),step(0.0,to));
    vec3 way = (side-from)/(abs(to)+1e-4)*sign(to+1e-5);
    float d = max(min(way.x,min(way.y,way.z)),0.0);
    vec3 hit = from+to*d;
    float soft = .018+blur*blur*max(d,.3)*2.4;
    float glass = smoothstep(1.80-soft,1.80+soft,hit.y)*smoothstep(2.60+soft,2.60-soft,hit.y);
    if (way.z<=min(way.x,way.y)) { // The windshield with its two posts, or the back wall.
        glass *= to.z>0.0 ? smoothstep(.93+soft,.93-soft,abs(hit.x))*(1.0-.9*smoothstep(.030+soft,.030-soft*.5,abs(abs(hit.x)-.372))) : .5;
    } else if (way.x<=way.y) { // Posts between the windows of the sides.
        float step_ = to.x<0.0 ? 1.16 : 1.02;
        float post = abs(fract((hit.z-(to.x<0.0 ? .58 : .72))/step_+.5)-.5)*step_;
        if (hit.z>4.75) post = to.x<0.0 ? min(abs(hit.z-5.22)-.025,6.365-hit.z) : min(abs(hit.z-4.96)-.115,6.185-hit.z);
        glass *= smoothstep(.095-soft,.095+soft,post);
    } else glass = 0.0;
    vec3 wall = mix(vec3(.050,.034,.022),vec3(.40,.35,.26),smoothstep(1.3,2.95,hit.y))*mix(1.0,.42,dusk);
    wall += vec3(1.0,.72,.40)*dusk*.30*smoothstep(2.0,2.95,hit.y);
    vec3 street = outside(to);
    if (haze<1.0 && glass>.003) street = mix(street_reflection(vec3(hit.x,hit.y,tram_along+hit.z),to,grain)*.80,street,haze);
    return mix(wall,street,glass);
}

void fragment() {
    mat3 home = mat3(tram_inverse)*mat3(INV_VIEW_MATRIX); // From the directions of the eye to those of the tram.
    vec3 at = (tram_inverse*vec4(CAMERA_POSITION_WORLD,1.0)).xyz+home*VERTEX;
    vec3 eye = normalize(home*-VERTEX);
    int kind = int(marks.w);
    float rub = (fract(marks.w)-.03)/.9;
    // Which way the grain runs: there the picture goes on to the right. On a needle: away from the middle of its dial.
    float on = kind==HAND ? marks.z : UV.x;
    vec3 across = cross(dFdy(VERTEX),NORMAL);
    vec3 t = (across*dFdx(on)+cross(NORMAL,dFdx(VERTEX))*dFdy(on))*sign(dot(dFdx(VERTEX),across));
    vec3 n = home*NORMAL;
    t = home*normalize(t+vec3(1e-12,0.0,0.0));
    vec3 b = cross(n,t);
    float near = marks.x;
    float sky = marks.y;
    float edge = marks.z;
    float own = COLOR.a; // A number that every piece has for itself.
    bool outer = abs(at.x)>1.19 || abs(at.z)>6.74 || abs(at.x)>1.10 && n.x*at.x>.5; // The outside of a door, for instance.

    bool printed = kind==PRINT || kind==DIAL || kind==ETCHED;
    vec2 place = UV*(printed ? .9 : 1.0)+own*7.3;
    vec4 g = texture(grain,place*2.3); // Lumps of 3.5, 2, 1 and 0.3 cm: alpha, red, green, blue.
    vec4 f = texture(grain,place*.41+.3); // The same five times larger.
    vec4 w = texture(boards,kind==WOOD ? UV/vec2(1.2,.8) : vec2(UV.x*.35+own,UV.y*4.5));
    vec3 ink = vec3(0.0);
    if (printed) ink = textureGrad(prints,UV,dFdx(UV)*.6,dFdy(UV)*.6).rgb;

    vec3 body = COLOR.rgb;
    float rough = .5;
    float metal = 0.0;
    float gloss = .5;
    vec2 slope = vec2(0.0); // Along `t` and across it.
    vec3 glow = vec3(0.0);
    float relief = 1.0;

    if (kind==WOOD) {
        // Oak under many coats of varnish gone amber; where hands and boots have rubbed it off, the bare grey wood.
        body *= 1.25; // See LIGHTEST in cab_shapes.gd.
        vec3 stain = body;
        float board = hash(vec2(floor(UV.y*10.0),floor(own*50.0+.01)));
        float tone = clamp((w.r-.68)*1.15+.55+(board-.5)*.20+(f.a-.5)*.14,0.0,1.0);
        vec3 deep = mix(vec3(.098,.046,.019),vec3(.076,.034,.014),board);
        body *= mix(deep,vec3(.470,.262,.112),tone);
        body *= 1.0-.50*w.g;
        float worn = smoothstep(.56,.88,edge*.44+rub*.34+(g.r-.5)*.75+(g.g-.5)*.35+(f.r-.5)*.30);
        vec3 bare = vec3(.36,.245,.145)*(.55+.62*w.r)*(1.0-.62*w.g);
        body = mix(body,bare*mix(vec3(1.0),stain,.4),worn*.72);
        rough = mix(.20+.16*f.g+.10*g.b,.60,worn*.8);
        float joint = abs(fract(UV.y*10.0+.5)-.5)*.1;
        joint = smoothstep(.0013,.0004,joint)*(1.0-smoothstep(.0006,.0030,fwidth(UV.y)));
        body *= 1.0-.62*joint;
        slope = vec2(0.0,(w.b-.5)*mix(.26,.55,worn));
        slope += (g.ba-.5)*.018; // Brushed on by hand: never quite flat.
        body *= 1.0-.34*smoothstep(.15,.75,near+(g.a-.5)*.3); // Dirt where no rag gets to.
    } else if (kind==IRON) {
        // Cast, filled, painted black, and painted again.
        float chip = smoothstep(.67,.75,edge*.40+g.r*.46+g.g*.24+rub*.12);
        float under = smoothstep(.62,.67,edge*.40+g.r*.46+g.g*.24+rub*.12);
        body *= .80+.45*f.g;
        float dust = smoothstep(.35,1.0,n.y)*(.35+.65*f.b)*(1.0-rub*.8);
        body = mix(body,vec3(.20,.165,.120),dust*.16+near*.10);
        rough = .33+.17*f.a+.10*g.r+dust*.16;
        slope = (g.gr-.5)*.060+(g.ba-.5)*.030;
        body = mix(body,vec3(.085,.036,.022),under*.8); // Red lead shows at the rim of a chip.
        body = mix(body,vec3(.40,.385,.36)*(.7+.5*g.b),chip);
        metal = chip*.92;
        rough = mix(rough,.36,chip);
    } else if (kind==BRASS || kind==STEEL || kind==ETCHED) {
        float dull = smoothstep(.36,.86,g.r*.42+f.r*.30+g.g*.18+near*.42-rub*.40-edge*.22+.08);
        float lines = w.b-.5;
        metal = 1.0;
        if (kind==STEEL) {
            body *= mix(vec3(.60,.59,.57),vec3(.24,.215,.19),dull);
            body = mix(body,vec3(.17,.070,.030),smoothstep(.74,.86,g.r*.55+f.g*.35+near*.35)*.75);
            rough = mix(.24,.50,dull);
        } else {
            body = mix(vec3(.84,.640,.315),vec3(.42,.280,.122),dull)*COLOR.rgb;
            body = mix(body,vec3(.055,.105,.075),smoothstep(.70,1.05,near+g.g*.45)*.55); // Verdigris deep in the corners.
            rough = mix(.15,.46,dull);
            if (kind==ETCHED) { // Letters eaten into the plate and filled with black.
                metal = smoothstep(.09,.22,ink.g);
                body = mix(vec3(.010),body*1.1,metal);
                rough = mix(.5,.42+.1*dull,metal);
                metal *= .62;
            }
        }
        rough += (w.r-.68)*.25+.05*g.b;
        slope = vec2((g.g-.5)*.024,lines*.024+(g.r-.5)*.034);
    } else if (kind==GLOSS) {
        // Enamel, bakelite, porcelain.
        float chip = smoothstep(.74,.79,edge*.37+g.r*.44+g.g*.28);
        body *= .86+.30*f.g;
        body = mix(body,body*2.2+.030,smoothstep(.45,.85,edge*.6+g.g*.5)*.35);
        rough = .13+.20*f.a*(1.0-rub*.5)+.10*smoothstep(.55,.85,g.r);
        body = mix(body,vec3(.045,.040,.036),chip*.85);
        rough = mix(rough,.6,chip);
        slope = (g.ar-.5)*.020;
    } else if (kind==PRINT) {
        body = ink*COLOR.rgb;
        body *= 1.0-.10*smoothstep(.55,.85,f.r);
        rough = mix(.78,.20,rub)+.14*g.r;
        gloss = mix(.25,.5,rub);
        slope = (g.ra-.5)*mix(.10,.016,rub);
    } else if (kind==DIAL || kind==HAND) {
        body = kind==DIAL ? ink*vec3(.80,.77,.70) : COLOR.rgb;
        rough = .05+.05*smoothstep(.45,.9,f.r)+.10*smoothstep(.70,.95,g.a); // The glass in front, with a film of dust on it.
        slope = (f.ar-.5)*.010;
        if (kind==HAND) slope.x += edge*(.10+.34*edge); // Domed glass: towards the rim it mirrors the windows at the sides. A dial has it in its normals.
        gloss = .9;
        relief = 0.0; // What lies under the glass is flat.
        if (kind==DIAL) {
            float bulb = rub>.5 ? smoothstep(.15,.85,dusk) : lit.z*1.5; // The instruments light up with the dark, the radio when it plays.
            body *= rub>.5 ? 1.0 : mix(.30,1.0,lit.z);
            glow = ink*ink*vec3(1.30,.70,.27)*(.62+.55*edge+.25*(f.a-.5))*bulb;
        }
    } else if (kind==BULB) {
        float bulb = rub<.05 ? lit.x : lit.y;
        rough = .06;
        gloss = .8;
        glow = COLOR.rgb*bulb*(3.0+9.0*pow(max(dot(n,eye),0.0),2.0));
    } else if (kind==LEATHER) {
        vec4 pores = texture(grain,place.yx*8.7+.37);
        float worn = smoothstep(.45,1.0,edge*.42+rub*.40+(f.r-.5)*.6+(g.a-.5)*.25+.15);
        body *= .80+.40*f.a;
        body = mix(body,body*1.9+.020,worn*.6);
        body *= .70+.60*pores.b;
        rough = mix(.60,.46,worn)+.10*g.g;
        gloss = .35;
        slope = vec2(pores.b-.5,g.b-.5)*mix(.40,.24,worn)+(f.ra-.5)*.04;
    } else if (kind==LINO) {
        body *= .65+.55*f.g+.25*g.b;
        body = mix(body,vec3(.115,.090,.065),smoothstep(.45,.80,f.r*.6+g.r*.4)*.55);
        rough = .50+.25*g.r;
        slope = (g.gb-.5)*.08;
    } else if (kind==CLOTH) {
        float thread = sin(UV.x*2600.0)*sin(UV.y*2600.0)*(1.0-smoothstep(.0003,.0012,fwidth(UV.x)+fwidth(UV.y)));
        body *= .78+.34*f.g+.20*g.b+.25*thread;
        rough = .95;
        gloss = .15;
        slope = (g.rg-.5)*.16;
        body += COLOR.rgb*.9*pow(max(1.0-abs(dot(n,eye)),0.0),3.0); // Its nap catches the light at the edges.
    } else { // Oil paint on pipes.
        float chip = smoothstep(.70,.75,edge*.20+g.r*.52+g.g*.30);
        body *= .74+.30*f.g+.22*g.a;
        body = mix(body,vec3(.060,.040,.030),chip*.85);
        body *= 1.0-.30*smoothstep(.55,.80,f.a);
        rough = mix(.30+.20*g.r,.65,chip);
        slope = (g.ga-.5)*.10;
    }

    vec3 bent = normalize(n+t*slope.x+b*slope.y);
    vec3 back = reflect(-eye,bent);
    rough = clamp(rough,.04,1.0);

    // Daylight comes only through the windows, mostly from ahead; the rest is what the room throws back.
    float turned = dot(bent-n,vec3(.0,.55,.83))*1.5*relief+1.0; // Relief shows although this light has no direction.
    vec3 day = mix(vec3(1.74,1.77,1.72),vec3(.78,.86,.94),dusk);
    vec3 warm = mix(vec3(.76,.67,.53),vec3(.34,.27,.185),dusk);
    float open = 1.0-near;
    // The lamps, without letting a real one near: each would cost as much as all of this. The one over the driver is a
    // lamp; those of the saloon light as one long tube under the ceiling would, and what glints is the one the eye is led to.
    float cab = smoothstep(4.5,5.1,at.z);
    vec3 lamp = vec3(1.0,.74,.45)*mix(.30,1.25,dusk);
    float high = LAMPS.y-at.y;
    vec3 tube = vec3(-at.x,high,(LAMPS.z-at.z)*cab);
    float far = dot(tube,tube);
    vec3 shine = lamp*max(dot(bent,tube),0.0)*max(1.26-.21*far,0.0)/(far+.35)*(1.2+.45*cab);
    float way = clamp(high/max(back.y,.05),.6,3.0);
    vec3 miss = at+back*way-vec3(0.0,LAMPS.y,0.0); // By how much the eye, led on by the surface, misses the nearest lamp.
    miss.z = miss.z<5.18 ? (fract(miss.z/2.4+.5)-.5)*2.4 : miss.z-LAMPS.z;
    far = way*way+dot(miss,miss);
    float wide = length(fwidth(back)); // How much one pixel takes in: on a thin rod that is more than a lamp or a house.
    float tight = .5/(rough*rough*rough*rough+.004+.2*wide*wide);
    float lobe = 1.0+tight*.5*dot(miss,miss)/(way*way);
    vec3 glint = lamp*.85*tight*inversesqrt(far)*max(1.0-far*.128,0.0)/(lobe*lobe);
    IRRADIANCE = vec4((day*sky*turned+warm*(.80+.20*n.y)+shine)*mix(.34,1.0,open),1.0);
    bool glass = relief<.5 || kind==BULB;
    float haze = max(smoothstep(.16,.42,rough),smoothstep(.015,.045,wide));
    vec3 mirrored = outer ? outside(back)*.8 : room(at,back,rough,glass ? max(haze,.6) : haze);
    if (glass) mirrored *= 1.0+2.5*smoothstep(.45,.95,mirrored.g); // In glass the bright windows stand out.
    RADIANCE = vec4((mirrored+glint)*(relief<.5 ? 1.15 : mix(.18,1.0,open*open)),1.0);
    AO = 1.0;
    AO_LIGHT_AFFECT = 0.0;

    NORMAL = bent*home; // The way back is the same matrix laid on its side.
    ALBEDO = body;
    ROUGHNESS = rough;
    METALLIC = metal;
    SPECULAR = gloss;
    EMISSION = glow;
    if (dusk>.01) EMISSION += body*(1.0-metal*.7)*sky*.9*lamp_light(vec3(at.x,at.y,mod(tram_along+at.z,STREET)),bent);
}
