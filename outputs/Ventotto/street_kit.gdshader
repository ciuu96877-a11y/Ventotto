shader_type spatial;
render_mode cull_disabled, diffuse_burley; // As the materials from Blender: the flags are single sheets.
// Street pieces from Blender, one draw call each. UV2.x is the row of the vertex's material in the tables,
// which street_kit.gd fills. Wood, cast iron and brass also have a layer in the texture arrays.
// INSTANCE_CUSTOM: where the piece stands across and along the street, how it is turned, and which piece it is.
#include "res://street_light.gdshaderinc"
const int ROWS = 32;
const int PLAIN=0, WINDOW=1, SHOP=2, LANDMARK=3;
uniform vec4 tint[ROWS] : source_color;
uniform vec4 glow[ROWS] : source_color;
uniform vec4 look[ROWS]; // Roughness, metal, strength of the relief, texture layer or -1.
uniform int glass = -1; // Rows that the shader knows by name.
uniform int lamp = -1;
uniform int lettering = -1;
uniform int sandstone = -1;
uniform int stone = -1;
uniform int tiles = -1;
uniform int shutter = -1;
uniform int slats = -1;
const vec3 SHUTTERS[5] = vec3[](vec3(.17,.25,.17),vec3(.24,.15,.09),vec3(.20,.24,.27),vec3(.33,.31,.25),vec3(.10,.19,.18)); // Sage, chestnut, slate, sand, bottle green.
uniform sampler2DArray albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray normal_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray roughness_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
varying flat int row;
varying flat int piece;
varying flat float seed;
varying flat int house; // Which of SHUTTERS hang on it.
varying flat vec2 turn; // Sine and cosine of the piece's yaw in the street.
varying vec3 spot; // Inside the piece.
varying vec3 street;
varying vec3 leaning; // The normal in the street.

vec3 to_street(vec3 v, vec2 t) { return vec3(v.x*t.y+v.z*t.x,v.y,v.z*t.y-v.x*t.x); }

void vertex(){
    row=int(UV2.x+.5);
    piece=int(INSTANCE_CUSTOM.w+.05);
    house=int(fract(INSTANCE_CUSTOM.w+.05)*10.0);
    seed=hash(INSTANCE_CUSTOM.xy+MODEL_MATRIX[3].y*3.1);
    turn=vec2(sin(INSTANCE_CUSTOM.z),cos(INSTANCE_CUSTOM.z));
    vec3 size=vec3(dot(MODEL_MATRIX[0],MODEL_MATRIX[0]),dot(MODEL_MATRIX[1],MODEL_MATRIX[1]),dot(MODEL_MATRIX[2],MODEL_MATRIX[2]));
    if (UV2.y>0.0) { // Leaves and boughs give way to the wind.
        vec2 from=MODEL_MATRIX[3].xz;
        vec3 wind=vec3(sin(weather_time*1.3+from.x+VERTEX.y*.9),0.0,sin(weather_time*1.1+from.y*1.3+VERTEX.y*.7))*.035;
        wind+=sin(weather_time*vec3(5.1,6.3,4.7)+VERTEX.yzx*9.0)*.012;
        VERTEX+=wind*UV2.y*(1.0+1.3*rain_falling);
    }
    spot=VERTEX*sqrt(size);
    street=to_street(spot,turn)+vec3(INSTANCE_CUSTOM.x,MODEL_MATRIX[3].y,INSTANCE_CUSTOM.y);
    // The engine stretches the normals of a stretched instance (a tree crown); they should be flattened instead.
    NORMAL/=size;
    leaning=to_street(NORMAL,turn);
}

// The room behind a pane: four walls, a floor and a ceiling that are not there, found by following the eye inside.
vec3 room(vec3 from, vec3 ray, vec3 size, float luck, float lit) {
    vec3 reach=(sign(ray)*size*.5-from)/(abs(ray)+1e-4)*sign(ray)*sign(ray);
    reach=(sign(ray)*size*.5-from)/(ray+vec3(1e-5));
    float t=min(reach.x,min(reach.y,reach.z));
    vec3 hit=from+ray*t;
    vec3 paper=mix(vec3(.46,.36,.24),vec3(.30,.34,.30),fract(luck*7.3))*(.75+.5*fract(luck*3.7));
    vec3 side=paper;
    if (t==reach.y) side=ray.y>0.0 ? vec3(.62,.58,.50) : vec3(.20,.12,.07);
    else if (t==reach.z) { // The far wall: a picture, a cupboard.
        vec2 q=hit.xy-vec2((fract(luck*11.1)-.5)*1.3,-.1);
        side=mix(side,vec3(.16,.09,.05),step(abs(q.x),.42)*step(q.y,.35));
    }
    vec3 bulb=vec3(0.0,size.y*.32,-size.z*.05);
    float d=length(hit-bulb);
    vec3 day=vec3(.19,.205,.22)*(.35+.65*smoothstep(-size.z*.5,size.z*.5,hit.z))*(1.0-dusk*.9);
    return side*(day+vec3(1.0,.66,.32)*lit*2.3/(.55+d*d));
}

