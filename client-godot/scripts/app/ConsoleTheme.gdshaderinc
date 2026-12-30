// The console in the chosen deck's two colors. Its light tells its own screens apart:
// warm hues come from the main tube and PLAY, violet and jade from the other three.
// Each is turned to the deck's hue, keeping its shading and the main tube's gradient.
// A new pair spreads outward along the rings.
#include "res://scripts/app/ConsoleRings.gdshaderinc"
uniform vec4 theme_from = vec4(0.0); // main hue, strength; other screens' hue, strength
uniform vec4 theme_to = vec4(0.0);
uniform float theme_from_on = 0.0; // 0: the photograph's own colors
uniform float theme_to_on = 0.0;
uniform float theme_front = 4000.0; // how far the new pair has spread, in photo pixels

const vec3 LUMA = vec3(0.30, 0.59, 0.11);

vec3 hue_color(float hue) {
    return clamp(abs(fract(vec3(hue) + vec3(0.0, 2.0, 1.0) / 3.0) * 6.0 - 3.0) - 1.0, vec3(0.0), vec3(1.0));
}

vec3 in_theme(vec3 c, vec4 pair) {
    float high = max(c.r, max(c.g, c.b));
    float low = min(c.r, min(c.g, c.b));
    float span = high - low;
    if (span < 0.004) return c;
    float hue = high == c.r ? (c.g - c.b) / span : high == c.g ? 2.0 + (c.b - c.r) / span : 4.0 + (c.r - c.g) / span;
    hue = fract(hue / 6.0);
    // 1 in the warm hues, 0 in jade through violet.
    float warm = 1.0 - smoothstep(0.17, 0.30, hue) * (1.0 - smoothstep(0.82, 0.90, hue));
    float main_turn = fract(hue - 0.97 + 0.5) - 0.5;
    float side_turn = hue - (hue < 0.62 ? 0.46 : 0.74);
    vec3 main_tint = mix(vec3(1.0), hue_color(pair.x + main_turn * 0.45), pair.y);
    vec3 side_tint = mix(vec3(1.0), hue_color(pair.z + clamp(side_turn, -0.1, 0.1) * 0.15), pair.w);
    vec3 turned = low + span * mix(side_tint, main_tint, warm);
    // A blue is darker than the red it replaces and a yellow lighter: keep the light
    // level, so dark lettering stays readable here and light lettering there.
    float wanted = dot(c, LUMA);
    float got = dot(turned, LUMA);
    if (got > wanted) turned *= pow(wanted / got, mix(0.75, 0.30, warm));
    else turned = mix(turned, vec3(1.0), 0.85 * (wanted - got) / max(1.0 - got, 0.001));
    return turned;
}

vec3 themed(vec3 c, vec2 photo) {
    float arrived = smoothstep(0.0, 90.0, theme_front - length(photo - RING_CENTER));
    vec3 before = theme_from_on > 0.5 && arrived < 1.0 ? in_theme(c, theme_from) : c;
    vec3 after = theme_to_on > 0.5 && arrived > 0.0 ? in_theme(c, theme_to) : c;
    return mix(before, after, arrived);
}

// The rings light up as a new pair passes through them.
float theme_crest(vec2 photo) {
    float away = (theme_front - 45.0 - length(photo - RING_CENTER)) / 70.0;
    return exp(-away * away);
}
