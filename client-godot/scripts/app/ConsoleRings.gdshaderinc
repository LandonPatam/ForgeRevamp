// One set of evenly spaced rings, spreading from the main tube through all four
// screens. Placed in photograph coordinates, so it lines up from glass to glass.
const vec2 RING_CENTER = vec2(1280.0, 462.0);
const float RING_STEP = 34.0;

float rings(vec2 photo) {
    float reach = length(photo - RING_CENTER);
    float away = abs(fract(reach / RING_STEP) - 0.5) * RING_STEP; // photo pixels from the nearest line
    float soft = max(fwidth(reach), 0.6);
    return 1.0 - smoothstep(1.3 - soft * 0.5, 1.3 + soft, away);
}
