shader_type spatial;
render_mode unshaded, cull_disabled;
// The Party, Friends and deck tubes. The photograph supplies the glow, its falloff
// and the gasket; the live picture is light added on top of it.
#include "res://scripts/app/AstraTone.gdshaderinc"
#include "res://scripts/app/ConsoleTheme.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1280.0, 720.0);
uniform float unit = 0.00028698979;
uniform float ring_strength = 0.5;
uniform float lettering = 0.0; // 1: the picture's own violet follows the theme too
uniform float haze = 0.0; // 1: the picture sinks into the glow, soft and grainy, its blacks never black
uniform float glow_dim = 0.0; // the tube's own glow, down to black
uniform float picture_dim = 0.0;
uniform sampler2D display_texture : source_color, filter_linear;

void fragment() {
    vec2 photo = principal + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec3 baked = texture(cabinet, photo / frame).rgb;
    float glass = smoothstep(0.055, 0.13, max(baked.r, max(baked.g, baked.b)));
    // Viewport textures have no mipmaps: average this screen pixel's footprint.
    vec2 dx = dFdx(UV);
    vec2 dy = dFdy(UV);
    vec4 shown = vec4(0.0);
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            vec2 offset = (vec2(float(x), float(y)) + 0.5) / 4.0 - 0.5;
            shown += texture(display_texture, clamp(UV + dx * offset.x + dy * offset.y, vec2(0.0), vec2(1.0)));
        }
    }
    shown /= 16.0;
    // A soft halo around the lettering.
    vec2 texel = 5.0 / vec2(textureSize(display_texture, 0));
    vec3 bloom = vec3(0.0);
    for (int i = 0; i < 8; i++) {
        float angle = float(i) * 0.7853982;
        bloom += texture(display_texture, clamp(UV + vec2(cos(angle), sin(angle)) * texel * (1.0 + float(i % 2)), vec2(0.0), vec2(1.0))).rgb / 8.0;
    }
    baked = themed(baked, photo) * (1.0 - glow_dim);
    vec3 fog = baked;
    baked *= 1.0 + (ring_strength + 1.6 * theme_crest(photo)) * rings(photo) * glass;
    // Violet ink only: portraits keep their colors.
    if (lettering > 0.0) {
        float violet = smoothstep(0.0, 0.05, min(shown.r, shown.b) - shown.g);
        shown.rgb = mix(shown.rgb, themed(shown.rgb, photo), violet);
    }
    if (haze > 0.0) {
        vec3 soft = mix(shown.rgb, bloom, 0.22);
        float light = dot(soft, vec3(0.30, 0.59, 0.11));
        soft = mix(vec3(light), soft, 0.86) * vec3(0.90, 0.88, 0.80);
        float grain = fract(sin(dot(floor(UV * vec2(textureSize(display_texture, 0)) * 0.5), vec2(127.1, 311.7))) * 43758.5453) - 0.5;
        soft *= 1.0 + grain * 0.16;
        soft += fog * shown.a * (1.0 - 0.55 * light) * (1.0 + grain * 0.10);
        // Clearer on the chosen card in the middle, and none on the caption below.
        float depth = mix(0.62, 1.0, smoothstep(0.045, 0.11, abs(UV.x - 0.5))) * (1.0 - smoothstep(0.822, 0.838, UV.y));
        shown.rgb = mix(shown.rgb, soft, haze * depth * (1.0 - 0.75 * glow_dim));
    }
    vec3 color = baked * (1.0 - shown.a * glass) + (shown.rgb + bloom * 0.14) * glass;
    ALBEDO = exact(color * (1.0 - picture_dim));
}
