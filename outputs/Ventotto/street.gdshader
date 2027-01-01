shader_type spatial;
// Everything in the city that is a box: the ground, the walls, kerbs, rails and posts. INSTANCE_CUSTOM says what
// it is made of and where in the street it stands; the colour of the instance is its paint.
#include "res://street_light.gdshaderinc"
uniform sampler2DArray surfaces : source_color, filter_linear_mipmap_anisotropic, repeat_enable; // See art/street_textures.py.
uniform sampler2DArray reliefs : filter_linear_mipmap_anisotropic, repeat_enable; // Slope right, slope down, height.
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform bool mirrored = false; // The pictures of mirror.gd: what the road reflects, and the same smeared.
uniform sampler2D mirror : filter_linear, repeat_disable;
uniform sampler2D mirror_soft : filter_linear, repeat_disable;
uniform float spare = 1.0; // They are this much darker than the street.

const int PAINT=0, ASPHALT=1, SETTS=2, SLABS=3, PLASTER=4, RAIL=5, RUSTIC=6, KERB=7, GRASS=8, ROOF=9, MARKING=10, GRATE=11, DOOR=12;
const float SPAN[13] = float[](3.0,3.0,2.0,3.0,4.0,3.0,4.0,3.0,3.0,3.0,3.0,3.0,3.0); // Metres one picture covers.
const float LAYER[13] = float[](3.0,0.0,1.0,2.0,3.0,0.0,3.0,0.0,0.0,0.0,0.0,0.0,0.0);
const float GAIN[13] = float[](1.28,2.45,2.32,1.64,1.28,1.0,1.28,2.45,2.45,2.45,2.45,1.0,1.0); // Brings the picture to white on average.
const float DEEP[13] = float[](.25,1.0,1.0,1.0,.8,0.0,.8,.5,1.0,.5,.9,0.0,0.0); // Strength of the relief.
varying flat int kind;
varying flat vec3 facing; // The face's normal in the street.
varying vec2 at; // Metres along the face.
varying vec3 street;
varying vec3 world;
varying flat vec2 tall; // Foot and head of the piece.
varying vec2 inner; // From the middle of the face, 1 at its edges,
varying flat vec2 half_size; // and half its size in metres.

void vertex() {
    vec3 size = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
    vec3 p = VERTEX*size;
    world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
    kind = int(INSTANCE_CUSTOM.x+.5);
    street = vec3(p.x+INSTANCE_CUSTOM.y,world.y,p.z+INSTANCE_CUSTOM.z);
    tall = MODEL_MATRIX[3].y+vec2(-.5,.5)*size.y;
    facing = round(NORMAL);
    vec3 right = abs(facing.x)>.5 ? vec3(0.0,0.0,1.0) : vec3(1.0,0.0,0.0);
    vec3 down = abs(facing.y)>.5 ? vec3(0.0,0.0,1.0) : vec3(0.0,-1.0,0.0);
    at = vec2(dot(street,right),dot(street,down));
    half_size = vec2(dot(size,right),dot(size,abs(down)))*.5;
    inner = vec2(dot(p,right),dot(p,down))/half_size;
    TANGENT = right;
    BINORMAL = down;
}

// Rings that raindrops leave on water: the slope they give it. Layers of cells, each cell with its own rhythm.
vec2 rings(vec2 p, float blur) {
    vec2 slope = vec2(0.0);
    for (float layer=0.0; layer<3.0; layer++) {
        float scale = 4.3+layer*2.3;
        vec2 q = p*scale+layer*17.3;
        vec2 cell = floor(q);
        float seed = hash(cell+layer*5.1);
        float beat = weather_time*(1.5+seed*.8)+seed*9.0;
        vec2 jump = vec2(hash(cell+floor(beat)*3.1),hash(cell.yx+floor(beat)*7.7));
        vec2 away = fract(q)-(jump*.4+.3);
        float r = length(away);
        float age = fract(beat);
        float w = max(.045,blur*scale);
        float x = (r-age*.30)/w;
        slope += away/max(r,.01)*x*exp(-x*x)*(1.0-age)*smoothstep(0.0,.08,age)*step(1.0-rain_falling*.9,seed); // One wave: up, then down.
    }
    return slope;
}

