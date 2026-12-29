// The baked workstation, relit: a dark photograph plus separately rendered
// screen glow and lamps. The passes add up in display-encoded values, which the
// Compatibility renderer also writes out unchanged, so nothing is converted.
uniform sampler2D cabinet : filter_linear_mipmap, repeat_disable;
uniform sampler2D spill : filter_linear_mipmap, repeat_disable;
uniform vec3 main_tint = vec3(0.016, 0.929, 0.859);
uniform vec3 party_tint = vec3(0.71, 0.22, 1.0);
uniform vec3 friends_tint = vec3(0.71, 0.22, 1.0);
uniform vec3 levels = vec3(1.0);
const vec2 FRAME = vec2(2560.0, 1440.0);
const float UNIT = 0.000213068181818; // tangent per photo pixel (66 mm lens, 36 mm film)

vec3 relit(vec3 base, vec3 glow_mask) {
    vec3 energy = 2.0 * glow_mask * glow_mask * levels;
    vec3 glow = energy.r * main_tint * main_tint + energy.g * party_tint * party_tint + energy.b * friends_tint * friends_tint;
    return sqrt(base * base + glow);
}

vec3 workstation(vec2 photo) {
    return relit(texture(cabinet, photo / FRAME).rgb, texture(spill, photo / FRAME).rgb);
}
