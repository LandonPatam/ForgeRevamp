shader_type spatial;
render_mode unshaded, cull_disabled;
// The main tube. Transparent display pixels show the baked screen art; opaque
// ones (the table, settings) replace it, and clean_view hands over exact pixels.
uniform sampler2D cabinet : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(1600.0, 1275.0);
uniform float unit = 0.0003515625;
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
    vec2 photo = frame * 0.5 + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec3 baked = texture(cabinet, photo / frame).rgb;
    // Pale reflections are the only near-neutral light on this glass.
    float glare = smoothstep(0.10, 0.45, min(baked.r, min(baked.g, baked.b)));
    vec3 art = baked * mix(0.95, 0.34, glare);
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
    float lines = 1.0 - 0.06 * (0.5 - 0.5 * cos(UV.y * 1507.96)) * glass;
    vec2 q = abs(UV * 2.0 - 1.0);
    float vignette = 1.0 - 0.22 * shown.a * glass * smoothstep(0.80, 1.0, max(q.x, q.y));
    ALBEDO = color * lines * vignette + baked * glare * 0.14 * shown.a * glass;
}
