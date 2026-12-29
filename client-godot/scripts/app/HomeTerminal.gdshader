shader_type canvas_item;
render_mode unshaded;

// The whole desk unit in one pass: matte plastic case, recessed bezel and CRT
// glass. All distances are in pixels of the panel; text draws on top, unlit.
uniform vec2 panel_size = vec2(320.0, 240.0);
uniform vec4 glass = vec4(12.0, 12.0, 296.0, 170.0);
uniform float pad = 26.0;
uniform float unit = 1.0;
uniform float darkness = 0.0;
// +1 when the computer stands to the right of this unit, -1 to the left.
uniform float facing = 1.0;
uniform float sweep = 1.0;

float box(vec2 p, vec2 center, vec2 extent, float radius) {
    vec2 q = abs(p - center) - extent + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

float grain(vec2 p) {
    return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

void fragment() {
    vec2 p = UV * (panel_size + 2.0 * pad) - pad;
    vec2 half_size = panel_size * 0.5;
    float body = box(p, half_size, half_size, 13.0 * unit);
    float height = clamp(p.y / panel_size.y, 0.0, 1.0);
    float toward = clamp(0.5 + facing * (p.x / panel_size.x - 0.5), 0.0, 1.0);

    // Plastic: daylight from above; at night only the computer's screen lights it.
    vec3 day = mix(vec3(0.765, 0.785, 0.792), vec3(0.655, 0.678, 0.686), height);
    vec3 night = mix(vec3(0.135, 0.115, 0.125), vec3(0.330, 0.150, 0.185), toward * toward);
    night *= mix(1.08, 0.86, height);
    vec3 color = mix(day, night, darkness);
    color += grain(p) * mix(0.020, 0.012, darkness);
    float edge = 1.0 - smoothstep(0.0, 2.2 * unit, -body);
    color += edge * mix(0.13, 0.05, darkness) * (1.0 - 2.4 * height);
    color += edge * darkness * vec3(0.42, 0.08, 0.14) * pow(toward, 5.0);

    // Bezel: a dark lip sunk into the case, catching light along its lower edge.
    vec2 center = glass.xy + glass.zw * 0.5;
    float tube = box(p, center, glass.zw * 0.5, 9.0 * unit);
    float lip = box(p, center, glass.zw * 0.5 + 3.5 * unit, 12.0 * unit);
    float below = smoothstep(center.y, center.y + glass.w * 0.5, p.y);
    float rim = 1.0 - smoothstep(0.0, 1.4 * unit, abs(lip - 0.7 * unit));
    color += rim * mix(-0.10, mix(0.12, 0.05, darkness), below);
    vec3 recess = mix(vec3(0.045, 0.060, 0.064), vec3(0.120, 0.145, 0.150), below * (1.0 - 0.6 * darkness));
    color = mix(color, recess, 1.0 - smoothstep(-0.6, 0.6, lip));

    // Glass: dark phosphor, brighter toward the middle, with quiet scan lines.
    vec2 local = (p - center) / (glass.zw * 0.5);
    float middle = clamp(1.0 - dot(local, local) * 0.48, 0.0, 1.0);
    vec3 screen = mix(vec3(0.004, 0.034, 0.031), vec3(0.014, 0.098, 0.086), middle);
    screen *= 0.93 + 0.07 * cos(p.y * 6.28318 / (3.0 * max(1.0, floor(unit + 0.25))));
    float band = (p.y - glass.y) / glass.w - sweep * 1.3;
    screen += vec3(0.08, 0.30, 0.25) * exp(-band * band * 160.0) * sin(clamp(sweep, 0.0, 1.0) * 3.14159) * 0.55;
    color = mix(color, screen, 1.0 - smoothstep(-0.6, 0.6, tube));

    float shape = 1.0 - smoothstep(-0.6, 0.6, body);
    float drop = box(p - vec2(0.0, 7.0 * unit), half_size, half_size, 15.0 * unit);
    float shadow = (1.0 - smoothstep(-8.0 * unit, 17.0 * unit, drop)) * mix(0.34, 0.5, darkness);
    COLOR = vec4(mix(vec3(0.03, 0.06, 0.07), color, shape), COLOR.a * max(shape, shadow));
}
