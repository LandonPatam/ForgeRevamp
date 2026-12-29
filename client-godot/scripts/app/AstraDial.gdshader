shader_type spatial;
render_mode unshaded;
uniform vec3 tint : source_color;

void fragment() {
    vec3 normal = normalize(NORMAL);
    float edge = pow(1.0 - abs(normal.z), 3.0);
    float light = max(0.0, dot(normal, normalize(vec3(0.75, 0.25, 0.55))));
    vec3 color = tint * (0.4 + light * 0.6);
    color += edge * vec3(0.12, 0.08, 0.17);
    ALBEDO = color;
}
