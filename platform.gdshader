shader_type canvas_item;

uniform float interval = 3.0;
uniform float duration = 1.0;
uniform float angle = -0.35;
uniform float width = 0.12;
uniform float intensity = 0.22;

void fragment() {
    vec4 tex = texture(TEXTURE, UV);

    float t = mod(TIME, interval);

    float shine = 0.0;

    if (t < duration) {

        // progress 0 -> 1
        float p = t / duration;

        // tia sáng chạy chéo
        float pos = mix(-0.3, 1.3, p);

        float coord = UV.x + UV.y * angle;

        // dải sáng mềm
        shine = exp(
            -pow((coord - pos) / width, 2.0)
        );
    }

    // chỉ ảnh hưởng vùng sáng của texture
    float mask = tex.r * 0.4 + tex.g * 0.5 + tex.b * 0.1;
	
	mask *= (1.0 - UV.y);

    vec3 final_rgb = tex.rgb + shine * intensity * mask;

    COLOR = vec4(final_rgb, tex.a);
}