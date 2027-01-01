shader_type canvas_item;
// Rough wet asphalt draws every light out into a long upright streak: the picture of the mirror, smeared that way.
uniform sampler2D picture : filter_linear, repeat_disable;

void fragment() {
    vec3 sum = vec3(0.0);
    float all = 0.0;
    for (int i=-7; i<=7; i++) {
        float far = float(i)/7.0;
        float weight = exp(-far*far*2.2);
        vec2 at = UV+vec2(.0035*(float((i*3+21)%5)-2.0),far*.11);
        vec3 c = texture(picture,at).rgb;
        sum += c*c*weight; // Squared is close enough to linear light.
        all += weight;
    }
    COLOR = vec4(sqrt(sum/all),1.0);
}
