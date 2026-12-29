shader_type spatial;
render_mode unshaded;
uniform vec3 tint : source_color;
uniform float hover = 0.0;

void fragment() {
    vec3 normal = normalize(NORMAL);
    float edge = pow(1.0 - abs(normal.z), 3.0);
    float light = max(0.0, dot(normal, normalize(vec3(0.75, 0.25, 0.55))));
    vec3 color = tint * (0.4 + light * 0.6);
    color += edge * vec3(0.23, 0.07, 0.095);
    ALBEDO = color * (1.0 + 0.55 * hover) + vec3(0.012, 0.004, 0.006) * hover;
}