void fragment() {
    vec3 tone = pow(COLOR.rgb,vec3(2.2));
    vec4 broad = texture(grain,at/51.0);
    vec4 fine = texture(grain,at/8.5+.37);
    bool ground = facing.y>.5 && kind!=PAINT && kind!=ROOF && kind!=PLASTER && kind!=RUSTIC;
    float layer = LAYER[kind];
    float rough = .86;
    float metal = 0.0;
    // Where the plaster has come off, low down and under the eaves, the bricks show.
    float bare = 0.0;
    if (kind==PLASTER) {
        float weak = broad.r*.6+fine.r*.4+smoothstep(1.3,0.0,street.y-tall.x)*.10+smoothstep(1.2,0.0,tall.y-street.y)*.06;
        bare = smoothstep(.845,.852,weak);
        if (bare>.5) layer = 4.0;
    }
    vec3 picture = texture(surfaces,vec3(at/SPAN[kind],layer)).rgb;
    vec3 relief = texture(reliefs,vec3(at/SPAN[kind],layer)).rgb;
    vec2 slope = (relief.xy*2.0-1.0)*DEEP[kind];
    float height = relief.z;
    vec3 body = tone*picture*GAIN[kind];

    if (kind==ASPHALT || kind==MARKING) {
        float patch_ = smoothstep(.66,.668,broad.r);
        float crack = (1.0-smoothstep(.0,.011,abs(fine.a-.5)))*smoothstep(.45,.62,broad.g)*(1.0-patch_);
        float x = abs(street.x);
        float worn = exp(-pow((x-2.9)/.33,2.0))+exp(-pow((x-4.6)/.33,2.0)); // Where the tyres run.
        vec3 tar = vec3(.150,.149,.146)*picture*GAIN[ASPHALT]*(.80+.40*broad.b)*(1.0-.14*worn)*(1.0-.25*patch_)*(1.0-.55*crack);
        if (kind==MARKING) {
            float left = smoothstep(.30,.52,fine.g*.5+fine.r*.3+height*.35);
            body = mix(tar,tone*(.8+.25*fine.b),left);
            rough = .7;
        } else body = tar;
    } else if (kind==SETTS) {
        body *= .78+.44*broad.b;
    } else if (kind==SLABS) {
        body *= .80+.30*broad.g+.10*fine.r;
    } else if (kind==PLASTER || kind==RUSTIC) {
        float foot = street.y-tall.x;
        if (kind==RUSTIC) { // Bands of cut stone on the ground floor.
            float band = abs(fract(foot/.44)-.5)*2.0;
            float groove = smoothstep(.90,.97,band);
            slope.y += (smoothstep(.84,.93,band)-smoothstep(.95,1.0,band))*sign(fract(foot/.44)-.5)*.7;
            body *= 1.0-.45*groove;
        }
        if (bare>.5) body = picture*vec3(.42,.30,.26)*(.8+.4*fine.g);
        else {
            float run = texture(grain,vec2(at.x/3.4,at.y/38.0)).g; // Rain has drawn stripes down the wall.
            float top = smoothstep(5.0,0.0,tall.y-street.y)*.5+.35;
            body *= 1.0-.30*smoothstep(.5,.85,run)*top;
            body *= 1.0-.38*smoothstep(1.5,0.0,street.y)*(.5+fine.r); // Splashes from the street.
            body *= .88+.24*broad.b;
        }
    } else if (kind==KERB) {
        float joint = smoothstep(.985,.995,abs(fract(at.y)-.5)*2.0)*step(.5,facing.y)+smoothstep(.985,.995,abs(fract(at.x)-.5)*2.0)*step(.5,abs(facing.x));
        body = tone*(.72+.5*fine.b)*(1.0-.6*joint);
    } else if (kind==RAIL) {
        metal = .85;
        rough = .30+.25*fine.b;
        body = mix(vec3(.16,.10,.065),vec3(.42,.43,.44),step(.5,facing.y)*(.75+.25*fine.g));
    } else if (kind==GRASS) {
        vec4 blades = texture(grain,at/1.7);
        body = tone*(.42+.55*broad.b+.5*blades.b+.35*fine.g);
        slope = (blades.rg-.5)*.9;
        rough = .95;
    } else if (kind==GRATE) {
        body = tone*mix(.25,1.0,step(.45,fract(at.y*14.0)));
        rough = .5; metal = .4;
    } else if (kind==DOOR) { // Two leaves with three sunk panels each, in old varnish.
        vec2 leaf = vec2(fract(inner.x*.5+.5)*2.0,(inner.y*.5+.5)*3.0);
        vec2 q = abs(fract(leaf)-.5)*2.0;
        vec2 rim = (q-vec2(.66,.80))*vec2(half_size.x*.5,half_size.y/3.0);
        float bevel = smoothstep(-.018,0.0,max(rim.x,rim.y))*(1.0-smoothstep(0.0,.018,max(rim.x,rim.y)));
        slope = (rim.x>rim.y ? vec2(sign(fract(leaf.x)-.5),0.0) : vec2(0.0,sign(fract(leaf.y)-.5)))*bevel*.75;
        float split = smoothstep(.985,.995,1.0-abs(inner.x));
        body = tone*(.62+.5*texture(grain,at*vec2(1.9,.11)).b+.2*fine.r)*(1.0-.5*bevel)*(1.0-.8*split);
        body *= 1.0-.45*smoothstep(.5,0.0,street.y-tall.x);
        rough = .48;
    } else {
        body *= .86+.28*fine.r;
        rough = .62;
    }

    // Shade: under the tram, where a wall meets the pavement, in the joints.
    float open = ground ? tram_shade(world) : 1.0;
    if (!ground && facing.y<.5) open *= mix(.62,1.0,smoothstep(0.0,1.1,street.y));
    else if (ground && abs(street.x)>5.9) open *= mix(.70,1.0,smoothstep(8.65,7.5,abs(street.x)));
    AO = open;
    AO_LIGHT_AFFECT = .35;
    body *= mix(1.0,.55+.45*smoothstep(.1,.6,height),DEEP[kind]*.6);

    // Rain: everything darkens and shines, the hollows fill.
    float damp = wetness*(facing.y>.5 ? 1.0 : .55)*open;
    float water = 0.0;
    vec3 normal = vec3(slope,0.0);
    if (ground && kind!=RAIL && kind!=GRASS) {
        float x = abs(street.x);
        float hollow = broad.a*.44+broad.g*.40+fine.a*.14+.10*smoothstep(4.4,5.8,x)*step(x,5.9)-.07*step(5.9,x);
        float soak = kind==SETTS ? .20 : (kind==SLABS ? .07 : .04);
        float depth = hollow-mix(1.06,.560,puddle_level)+(.5-height)*soak;
        water = smoothstep(0.0,.030,depth)*step(.01,puddle_level);
        damp = max(damp,smoothstep(-.13,0.0,depth)*puddle_level);
    }
    body *= mix(1.0,metal>.5 ? .9 : .50,damp);
    body *= mix(1.0,.62,water);
    rough = mix(rough,metal>.5 ? .2 : (kind==GRASS ? .7 : .26),damp*.9);
    rough = mix(rough,.04,water);
    normal.xy *= (1.0-.35*damp)*(1.0-.94*water);
    if (water>.02 && rain_falling>.01) {
        float blur = length(fwidth(at));
        if (blur<.05) normal.xy += rings(at,blur)*water*.17*(1.0-smoothstep(.015,.05,blur));
    }
    normal.z = sqrt(max(1.0-dot(normal.xy,normal.xy),.05));

    ALBEDO = body;
    ROUGHNESS = rough;
    METALLIC = metal;
    SPECULAR = mix(.35,.5,damp);
    NORMAL_MAP = normal*.5+.5;
    if (facing.y>.5 && ground && damp>.01) {
        vec3 up = normalize(NORMAL);
        vec3 tilt = TANGENT*normal.x+BINORMAL*normal.y;
        if (mirrored) {
            // Where the reflected ray goes when the surface is tilted a little, in the picture that hangs upside down.
            vec3 turn = 2.0*(dot(up,VIEW)*tilt-dot(tilt,VIEW)*up);
            vec2 spot = vec2(SCREEN_UV.x,1.0-SCREEN_UV.y)+turn.xy*vec2(PROJECTION_MATRIX[0][0],PROJECTION_MATRIX[1][1])*.5/max(VIEW.z,.3);
            spot = clamp(spot,vec2(.002),vec2(.998));
            vec3 seen = mix(texture(mirror_soft,spot).rgb,texture(mirror,spot).rgb,water);
            RADIANCE = vec4(pow(seen,vec3(2.2))/spare*1.6,1.0); // A little more than real: a wet street should sparkle.
        } else {
            // At the lowest quality there is no mirror: a strip of sky between two dark rows of houses will do.
            vec3 ray = reflect(-VIEW,normalize(up*normal.z+tilt));
            ray = vec3(dot(ray,TANGENT),abs(dot(ray,up)),dot(ray,BINORMAL));
            float height = (8.7-sign(ray.x)*street.x)/max(abs(ray.x),.001)*ray.y; // Where it meets the houses.
            vec3 houses = mix(vec3(.42,.35,.28),vec3(.11,.09,.07),dusk);
            vec3 sky = mix(air(ray,dusk)*2.1,vec3(.50,.535,.56),dusk);
            RADIANCE = vec4(mix(houses,sky,smoothstep(3.0,17.0,height)),1.0);
        }
    }
    if (dusk>.01) {
        vec3 right = abs(facing.x)>.5 ? vec3(0.0,0.0,1.0) : vec3(1.0,0.0,0.0);
        vec3 down = abs(facing.y)>.5 ? vec3(0.0,0.0,1.0) : vec3(0.0,-1.0,0.0);
        EMISSION = body*lamp_light(street,right*normal.x+down*normal.y+facing*normal.z)*mix(open,1.0,.3);
    }
    EMISSION += headlight_on(world,mat3(INV_VIEW_MATRIX)*normalize(TANGENT*normal.x+BINORMAL*normal.y+NORMAL*normal.z),mat3(INV_VIEW_MATRIX)*VIEW,body,rough);
}
