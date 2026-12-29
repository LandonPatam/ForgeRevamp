shader_type spatial;
render_mode unshaded, cull_disabled;
// The photographed workstation, on a plane far behind the live parts. It is read
// by view direction, so it stays registered with them at any lens pan or zoom.
#include "res://scripts/app/AstraLight.gdshaderinc"
uniform sampler2D lamp1 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp2 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp3 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp4 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp5 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp6 : filter_linear_mipmap, repeat_disable;
uniform sampler2D play : filter_linear_mipmap, repeat_disable;
uniform float lamps[6];
uniform float play_light = 1.0;
uniform float ready_glow = 0.0;
uniform float drive = 1.0;
uniform float drive_format = 0.0;
// PLAY, HOST, JOIN, MANAGE, INVITE: press, hover, enabled, blank (a live caption replaces the engraving).
uniform vec4 keys[5];
const vec4 KEY_RECTS[5] = vec4[5](
    vec4(1562.0, 944.0, 1735.0, 1004.0), vec4(134.0, 786.0, 260.0, 835.0), vec4(279.0, 786.0, 405.0, 834.0),
    vec4(1970.0, 785.0, 2095.0, 833.0), vec4(2114.0, 785.0, 2239.0, 834.0));

float noise(vec2 p) {
    return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

// Lamp plates are 384x512 photo pixels, their top edge at the frame's middle.
vec3 plate(sampler2D light, float center, vec2 photo, float level) {
    vec2 uv = (photo - vec2(center - 192.0, 720.0)) / vec2(384.0, 512.0);
    vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
    return textureLod(light, uv, 0.0).rgb * inside.x * inside.y * level;
}

void fragment() {
    vec2 photo = FRAME * 0.5 + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / UNIT;
    float gain = 1.0;
    float blank = 0.0;
    float blank_row = 0.0;
    for (int i = 0; i < 5; i++) {
        vec4 rect = KEY_RECTS[i];
        vec2 middle = (rect.xy + rect.zw) * 0.5;
        vec2 q = abs(photo - middle) - (rect.zw - rect.xy) * 0.5;
        float on_key = 1.0 - smoothstep(-2.0, 0.5, max(q.x, q.y));
        float lettering = 1.0 - smoothstep(8.0, 13.0, abs(photo.y - middle.y));
        lettering *= 1.0 - smoothstep(-10.0, -6.0, q.x);
        if (i > 0 && lettering > 0.0) {
            blank = lettering * keys[i].w;
            blank_row = middle.y - 14.0;
        }
        photo.y -= 2.2 * keys[i].x * on_key;
        gain *= 1.0 + on_key * (0.55 * keys[i].y * keys[i].z - 0.35 * keys[i].x - (i > 0 ? 0.45 * (1.0 - keys[i].z) : 0.0));
    }
    vec2 inside = clamp(photo, vec2(16.0), FRAME - 16.0);
    vec3 color = workstation(clamp(photo, vec2(1.0), FRAME - 1.0));
    if (blank > 0.0) color = mix(color, workstation(vec2(photo.x, blank_row)), blank);
    // Past the photograph the room continues from its softened edge.
    float beyond = clamp(length(photo - inside) / 90.0, 0.0, 1.0);
    if (beyond > 0.0) {
        vec3 room = vec3(0.0);
        vec2 inward = sign(FRAME * 0.5 - photo) * step(vec2(1.0), abs(photo - inside));
        for (int i = 0; i < 12; i++) {
            vec2 uv = (inside + inward * vec2(4.0, 5.0) * float(i)) / FRAME;
            room += relit(textureLod(cabinet, uv, 2.0).rgb, textureLod(spill, uv, 2.0).rgb) / 12.0;
        }
        color = mix(color, room, smoothstep(0.0, 0.25, beyond));
    }
    // The drive's own pilot lamp: green, blinking with activity, amber for FORMAT.
    float pilot = 1.0 - smoothstep(5.0, 16.0, length(photo - vec2(1221.6, 992.0)));
    float pilot_light = max(color.r, max(color.g, color.b));
    vec3 pilot_color = mix(color, pilot_light * vec3(1.0, 0.56, 0.12), drive_format);
    color = mix(color, pilot_color * mix(0.22, 1.25, drive), pilot);
    if (photo.y > 720.0 && photo.y < 1232.0) {
        color += plate(lamp1, 958.0, photo, lamps[0]) + plate(lamp2, 996.5, photo, lamps[1]) + plate(lamp3, 1035.5, photo, lamps[2]);
        color += plate(lamp4, 1074.5, photo, lamps[3]) + plate(lamp5, 1113.5, photo, lamps[4]) + plate(lamp6, 1152.5, photo, lamps[5]);
        color += plate(play, 1649.0, photo, play_light);
    }
    color *= gain;
    // The red lamp under the meter answers PLAY and online ready changes.
    float lamp = length(photo - vec2(1681.5, 461.5));
    color += vec3(1.0, 0.16, 0.14) * (0.5 * exp(-lamp * lamp / 160.0) + 0.22 * exp(-lamp * lamp / 2200.0)) * ready_glow;
    ALBEDO = max(color + noise(FRAGCOORD.xy) * 0.006, vec3(0.0));
}
