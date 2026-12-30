shader_type canvas_item;
render_mode unshaded;
// The Astra floppy, baked face-on in Blender (tools/render-floppy.py). Light adds
// up, so any plastic color and label comes from two renders: base (black shell
// and label) plus the light a white shell and label return, times their color.
uniform sampler2D base : filter_linear_mipmap;
uniform sampler2D light : filter_linear_mipmap;
uniform sampler2D artwork : filter_linear_mipmap;
uniform bool has_artwork = false;
uniform vec4 shell_color = vec4(0.77, 0.59, 0.28, 1.0);
const vec4 LABEL = vec4(0.3958, 0.1410, 0.9099, 0.8590); // the model's artwork plane

vec3 to_linear(vec3 c) {
    return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}
vec3 to_display(vec3 c) {
    return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308)));
}

void fragment() {
    vec4 plate = texture(base, UV);
    vec3 surface = shell_color.rgb;
    vec2 at = (UV - LABEL.xy) / (LABEL.zw - LABEL.xy);
    if (all(greaterThan(at, vec2(0.0))) && all(lessThan(at, vec2(1.0)))) {
        surface = has_artwork ? texture(artwork, at).rgb : vec3(0.88, 0.88, 0.82) * (1.0 - step(0.96, fract(at.y * 9.0)) * 0.11);
    }
    COLOR = vec4(to_display(clamp(to_linear(plate.rgb) + to_linear(texture(light, UV).rgb) * to_linear(surface), 0.0, 1.0)), plate.a);
}
