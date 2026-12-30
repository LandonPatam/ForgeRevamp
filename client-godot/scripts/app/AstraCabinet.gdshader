shader_type spatial;
render_mode unshaded, cull_disabled;
// The baked cabinet photograph, on a plane far behind the live parts. It is read
// by view direction, so it stays registered with them at any lens pan or zoom.
#include "res://scripts/app/AstraTone.gdshaderinc"
#include "res://scripts/app/ConsoleTheme.gdshaderinc"
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform sampler2D room : filter_linear_mipmap, repeat_disable; // the same scene, twice as wide
uniform vec4 room_rect = vec4(-1280.0, -180.0, 5120.0, 1800.0);
uniform vec2 frame = vec2(2560.0, 1440.0);
uniform vec2 principal = vec2(1280.0, 720.0);
uniform float unit = 0.00028698979; // tangent per photo pixel
// The seat lights, the heartbeat bar, PLAY and the keys, each rendered alone with the glow it casts (tools/render-computer.py).
uniform sampler2D lamp1 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp2 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp3 : filter_linear_mipmap, repeat_disable;
uniform sampler2D lamp4 : filter_linear_mipmap, repeat_disable;
uniform sampler2D play : filter_linear_mipmap, repeat_disable;
uniform sampler2D heart : filter_linear_mipmap, repeat_disable;
uniform sampler2D keys_party : filter_linear_mipmap, repeat_disable;
uniform sampler2D keys_friends : filter_linear_mipmap, repeat_disable;
uniform vec4 heart_rect = vec4(684.0, 568.0, 1772.0, 872.0);
uniform float heart_load = -1.0; // a table loading fills the bar; otherwise it beats
uniform vec4 lamp_rect = vec4(448.0, 116.0, 2008.0, 1324.0); // photo pixels
uniform vec4 play_rect = vec4(716.0, 532.0, 1720.0, 908.0);
// HOST and JOIN, and MANAGE FRIENDS: lit acrylic, and the lettering's own light.
uniform sampler2D legends_party : filter_linear_mipmap, repeat_disable;
uniform sampler2D legends_friends : filter_linear_mipmap, repeat_disable;
uniform vec4 party_rect = vec4(48.0, 328.0, 2408.0, 1112.0);
uniform vec4 friends_rect = vec4(1484.0, 384.0, 968.0, 1056.0);
uniform vec4 key_rects[9]; // host, join, manage, all, custom, precons, previous, next, edit
uniform vec4 key_states[9]; // pressed, hovered, usable, own legend
uniform float source_light = 0.0; // the lit deck source, as a row
uniform float lamps[4];
uniform float play_light = 1.0;
uniform float play_depth = 0.0;
const vec2 KEY_CENTER = vec2(1628.3, 788.6);
const vec2 KEY_HALF = vec2(84.0, 25.0);
uniform float ready_glow = 0.0;
uniform float drive_lamp = 1.0;
uniform float drive_format = 0.0;
// The switch beside the small meter is photographed up; thrown, it is its own mirror image.
uniform float switch_down = 0.0;
const vec2 SWITCH_NUT = vec2(1550.5, 273.5);

// PLAY charges the heartbeat bar: slowly the light leaves everything but the
// main computer and runs to the bar.
uniform vec4 tube_rects[3]; // Party, Friends, deck
uniform float drained = 0.0;
uniform float surge_run = 0.0; // a faint swell of light on its way, 0 to 1
uniform float surge_flow = 0.0; // and how strong
const vec2 HEART = vec2(1071.8, 788.8);
const vec4 MAIN_CASE = vec4(802.0, 20.0, 1776.0, 845.0);

float remaining(vec2 photo) {
    float away = length(max(max(MAIN_CASE.xy - photo, photo - MAIN_CASE.zw), vec2(0.0)));
    return 1.0 - 0.86 * drained * smoothstep(0.0, 24.0, away);
}

