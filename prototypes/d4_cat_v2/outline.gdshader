shader_type canvas_item;
render_mode unshaded;

uniform bool outlined = true;
uniform vec4 edge_color : source_color = vec4(0.164706, 0.105882, 0.141176, 1.0);

void fragment() {
	vec4 pixel = texture(TEXTURE, UV);
	if (outlined && pixel.a < 0.5) {
		vec2 step_x = vec2(TEXTURE_PIXEL_SIZE.x, 0.0);
		vec2 step_y = vec2(0.0, TEXTURE_PIXEL_SIZE.y);
		float near_alpha = max(texture(TEXTURE, UV + step_x).a, texture(TEXTURE, UV - step_x).a);
		near_alpha = max(near_alpha, max(texture(TEXTURE, UV + step_y).a, texture(TEXTURE, UV - step_y).a));
		pixel = vec4(edge_color.rgb, edge_color.a * step(0.5, near_alpha));
	}
	COLOR = pixel;
}
