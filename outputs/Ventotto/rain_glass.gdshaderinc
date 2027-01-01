// Water on a window: small still beads, larger ones running down, and the fan that the wiper keeps clear.
// Included by the two glass shaders; each says in behind() what is seen through a bead.
global uniform float weather_time;
global uniform float glass_water; // How wet the windows are, 0..1.
uniform vec2 glass_size = vec2(0.8,0.8);
uniform bool wiped = false; // Only the windshield has a wiper.
uniform vec2 from_pivot; // From the wiper's pivot to the middle of this pane.
uniform sampler2D wiped_at : filter_nearest; // weather_time when each strip was last wiped, a full circle of strips around the pivot.
float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
vec3 droplet(vec2 uv, float scale) {
    vec2 grid=uv*glass_size*scale;
    vec2 cell=floor(grid);
    float seed=hash(cell);
    vec2 p=fract(grid)-vec2(.22+.56*seed,.25+.5*hash(cell+8.7));
    p.y += sin(weather_time*(.18+seed*.25)+seed*6.28)*.08;
    float r=length(p*vec2(1.0,1.2));
    float radius=.075+.11*seed;
    float mask=smoothstep(radius,radius*.65,r)*step(.32,seed);
    return vec3(p*mask,mask);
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
void fragment() {
    float water=glass_water;
    if(wiped) water*=wiper_fan(from_pivot+(UV-.5)*vec2(glass_size.x,-glass_size.y));
    vec3 small=droplet(UV,43.0);
    vec3 large=droplet(vec2(UV.x,UV.y-weather_time*.028),14.0);
    float drops=clamp(small.z*.65+large.z,0.0,1.0)*water;
    vec2 distortion=(small.xy*.007+large.xy*.022)*water;
    vec3 refracted=behind(SCREEN_UV+distortion,small.xy+large.xy,glass_water);
    ALBEDO=mix(vec3(.53,.65,.66),refracted,.65);
    EMISSION=refracted*drops*.38;
    ROUGHNESS=.055+water*.10;
    METALLIC=.0;
    SPECULAR=.85;
    NORMAL_MAP=normalize(vec3(-(small.xy+large.xy)*water*2.8,1.0))*.5+.5;
    ALPHA=.035+drops*.48;
}
