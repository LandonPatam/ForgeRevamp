shader_type spatial;
render_mode unshaded, cull_disabled;
// The baked cabinet photograph, on a plane far behind the live parts. It is read
// by view direction, so it stays registered with them at any lens pan or zoom.
#include "res://scripts/app/AstraTone.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1280.0, 579.2);
uniform float unit = 0.00028698979; // tangent per photo pixel
// The party lights and PLAY, each rendered alone with the glow it casts (tools/render-computer.py).
uniform sampler2D lamp1 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp2 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp3 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp4 : filter_linear_mipmap, repeat_disable;
uniform sampler2D play : filter_linear_mipmap, repeat_disable;
uniform vec4 lamp_rect = vec4(620.0, 844.0, 1200.0, 352.0); // photo pixels
uniform vec4 play_rect = vec4(644.0, 620.0, 1456.0, 756.0);
uniform float lamps[4];
uniform float play_light = 1.0;
uniform float play_depth = 0.0;
const vec2 KEY_CENTER = vec2(1733.75, 977.7);
const vec2 KEY_HALF = vec2(100.5, 25.0);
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
    vec2 across = dFdx(photo) / frame;
    vec2 down = dFdy(photo) / frame;
    // Pushed in, the PLAY key shrinks away from its surround.
    float gap = 0.0;
    vec2 key = photo - KEY_CENTER;
    if (play_depth > 0.0 && all(lessThan(abs(key), KEY_HALF))) {
        key *= KEY_HALF / (KEY_HALF - vec2(3.5, 2.5) * play_depth);
        gap = any(greaterThan(abs(key), KEY_HALF)) ? 1.0 : 0.0;
        photo = KEY_CENTER + clamp(key, -KEY_HALF, KEY_HALF);
    }
    // Photo pixels are half a texture pixel in the 5120-wide layers.
    float lamp_lod = max(0.0, log2(length(across * frame) * 2.0));
    vec2 inside = clamp(photo, vec2(24.0), frame - 24.0);
    // Past the photograph the room continues from its softened edge.
    float beyond = clamp(length(photo - inside) / 90.0, 0.0, 1.0);
    vec3 near = textureGrad(cabinet, clamp(photo, vec2(1.0), frame - 1.0) / frame, across, down).rgb;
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
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    spot = (photo - play_rect.xy) / play_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        vec3 light = to_linear(textureLod(play, spot, lamp_lod).rgb) * play_light;
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    color *= 1.0 - 0.85 * gap;
    // The drive's own lamp.
    float pilot = 1.0 - smoothstep(9.0, 22.0, length(photo - vec2(1244.7, 998.4)));
    vec3 amber = vec3(1.0, 0.26, 0.015) * max(color.g, color.b);
    color = mix(color, mix(color, amber, drive_format) * drive_lamp, pilot);
    // The red lamp under the meter answers PLAY and online ready changes.
    float lamp = length(photo - vec2(1760.0, 361.8));
    color += vec3(1.0, 0.10, 0.12) * (exp(-lamp * lamp / 90.0) + 0.16 * exp(-lamp * lamp / 1500.0)) * ready_glow;
    ALBEDO = exact(color + noise(FRAGCOORD.xy) * 0.0012);
}
