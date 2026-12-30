shader_type spatial;
render_mode unshaded, cull_disabled;
// The main tube. Transparent display pixels show its glow; opaque
// ones (the table, settings) replace it, and clean_view hands over exact pixels.
#include "res://scripts/app/AstraTone.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1251.84, 737.92);
uniform float unit = 0.00028698979;
uniform sampler2D display_texture : source_color, filter_linear;
uniform sampler2D channel_texture : source_color, filter_linear;
uniform float brightness = 1.0;
uniform float clean_view = 0.0;
uniform float projection_blend = 0.0;
uniform float channel_progress = -1.0;
uniform float reveal_progress = -1.0;

float signal_noise(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
    vec2 photo = principal + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec3 baked = texture(cabinet, photo / frame).rgb;
    // The tube's own glow: the photographed screen's sunset (salmon, hot coral,
    // magenta, gold blooming at its heart) without its line artwork. The
    // photograph still supplies the dark gasket.
    vec3 art = mix(vec3(0.86, 0.39, 0.36), vec3(1.0, 0.32, 0.42), smoothstep(0.0, 0.46, UV.x));
    art = mix(art, vec3(0.88, 0.14, 0.43), smoothstep(0.44, 0.96, UV.x));
    art *= 1.0 - 0.16 * smoothstep(0.35, 0.80, length(UV - 0.5));
    vec2 sun = mat2(vec2(0.97, -0.24), vec2(0.24, 0.97)) * (UV - vec2(0.47, 0.53));
    art = mix(art, vec3(1.0, 0.82, 0.45), 0.80 * exp(-dot(sun * vec2(3.0, 6.6), sun * vec2(3.0, 6.6))));
    // Turned down from the photograph, so it glows without glaring.
    art = mix(vec3(dot(art, vec3(0.30, 0.59, 0.11))), art, 0.94) * 0.94;
    art *= smoothstep(0.12, 0.60, baked.r);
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
    float gain = mix(1.0, brightness, glass);
    vec3 color = art * (1.0 - shown.a) + shown.rgb * gain;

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
        vec2 tuned = uv;
        tuned.x += (sin(UV.y * 94.0 + p * 130.0) * 0.008 + tracking * 0.045) * envelope;
        tuned.y = fract(uv.y + sin(p * 13.0) * 0.045 * envelope);
        tuned = clamp(tuned, vec2(0.0), vec2(1.0));
        vec4 before = texture(display_texture, tuned);
        vec4 after = texture(channel_texture, tuned);
        color = mix(art * (1.0 - before.a) + before.rgb * gain, art * (1.0 - after.a) + after.rgb * gain, smoothstep(0.40, 0.62, p));
        float snow = signal_noise(floor(UV * vec2(420.0, 420.0)) + floor(p * 38.0));
        color = mix(color, vec3(snow) * vec3(0.90, 0.52, 0.46), envelope * (0.30 + tracking * 0.24));
        color += vec3(0.26, 0.11, 0.08) * tracking * envelope;
    }
    // Scan lines, few enough to stay clear of the pixel grid at small windows
    // (they soften if they ever get too close), and a faint band rolling down.
    const float LINES = 104.0;
    float spacing = 1.0 / max(1e-5, fwidth(UV.y) * LINES);
    float lines = 1.0 - 0.27 * smoothstep(1.8, 2.8, spacing) * (0.5 + 0.5 * cos(UV.y * LINES * 6.2831853)) * glass;
    float roll = fract(UV.y - TIME * 0.07);
    lines *= 1.0 + 0.05 * exp(-pow((roll - 0.5) / 0.10, 2.0)) * glass;
    vec2 q = abs(UV * 2.0 - 1.0);
    float vignette = 1.0 - 0.22 * shown.a * glass * smoothstep(0.80, 1.0, max(q.x, q.y));
    vignette *= 1.0 - 0.20 * glass * smoothstep(0.55, 1.35, length(q));
    ALBEDO = exact(color * lines * vignette);
}
