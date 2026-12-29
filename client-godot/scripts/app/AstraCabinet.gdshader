shader_type spatial;
render_mode unshaded, cull_disabled;
// The baked cabinet photograph, on a plane far behind the live parts. It is read
// by view direction, so it stays registered with them at any lens pan or zoom.
uniform sampler2D cabinet : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(1600.0, 1275.0);
uniform float unit = 0.0003515625; // tangent per photo pixel (64 mm lens)
uniform float ready_glow = 0.0;

float noise(vec2 p) {
    return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

void fragment() {
    vec2 photo = frame * 0.5 + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec2 inside = clamp(photo, vec2(24.0), frame - 24.0);
    // Past the photograph the room continues from its softened edge.
    float beyond = clamp(length(photo - inside) / 90.0, 0.0, 1.0);
    vec3 near = texture(cabinet, clamp(photo, vec2(1.0), frame - 1.0) / frame).rgb;
    // Averaged along the edge only, so the floor line runs on unbroken.
    vec3 room = vec3(0.0);
    vec2 inward = sign(frame * 0.5 - photo) * step(vec2(1.0), abs(photo - inside));
    for (int i = 0; i < 12; i++) room += textureLod(cabinet, (inside + inward * vec2(7.0, 2.0) * float(i)) / frame, 1.0).rgb / 12.0;
    vec3 color = mix(near, room, smoothstep(0.0, 0.25, beyond));
    // The red lamp under the meter answers PLAY and online ready changes.
    float lamp = length(photo - vec2(1253.0, 430.0));
    color += vec3(1.0, 0.10, 0.12) * (exp(-lamp * lamp / 90.0) + 0.16 * exp(-lamp * lamp / 1500.0)) * ready_glow;
    ALBEDO = max(color + noise(FRAGCOORD.xy) * 0.0012, vec3(0.0));
}
