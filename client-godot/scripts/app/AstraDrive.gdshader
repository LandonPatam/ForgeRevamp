shader_type spatial;
render_mode unshaded;
// The one part added to the baked cabinet: a floppy drive plate on the lower
// front. Its metal is the photograph itself, so the baked light carries on across.
uniform sampler2D cabinet : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 frame = vec2(1600.0, 1275.0);
uniform float unit = 0.0003515625;
uniform vec2 plate_center = vec2(0.905, 0.330);
uniform vec2 plate_half = vec2(0.515, 0.145);
uniform vec2 slot_center = vec2(0.83, 0.330);
uniform vec2 slot_half = vec2(0.38, 0.044);
uniform vec2 lamp_center = vec2(1.325, 0.330);
uniform vec3 lamp_color : source_color = vec3(0.09, 0.94, 0.63);
uniform float lamp = 0.0;
uniform float open = 0.0;
varying vec2 at;

float box(vec2 p, vec2 extent, float radius) {
    vec2 q = abs(p) - extent + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy; }

void fragment() {
    vec2 photo = frame * 0.5 + vec2(VERTEX.x, -VERTEX.y) / -VERTEX.z / unit;
    float soft = fwidth(at.y) * 0.75;
    float plate = box(at - plate_center, plate_half, 0.018);
    // The plate covers one baked screw; take the clean metal just beside it.
    float screw = 1.0 - smoothstep(13.0, 26.0, length(photo - vec2(1037.0, 922.0)));
    vec2 metal = photo + vec2(44.0, 0.0);
    float on_plate = 1.0 - smoothstep(-soft, soft, plate);
    vec3 cabinet_color = texture(cabinet, photo / frame).rgb * (1.0 - 0.62 * exp(-max(plate, 0.0) / 0.007));
    vec3 face = mix(textureLod(cabinet, photo / frame, 1.0).rgb, textureLod(cabinet, metal / frame, 1.0).rgb, screw) * 1.16;
    float rim = exp(-pow((plate + 0.006) / 0.004, 2.0));
    vec2 out_of_plate = (at - plate_center) / plate_half;
    face *= 1.0 + rim * (0.55 * smoothstep(0.7, 1.0, -out_of_plate.y) + 0.45 * smoothstep(0.93, 1.0, -out_of_plate.x) - 0.30 * smoothstep(0.7, 1.0, out_of_plate.y));
    face += rim * vec3(0.060, 0.006, 0.012) * smoothstep(0.4, 1.0, -out_of_plate.y);

    // Slot: chamfer, dark throat, and the far walls a low left eye can see.
    vec2 s = at - slot_center;
    float slot = box(s, slot_half, 0.010);
    float chamfer = 1.0 - smoothstep(0.0, 0.014, slot);
    face = mix(face, face * (s.y < 0.0 ? 1.75 : 0.42), chamfer * (1.0 - smoothstep(-soft, soft, -slot)));
    vec3 flap = face * mix(0.34, 0.20, smoothstep(-slot_half.y, slot_half.y, s.y));
    flap *= 1.0 - 0.55 * exp(-pow((s.y - 0.021) / 0.003, 2.0));
    vec3 throat = mix(flap, vec3(0.0022, 0.0010, 0.0014), open);
    throat = mix(throat, face * 0.20, smoothstep(slot_half.x - 0.020, slot_half.x - 0.016, s.x));
    throat = mix(throat, face * 0.10, smoothstep(slot_half.y - 0.012, slot_half.y - 0.009, s.y));
    face = mix(face, throat, 1.0 - smoothstep(-soft, soft, slot));

    float dot_distance = length(at - lamp_center);
    float lens = 1.0 - smoothstep(0.015 - soft, 0.015 + soft, dot_distance);
    face = mix(face, face * 0.35, 1.0 - smoothstep(0.018, 0.024, dot_distance));
    face = mix(face, mix(lamp_color * 0.035, lamp_color * 1.1, lamp), lens);
    face += lamp_color * lamp * 0.10 * exp(-dot_distance * dot_distance / 0.0035);
    ALBEDO = mix(cabinet_color, face, on_plate);
}