void fragment(){
    vec4 surface=look[row];
    float textured=step(0.0,surface.w);
    vec3 at=vec3(UV,max(surface.w,0.0));
    vec3 grit=mix(vec3(1.0),texture(roughness_texture,at).rgb,textured);
    vec3 dye=row==0 ? pow(COLOR.rgb,vec3(2.2)) : vec3(1.0); // With custom data but no colours the engine leaves COLOR black.
    ALBEDO=dye*tint[row].rgb*mix(vec3(1.0),texture(albedo_texture,at).rgb,textured);
    ROUGHNESS=surface.x*grit.g;
    METALLIC=surface.y*grit.b;
    NORMAL_MAP=mix(vec3(.5,.5,1.0),texture(normal_texture,at).rgb,textured);
    NORMAL_MAP_DEPTH=surface.z;
    vec3 shine=vec3(0.0);
    if (row==glass) {
        vec3 away=normalize((inverse(mat3(MODEL_MATRIX))*(INV_VIEW_MATRIX*vec4(-VIEW,0.0)).xyz)); // From the eye, inside the piece.
        vec3 size=piece==SHOP ? vec3(3.6,2.9,4.6) : vec3(2.5,2.5,3.6);
        vec2 middle=piece==SHOP ? vec2(0.0,1.32) : (piece==WINDOW ? vec2(0.0) : (floor(spot.xy/size.xy)+.5)*size.xy);
        float luck=fract(seed+hash(middle+2.3)*.9);
        float lit=dusk*(piece==SHOP ? step(.25,luck) : step(.42,luck))*(.45+.75*fract(luck*5.3));
        vec3 inside=room(vec3(spot.xy-middle,size.z*.5-.02),away,size,luck,lit);
        // Curtains, half drawn, in most windows.
        float drawn=mix(.95,.30,fract(luck*9.7));
        float edge=abs(spot.x-middle.x)/.39;
        float cloth=piece==WINDOW ? smoothstep(drawn,drawn+.04,edge)*step(.25,fract(luck*4.9)) : 0.0;
        vec3 folds=vec3(.50,.47,.41)*(.72+.28*sin(spot.x*95.0+sin(spot.y*3.0)*.8));
        inside=mix(inside,folds*(vec3(.34,.36,.38)*(1.0-dusk*.92)+vec3(1.0,.62,.30)*lit*.75),cloth);
        float facing=abs(dot(normalize(NORMAL),VIEW));
        float mirror=mix(.27,.10,dusk)+.73*pow(1.0-facing,5.0); // By day the street outside is far brighter than the room.
        vec3 back=vec3(away.xy,-away.z);
        vec3 seen=street_reflection(street,to_street(back,turn),grain);
        shine=mix(inside,seen,mirror);
        ALBEDO=vec3(0.0);
        ROUGHNESS=.2;
        SPECULAR=0.0;
        METALLIC=0.0;
        NORMAL_MAP_DEPTH=0.0;
    } else if (row==sandstone || row==tiles || (row==stone && piece==LANDMARK)) { // The large plain walls and roofs of the landmarks.
        vec3 out_=abs(normalize(leaning));
        vec2 wall=vec2(out_.x>out_.z ? street.z : street.x,out_.y>.9 ? street.z*2.0 : spot.y);
        vec2 block=row==tiles ? vec2(.24,.21) : vec2(1.12,.46);
        vec2 q=wall/block;
        q.x+=.5*mod(floor(q.y),2.0);
        vec2 rim=abs(fract(q)-.5)*block;
        vec4 broad=texture(grain,wall/17.0);
        vec4 fine=texture(grain,wall/2.3);
        float run=texture(grain,vec2(wall.x/3.1,wall.y/34.0)).g; // Rain has drawn stripes down the wall.
        float tone=(.80+.20*hash(floor(q)))*(.84+.30*broad.g)*(.86+.28*fine.r)*(1.0-.30*smoothstep(.5,.85,run));
        float blur=length(fwidth(wall));
        float joint=max(smoothstep(.012+blur,.0,block.x*.5-rim.x),smoothstep(.012+blur,.0,block.y*.5-rim.y))*clamp(.02/(blur+.001),.15,1.0);
        if (row==tiles) tone*=.75+.5*fract(q.y);
        else tone*=1.0-.35*smoothstep(1.4,0.0,street.y)*(.5+fine.r);
        ALBEDO*=tone*.80*(1.0-.45*joint);
        ALBEDO*=mix(1.0,.60,wetness);
        ROUGHNESS=mix(.9,.45,wetness);
        if (dusk>.01) shine=ALBEDO*lamp_light(street,normalize(leaning));
    } else if (row==lamp) shine=mix(vec3(.10,.07,.03),vec3(1.0,.60,.27)*4.2,dusk);
    else {
        if (row==shutter || row==slats) ALBEDO=SHUTTERS[house]*(row==slats ? .62 : 1.0)*(.82+.36*texture(grain,spot.xy*.7+seed).r);
        else if (row!=0 && textured<.5) ALBEDO*=.84*(.86+.28*texture(grain,street.zy*.6+street.x).g);
        shine=glow[row].rgb*(row==lettering ? mix(.5,6.0,dusk) : 1.0);
        if (row==0) {
            BACKLIGHT=ALBEDO*vec3(.9,1.0,.45)*UV.x; // The sun shines through leaves.
            ROUGHNESS=.72;
        }
        ALBEDO*=mix(1.0,.66,wetness*(1.0-METALLIC*.5));
        ROUGHNESS=mix(ROUGHNESS,ROUGHNESS*.55,wetness);
        if (dusk>.01) shine+=ALBEDO*lamp_light(street,normalize(leaning));
    }
    EMISSION=shine+headlight_on((INV_VIEW_MATRIX*vec4(VERTEX,1.0)).xyz,mat3(INV_VIEW_MATRIX)*NORMAL,mat3(INV_VIEW_MATRIX)*VIEW,ALBEDO,1.0);
}
