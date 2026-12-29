shader_type canvas_item;
render_mode unshaded;
// Fitted to the model's PartyDisplay and FriendsDisplay surfaces.
uniform sampler2D picture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec4 glass = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 tint = vec3(0.71, 0.22, 1.0);
uniform float zoom = 1.0;
uniform float curve = 1.0;
uniform float alpha = 1.0;
varying vec2 at;

void vertex() { at = VERTEX; }

void fragment() {
    vec2 q = (at - glass.xy) / glass.zw * 2.0 - 1.0;
    vec2 bent = vec2(q.x * (1.0 + 0.060 * q.y * q.y), q.y * (1.0 + 0.041 * q.x * q.x));
    vec2 uv = SCREEN_UV + (bent - q) * 0.5 * glass.zw * zoom * curve * SCREEN_PIXEL_SIZE;
    // The group's buffer is premultiplied.
    vec4 ink = textureLod(picture, uv, 0.0);
    float haze = 0.0;
    for (int i = 0; i < 10; i++) {
        float t = float(i) + 0.5;
        vec4 nearby = textureLod(picture, uv + vec2(cos(t * 2.4), sin(t * 2.4)) * (1.0 + t * 0.55) * SCREEN_PIXEL_SIZE, 0.0);
        haze += max(nearby.r, max(nearby.g, nearby.b));
    }
    float glow = min(0.30, haze * 0.030) * curve * (1.0 - ink.a);
    float lines = 1.0 - 0.07 * curve * (0.5 - 0.5 * cos(at.y * 2.0944));
    vec4 light = vec4(ink.rgb * lines + tint * glow, ink.a + glow);
    COLOR = vec4(light.rgb / max(light.a, 0.0001), light.a * alpha);
}