float running_light(vec2 photo) {
    float light = 0.0;
    float run = surge_run * surge_run * (3.0 - 2.0 * surge_run);
    for (int i = 0; i < 3; i++) {
        vec2 off = photo - mix(tube_rects[i].xy + tube_rects[i].zw * 0.5, HEART, mix(0.3, 1.0, run));
        light += (i == 2 ? 1.0 : 0.6) * exp(-dot(off, off) / 14000.0);
    }
    return light * sin(surge_run * 3.14159265) * surge_flow;
}

float noise(vec2 p) {
    return fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
}

vec3 to_linear(vec3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)); }
vec3 to_display(vec3 c) { return mix(c * 12.92, 1.055 * pow(max(c, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c)); }

// The model's heartbeat: two beats running outward from the middle, then a rest.
float heartbeat(float x) {
    if (heart_load >= 0.0) return mix(0.08, 0.85, 1.0 - smoothstep(-3.0, 3.0, x - mix(976.0, 1168.0, heart_load)));
    float segment = abs(x - 1071.8) / 6.2;
    float t = mod(TIME, 1.25) * 24.0;
    float first = smoothstep(0.0, 2.0, t) * exp(-pow((segment - 2.4 * max(0.0, t - 1.5)) / 5.0, 2.0));
    float second = 0.42 * smoothstep(5.5, 8.0, t) * exp(-pow((segment - 2.6 * max(0.0, t - 8.0)) / 5.0, 2.0));
    return 0.10 + 0.88 * max(first, second);
}

// The mana meter's needle: 0 to 1 across its scale.
uniform float needle = 0.0;
const vec2 NEEDLE_PIVOT = vec2(1649.2, 292.0);
// The little scope's trace, a signature of the deck's mana curve.
uniform float curve[8];
uniform float trace_clock = 0.0;
uniform float trace_rush = 0.0; // a table loading
const vec4 SCOPE = vec4(1548.0, 580.0, 143.0, 90.0);
// One light per online friend; `signal_flash` greets a new one.
uniform sampler2D signal : filter_linear_mipmap, repeat_disable;
uniform vec4 signal_rect = vec4(1680.0, 448.0, 772.0, 992.0);
uniform float friends_lit = 0.0;
uniform float signal_flash = 0.0;

float trace(float x) {
    float height = 0.0;
    for (int i = 0; i < 8; i++) {
        float turns = 1.0 + float(i) * 0.82;
        height += curve[i] * sin(x * turns * 6.2832 + trace_clock * (0.9 + 0.23 * float(i)) + float(i) * 1.7);
    }
    height += trace_rush * 0.55 * sin(x * 71.0 + trace_clock * 9.0) * sin(x * 13.0 - trace_clock * 5.0);
    height /= sqrt(1.0 + height * height); // rounds off instead of clipping
    return height * smoothstep(0.0, 0.14, x) * (1.0 - smoothstep(0.86, 1.0, x));
}

vec3 instruments(vec3 color, vec2 photo) {
    vec2 at = photo - NEEDLE_PIVOT;
    if (abs(at.x) < 34.0 && at.y < 2.0 && at.y > -36.0) {
        float angle = mix(-0.90, 0.90, needle);
        vec2 way = vec2(sin(angle), -cos(angle));
        float along = dot(at, way);
        float off = abs(at.x * way.y - at.y * way.x);
        float soft = max(fwidth(at.x), 0.3) * 0.8;
        float line = (1.0 - smoothstep(0.55, 0.55 + soft, off)) * step(4.5, along) * (1.0 - smoothstep(30.0, 30.0 + soft, along));
        color = mix(color, color * vec3(0.10, 0.05, 0.07), line);
    }
    vec2 spot = (photo - SCOPE.xy) / SCOPE.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        // Distance to the curve itself, so steep parts are no thinner.
        float middle = SCOPE.y + SCOPE.w * 0.5;
        float reach = SCOPE.w * 0.40;
        float away = 1000.0;
        vec2 last = vec2(-10.0, middle - trace(clamp(spot.x - 10.0 / SCOPE.z, 0.0, 1.0)) * reach - photo.y);
        for (int i = 1; i <= 10; i++) {
            float x = -10.0 + 2.0 * float(i);
            vec2 next = vec2(x, middle - trace(clamp(spot.x + x / SCOPE.z, 0.0, 1.0)) * reach - photo.y);
            vec2 along = next - last;
            away = min(away, length(last + along * clamp(-dot(last, along) / dot(along, along), 0.0, 1.0)));
            last = next;
        }
        color += vec3(1.0, 0.36, 0.62) * (1.0 - smoothstep(0.5, 1.5, away)) + vec3(1.0, 0.06, 0.24) * 0.42 * exp(-away * away / 16.0);
    }
    return color;
}

