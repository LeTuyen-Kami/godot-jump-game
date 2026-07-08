shader_type canvas_item;

uniform float blur_amount : hint_range(0.0, 16.0) = 5.0;
uniform float darken : hint_range(0.5, 1.0) = 0.88;

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE * blur_amount;
	vec4 sum = vec4(0.0);
	float total = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			vec2 offset = vec2(float(x), float(y)) * px;
			float weight = 1.0;
			sum += texture(TEXTURE, UV + offset) * weight;
			total += weight;
		}
	}
	COLOR = sum / total * darken;
}
