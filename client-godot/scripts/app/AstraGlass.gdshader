shader_type spatial;
render_mode unshaded, cull_disabled;
// The main tube. Transparent display pixels show its glow; opaque
// ones (the table, settings) replace it, and clean_view hands over exact pixels.
#include "res://scripts/app/AstraTone.gdshaderinc"
#include "res://scripts/app/ConsoleTheme.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1280.0, 720.0);
uniform float unit = 0.00028698979;
uniform sampler2D sunset : filter_linear_mipmap, repeat_disable;
uniform sampler2D display_texture : source_color, filter_linear;
uniform sampler2D channel_texture : source_color, filter_linear;
uniform float clean_view = 0.0;
uniform float projection_blend = 0.0;
uniform float channel_progress = -1.0;
uniform float reveal_progress = -1.0;

uniform float glass_aspect = 1.0;

// A window-shaped picture (startup, settings, the table) keeps its proportions on the
// nearly square tube: it fills the height and its sides wait past the glass, coming
// into view as the lens moves in. The console's own square picture fits as it is.
vec2 fitted(vec2 uv, sampler2D picture) {
    vec2 extent = vec2(textureSize(picture, 0));
    float wide = extent.x / extent.y / glass_aspect;
    return wide > 1.04 ? vec2(0.5 + (uv.x - 0.5) / wide, uv.y) : uv;
}

float signal_noise(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
    vec2 photo = principal + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec3 baked = texture(cabinet, photo / frame).rgb;
    // The screen's own picture, a sunset with faint rings. The photograph
    // still supplies the dark gasket.
    vec3 art = texture(sunset, UV).rgb;
    art = mix(art, vec3(1.0, 0.62, 0.50), rings(photo) * (0.20 + 0.45 * theme_crest(photo)));
    art = themed(art, photo);
    art *= smoothstep(0.10, 0.36, baked.r);
    vec2 uv = mix(fitted(UV, display_texture), SCREEN_UV, projection_blend);

    // Viewport textures have no mipmaps: average this screen pixel's footprint.
    vec4 shown = texture(display_texture, uv);
    if (clean_view < 0.999) {
        vec2 dx = dFdx(uv);
        vec2 dy = dFdy(uv);
        vec4 filtered = vec4(0.0);
        for (int y = 0; y < 4; y++) {
            for (int x = 0; x < 4; x++) {
                vec2 offset = (vec2(float(x), float(y)) + 0.5) / 4.0 - 0.5;
                filtered += texture(display_texture, clamp(uv + dx * offset.x + dy * offset.y, vec2(0.0), vec2(1.0)));
            }
        }
        shown = mix(filtered / 16.0, shown, smoothstep(0.85, 1.0, clean_view));
    }
    vec3 color = art * (1.0 - shown.a) + shown.rgb;

    if (reveal_progress >= 0.0) {
        float p = reveal_progress;
        float arrival = UV.y * 0.69 + signal_noise(floor(UV * vec2(38.0, 38.0))) * 0.17;
        float visible_cell = smoothstep(arrival, arrival + 0.14, p * 1.12);
        color = mix(art, color, visible_cell);
        color += vec3(0.42, 0.20, 0.07) * visible_cell * (1.0 - visible_cell);
        float sweep = exp(-pow((UV.y - (p * 1.25 - 0.08)) / 0.012, 2.0));
        color += vec3(0.38, 0.20, 0.08) * sweep * sin(p * 3.14159265);
    }
    if (channel_progress >= 0.0) {
        float p = channel_progress;
        float envelope = sin(p * 3.14159265);
        float tracking = exp(-pow((UV.y - (-0.15 + p * 1.3)) / 0.055, 2.0));
        vec2 next = mix(fitted(UV, channel_texture), SCREEN_UV, projection_blend);
        float shake = (sin(UV.y * 94.0 + p * 130.0) * 0.008 + tracking * 0.045) * envelope;
        float roll = fract(uv.y + sin(p * 13.0) * 0.045 * envelope);
        vec4 before = texture(display_texture, clamp(vec2(uv.x + shake, roll), vec2(0.0), vec2(1.0)));
        vec4 after = texture(channel_texture, clamp(vec2(next.x + shake, roll), vec2(0.0), vec2(1.0)));
        color = mix(art * (1.0 - before.a) + before.rgb, art * (1.0 - after.a) + after.rgb, smoothstep(0.40, 0.62, p));
        float snow = signal_noise(floor(UV * vec2(420.0, 420.0)) + floor(p * 38.0));
        color = mix(color, vec3(snow) * vec3(0.90, 0.52, 0.46), envelope * (0.30 + tracking * 0.24));
        color += vec3(0.26, 0.11, 0.08) * tracking * envelope;
    }
    ALBEDO = exact(color);
}
