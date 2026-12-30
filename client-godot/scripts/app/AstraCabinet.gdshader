shader_type spatial;
render_mode unshaded, cull_disabled;
// The baked cabinet photograph, on a plane far behind the live parts. It is read
// by view direction, so it stays registered with them at any lens pan or zoom.
#include "res://scripts/app/AstraTone.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1251.84, 737.92);
uniform float unit = 0.00028698979; // tangent per photo pixel
uniform float ready_glow = 0.0;
uniform float drive_lamp = 1.0;
uniform float drive_format = 0.0;

float noise(vec2 p) {
    return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

void fragment() {
    vec2 photo = principal + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec2 inside = clamp(photo, vec2(24.0), frame - 24.0);
    // Past the photograph the room continues from its softened edge.
    float beyond = clamp(length(photo - inside) / 90.0, 0.0, 1.0);
    vec3 near = texture(cabinet, clamp(photo, vec2(1.0), frame - 1.0) / frame).rgb;
    // Averaged along the edge only, so the floor line runs on unbroken.
    vec3 room = vec3(0.0);
    vec2 inward = sign(frame * 0.5 - photo) * step(vec2(1.0), abs(photo - inside));
    for (int i = 0; i < 12; i++) room += textureLod(cabinet, (inside + inward * vec2(7.0, 2.0) * float(i)) / frame, 1.0).rgb / 12.0;
    vec3 color = mix(near, room, smoothstep(0.0, 0.25, beyond));
    color = mix(color, vec3(0.012, 0.005, 0.008), smoothstep(0.0, 340.0, length(photo - inside)));
    // The drive's own lamp.
    float pilot = 1.0 - smoothstep(9.0, 22.0, length(photo - vec2(1314.0, 1003.5)));
    vec3 amber = vec3(1.0, 0.26, 0.015) * max(color.g, color.b);
    color = mix(color, mix(color, amber, drive_format) * drive_lamp, pilot);
    // The red lamp under the meter answers PLAY and online ready changes.
    float lamp = length(photo - vec2(1782.0, 397.0));
    color += vec3(1.0, 0.10, 0.12) * (exp(-lamp * lamp / 90.0) + 0.16 * exp(-lamp * lamp / 1500.0)) * ready_glow;
    ALBEDO = exact(color + noise(FRAGCOORD.xy) * 0.0012);
}
