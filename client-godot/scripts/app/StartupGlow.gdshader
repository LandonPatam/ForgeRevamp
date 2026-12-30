shader_type canvas_item;
// The main tube's picture (AstraGlass) across the whole window: the sunset in the
// last deck's colors, with the same rings. The middle is exactly what the tube shows.
#include "res://scripts/app/ConsoleTheme.gdshaderinc"
uniform sampler2D sunset : filter_linear_mipmap, repeat_disable;
uniform float aspect = 1.6;
uniform float glass_aspect = 1.031;

void fragment() {
    vec2 photo = RING_CENTER + (UV - 0.5) * vec2(aspect, 1.0) * 516.4;
    vec3 art = mix(texture(sunset, vec2(0.5 + (UV.x - 0.5) * aspect / glass_aspect, UV.y)).rgb, vec3(1.0, 0.62, 0.50), rings(photo) * 0.20);
    COLOR = vec4(theme_to_on > 0.5 ? in_theme(art, theme_to) : art, 1.0);
}
