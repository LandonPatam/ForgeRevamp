// The Compatibility renderer passes display colors through an approximate
// sRGB-to-linear curve and back, which turns the darkest tones black. This undoes
// it, so the photograph's faint light on the desk and case reaches the window.
vec3 exact(vec3 wanted) {
    vec3 y = clamp(wanted, vec3(0.0), vec3(1.0));
    vec3 light = pow((y + 0.055) / 1.055, vec3(2.4));
    vec3 x = y + 0.02;
    for (int i = 0; i < 4; i++) {
        vec3 miss = x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878) - light;
        x -= miss / (x * (x * 0.915918033 + 1.364342222) + 0.012522878);
    }
    return x;
}
