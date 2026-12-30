shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_opaque;
// The floppy between the carousel and the drive. It starts with the carousel's
// night look and dims into the cabinet's light; whatever has passed the drive
// plate is gone, because the cabinet in front of it is a photograph.
uniform sampler2D face_texture : source_color, filter_linear;
uniform bool has_texture = false;
uniform bool is_body = false;
uniform vec4 face_color : source_color = vec4(1.0);
uniform float approach = 0.0;
uniform float fade = 1.0;
uniform float plate_z = 0.18;
varying float world_z;

void vertex() { world_z = (MODEL_MATRIX * vec4(VERTEX, 1.0)).z; }

void fragment() {
    if (world_z < plate_z) discard;
    vec4 face = has_texture ? texture(face_texture, UV) : face_color;
    vec3 color = face.rgb * 0.80;
    if (is_body) {
        vec3 normal = normalize(NORMAL);
        color = face.rgb * (0.22 + 0.45 * max(0.0, dot(normal, normalize(vec3(-0.25, 0.75, 0.6)))));
    } else {
        color += face.rgb * vec3(0.08, 0.02, 0.03) * exp(-UV.y * 3.8);
    }
    vec3 cabinet_light = color * vec3(0.62, 0.40, 0.44);
    ALBEDO = mix(color, cabinet_light, approach);
    ALPHA = face.a * fade;
}
