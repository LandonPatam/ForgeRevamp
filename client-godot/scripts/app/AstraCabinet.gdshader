shader_type spatial;
render_mode unshaded, cull_disabled;
// The baked cabinet photograph, on a plane far behind the live parts. It is read
// by view direction, so it stays registered with them at any lens pan or zoom.
#include "res://scripts/app/AstraTone.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1251.84, 737.92);
uniform float unit = 0.00028698979; // tangent per photo pixel
// The six orange lights, each rendered alone with the glow it casts (tools/render-computer.py).
uniform sampler2D lamp1 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp2 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp3 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp4 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp5 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp6 : filter_linear_mipmap, repeat_disable;
uniform vec4 lamp_rect = vec4(540.0, 596.0, 1152.0, 804.0); // photo pixels
uniform float lamps[6];
uniform float ready_glow = 0.0;
uniform float drive_lamp = 1.0;
uniform float drive_format = 0.0;

float noise(vec2 p) {
    return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

vec3 to_linear(vec3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)); }
vec3 to_display(vec3 c) { return mix(c * 12.92, 1.055 * pow(max(c, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c)); }

void fragment() {
    vec2 photo = principal + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    // Photo pixels are half a texture pixel in the 5120-wide layers.
    float lamp_lod = max(0.0, log2(length(dFdx(photo)) * 2.0));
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
    vec2 spot = (photo - lamp_rect.xy) / lamp_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        vec3 light = to_linear(textureLod(lamp1, spot, lamp_lod).rgb) * lamps[0];
        light += to_linear(textureLod(lamp2, spot, lamp_lod).rgb) * lamps[1];
        light += to_linear(textureLod(lamp3, spot, lamp_lod).rgb) * lamps[2];
        light += to_linear(textureLod(lamp4, spot, lamp_lod).rgb) * lamps[3];
        light += to_linear(textureLod(lamp5, spot, lamp_lod).rgb) * lamps[4];
        light += to_linear(textureLod(lamp6, spot, lamp_lod).rgb) * lamps[5];
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    // The drive's own lamp.
    float pilot = 1.0 - smoothstep(9.0, 22.0, length(photo - vec2(1314.0, 1003.5)));
    vec3 amber = vec3(1.0, 0.26, 0.015) * max(color.g, color.b);
    color = mix(color, mix(color, amber, drive_format) * drive_lamp, pilot);
    // The red lamp under the meter answers PLAY and online ready changes.
    float lamp = length(photo - vec2(1782.0, 397.0));
    color += vec3(1.0, 0.10, 0.12) * (exp(-lamp * lamp / 90.0) + 0.16 * exp(-lamp * lamp / 1500.0)) * ready_glow;
    ALBEDO = exact(color + noise(FRAGCOORD.xy) * 0.0012);
}
