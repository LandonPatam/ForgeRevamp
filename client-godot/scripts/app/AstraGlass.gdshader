shader_type spatial;
render_mode unshaded, cull_disabled;
// The main tube. Transparent display pixels show the lit glass; opaque ones
// (the table, settings) replace it, and clean_view hands over exact pixels.
#include "res://scripts/app/AstraLight.gdshaderinc"
uniform sampler2D display_texture : source_color, filter_linear;
uniform sampler2D channel_texture : source_color, filter_linear;
uniform float clean_view = 0.0;
uniform float projection_blend = 0.0;
uniform float channel_progress = -1.0;
uniform float reveal_progress = -1.0;

float signal_noise(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
    vec2 photo = FRAME * 0.5 + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / UNIT;
    vec3 art = workstation(photo);
    vec2 uv = mix(UV, SCREEN_UV, projection_blend);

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
    float glass = 1.0 - clean_view;
    vec3 color = art * (1.0 - shown.a) + shown.rgb;
    if (clean_view < 0.5 && shown.a < 0.9) {
        // Bright lettering blooms softly into the phosphor around it.
        float haze = 0.0;
        for (int i = 0; i < 10; i++) {
            float t = float(i) + 0.5;
            vec4 nearby = texture(display_texture, uv + vec2(cos(t * 2.4), sin(t * 2.4)) * (2.0 + t * 0.9) / vec2(textureSize(display_texture, 0)));
            haze += nearby.g * nearby.a;
        }
        color += main_tint * main_tint * haze * 0.016 * (1.0 - shown.a);
    }

    if (reveal_progress >= 0.0) {
        float p = reveal_progress;
        float arrival = UV.y * 0.69 + signal_noise(floor(UV * vec2(38.0, 38.0))) * 0.17;
        float visible_cell = smoothstep(arrival, arrival + 0.14, p * 1.12);
        color = mix(art, color, visible_cell);
        color += vec3(0.05, 0.40, 0.34) * visible_cell * (1.0 - visible_cell);
        float sweep = exp(-pow((UV.y - (p * 1.25 - 0.08)) / 0.012, 2.0));
        color += vec3(0.06, 0.36, 0.31) * sweep * sin(p * 3.14159265);
    }
    if (channel_progress >= 0.0) {
        float p = channel_progress;
        float envelope = sin(p * 3.14159265);
        float tracking = exp(-pow((UV.y - (-0.15 + p * 1.3)) / 0.055, 2.0));
        vec2 tuned = uv;
        tuned.x += (sin(UV.y * 94.0 + p * 130.0) * 0.008 + tracking * 0.045) * envelope;
        tuned.y = fract(uv.y + sin(p * 13.0) * 0.045 * envelope);
        tuned = clamp(tuned, vec2(0.0), vec2(1.0));
        vec4 before = texture(display_texture, tuned);
        vec4 after = texture(channel_texture, tuned);
        color = mix(art * (1.0 - before.a) + before.rgb, art * (1.0 - after.a) + after.rgb, smoothstep(0.40, 0.62, p));
        float snow = signal_noise(floor(UV * vec2(420.0, 420.0)) + floor(p * 38.0));
        color = mix(color, vec3(snow) * vec3(0.52, 0.86, 0.80), envelope * (0.30 + tracking * 0.24));
        color += vec3(0.06, 0.24, 0.21) * tracking * envelope;
    }
    float lines = 1.0 - 0.06 * (0.5 - 0.5 * cos(UV.y * 1507.96)) * glass;
    vec2 q = abs(UV * 2.0 - 1.0);
    float vignette = 1.0 - 0.22 * shown.a * glass * smoothstep(0.80, 1.0, max(q.x, q.y));
    ALBEDO = color * lines * vignette;
}
