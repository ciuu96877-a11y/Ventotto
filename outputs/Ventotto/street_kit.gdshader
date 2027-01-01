shader_type spatial;
render_mode cull_disabled, diffuse_burley; // As the materials from Blender: the flags are single sheets.
// Street pieces from Blender, one draw call each. UV2.x is the row of the vertex's material in the tables,
// which street_kit.gd fills. Wood, cast iron and brass also have a layer in the texture arrays.
const int ROWS = 32;
uniform vec4 tint[ROWS] : source_color;
uniform vec4 glow[ROWS] : source_color;
uniform vec4 look[ROWS]; // Roughness, metal, strength of the relief, texture layer or -1.
uniform sampler2DArray albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray normal_texture : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray roughness_texture : filter_linear_mipmap, repeat_enable;
varying flat int row;
void vertex(){
    row=int(UV2.x+.5);
    // The engine stretches the normals of a stretched instance (a tree crown); they should be flattened instead.
    NORMAL/=vec3(dot(MODEL_MATRIX[0],MODEL_MATRIX[0]),dot(MODEL_MATRIX[1],MODEL_MATRIX[1]),dot(MODEL_MATRIX[2],MODEL_MATRIX[2]));
}
void fragment(){
    vec4 surface=look[row];
    float textured=step(0.0,surface.w);
    vec3 at=vec3(UV,max(surface.w,0.0));
    vec3 grain=mix(vec3(1.0),texture(roughness_texture,at).rgb,textured);
    ALBEDO=COLOR.rgb*tint[row].rgb*mix(vec3(1.0),texture(albedo_texture,at).rgb,textured);
    ROUGHNESS=surface.x*grain.g;
    METALLIC=surface.y*grain.b;
    EMISSION=glow[row].rgb;
    NORMAL_MAP=mix(vec3(.5,.5,1.0),texture(normal_texture,at).rgb,textured);
    NORMAL_MAP_DEPTH=surface.z;
}