// How far the light bar is lit here: whole segments, each breathing a little behind
// the last, and around them one smooth glow.
float signal_level(vec2 photo) {
    float x = photo.x;
    float segment = clamp((x - 2056.3) / 16.375, 0.0, 7.99);
    float index = floor(segment);
    float lit = clamp(friends_lit - index, 0.0, 1.0);
    float breath = 0.80 + 0.20 * sin(TIME * 1.6 - index * 0.55);
    float greeting = signal_flash * exp(-pow((index - 9.0 * (1.0 - signal_flash)) / 1.4, 2.0));
    float end = 2056.3 + 16.375 * friends_lit;
    float glow = (1.0 - smoothstep(end - 45.0, end + 45.0, x)) * min(friends_lit, 1.0) * 0.44 + signal_flash * 0.35;
    float lens = 1.0 - smoothstep(5.5, 8.5, abs(photo.y - 771.5));
    return mix(glow, lit * breath * 0.55 + greeting, lens);
}

void fragment() {
    vec2 photo = principal + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    vec2 whole = photo;
    vec2 across = dFdx(photo) / frame;
    vec2 down = dFdy(photo) / frame;
    // Pushed in, the PLAY key shrinks away from its surround.
    float gap = 0.0;
    vec2 key = photo - KEY_CENTER;
    if (play_depth > 0.0 && all(lessThan(abs(key), KEY_HALF))) {
        key *= KEY_HALF / (KEY_HALF - vec2(2.7, 1.9) * play_depth);
        gap = any(greaterThan(abs(key), KEY_HALF)) ? 1.0 : 0.0;
        photo = KEY_CENTER + clamp(key, -KEY_HALF, KEY_HALF);
    }
    float hover = 0.0;
    for (int i = 0; i < 9; i++) {
        vec2 middle = key_rects[i].xy + key_rects[i].zw * 0.5;
        vec2 extent = key_rects[i].zw * 0.5;
        vec2 at = photo - middle;
        if (any(greaterThan(abs(at), extent))) continue;
        hover = key_states[i].y * key_states[i].z * (1.0 - key_states[i].x);
        if (key_states[i].x <= 0.0) break;
        at *= extent / (extent - vec2(2.6, 1.8) * key_states[i].x);
        gap = any(greaterThan(abs(at), extent)) ? 1.0 : 0.0;
        photo = middle + clamp(at, -extent, extent);
        break;
    }
    // Photo pixels are half a texture pixel in the 5120-wide layers.
    float lamp_lod = max(0.0, log2(length(across * frame) * 2.0));
    vec2 lever = photo - SWITCH_NUT;
    float thrown = switch_down * (1.0 - smoothstep(0.80, 1.0, length(lever / vec2(20.0, 32.0))));
    vec3 near = textureGrad(cabinet, clamp(photo, vec2(1.0), frame - 1.0) / frame, across, down).rgb;
    if (thrown > 0.0) near = mix(near, textureGrad(cabinet, (SWITCH_NUT + lever * vec2(1.0, -1.0)) / frame, across, down).rgb, thrown);
    // Past the photograph the same scene goes on in a wider, softer picture.
    vec2 place = (photo - room_rect.xy) / room_rect.zw;
    vec3 around = textureGrad(room, clamp(place, vec2(0.002), vec2(0.998)), dFdx(whole) / room_rect.zw, dFdy(whole) / room_rect.zw).rgb;
    vec2 past = max(max(room_rect.xy - photo, photo - room_rect.xy - room_rect.zw), vec2(0.0));
    around *= exp(-length(past) / 260.0);
    vec2 rim = min(photo, frame - photo);
    vec3 color = mix(around, near, smoothstep(2.0, 60.0, min(rim.x, rim.y)));
    color = instruments(color, photo);
    float left = remaining(photo);
    color *= left * (1.0 + 1.6 * running_light(photo));
    vec2 spot = (photo - lamp_rect.xy) / lamp_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        vec3 light = to_linear(textureLod(lamp1, spot, lamp_lod).rgb) * lamps[0];
        light += to_linear(textureLod(lamp2, spot, lamp_lod).rgb) * lamps[1];
        light += to_linear(textureLod(lamp3, spot, lamp_lod).rgb) * lamps[2];
        light += to_linear(textureLod(lamp4, spot, lamp_lod).rgb) * lamps[3];
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    spot = (photo - signal_rect.xy) / signal_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0))))
        color = to_display(clamp(to_linear(color) + to_linear(textureLod(signal, spot, lamp_lod).rgb) * signal_level(photo), vec3(0.0), vec3(1.0)));
    spot = (photo - heart_rect.xy) / heart_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0))))
        color = to_display(clamp(to_linear(color) + to_linear(textureLod(heart, spot, lamp_lod).rgb) * heartbeat(photo.x), vec3(0.0), vec3(1.0)));
    spot = (photo - play_rect.xy) / play_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        vec3 light = to_linear(textureLod(play, spot, lamp_lod).rgb) * play_light;
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    spot = (photo - party_rect.xy) / party_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        vec4 key_state = photo.x < 536.0 ? key_states[0] : key_states[1];
        // Their glows run into each other on the panel between.
        key_state.yz = mix(key_states[0].yz, key_states[1].yz, smoothstep(522.0, 550.0, photo.x));
        vec3 light = to_linear(textureLod(keys_party, spot, lamp_lod).rgb) + to_linear(textureLod(legends_party, spot, lamp_lod).rgb) * key_state.w;
        light *= mix(0.10, 1.0 + 0.4 * key_state.y, key_state.z) * left * left;
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    spot = (photo - friends_rect.xy) / friends_rect.zw;
    if (all(greaterThan(spot, vec2(0.0))) && all(lessThan(spot, vec2(1.0)))) {
        vec3 light = to_linear(textureLod(keys_friends, spot, lamp_lod).rgb) + to_linear(textureLod(legends_friends, spot, lamp_lod).rgb) * key_states[2].w;
        light *= mix(0.10, 1.0 + 0.4 * key_states[2].y, key_states[2].z) * left * left;
        color = to_display(clamp(to_linear(color) + light, vec3(0.0), vec3(1.0)));
    }
    color *= 1.0 + 0.22 * hover;
    // The chosen deck source: its jade light, and its lettering a little brighter.
    vec2 pip = photo - vec2(231.0, 1094.0 + 50.7 * source_light);
    float off = length(max(abs(pip) - vec2(1.6, 8.2), vec2(0.0)));
    color = mix(color, vec3(0.13, 1.0, 0.82) * left, 1.0 - smoothstep(0.7, 1.7, off));
    color += vec3(0.0, 0.50, 0.38) * exp(-off * off / 26.0) * 0.55 * left;
    vec2 cap = abs(photo - vec2(313.5, 1092.7 + 50.6 * source_light));
    if (cap.x < 66.0 && cap.y < 20.0) color *= 1.18;
    color *= 1.0 - 0.85 * gap;
    color = themed(clamp(color, vec3(0.0), vec3(1.0)), photo);
    // The drive's own lamp.
    float pilot = 1.0 - smoothstep(7.0, 17.0, length(photo - vec2(1252.9, 804.9)));
    vec3 amber = vec3(1.0, 0.26, 0.015) * max(color.r, max(color.g, color.b));
    color = mix(color, mix(color, amber, drive_format) * drive_lamp, pilot);
    // The red lamp under the meter answers PLAY and online ready changes.
    float lamp = length(photo - vec2(1650.0, 316.2));
    color += vec3(1.0, 0.10, 0.12) * (exp(-lamp * lamp / 90.0) + 0.16 * exp(-lamp * lamp / 1500.0)) * ready_glow;
    ALBEDO = exact(color + noise(FRAGCOORD.xy) * 0.0012);
}
