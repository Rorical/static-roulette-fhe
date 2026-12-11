shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform sampler2D picture : source_color, filter_linear, repeat_disable;

void fragment() {
	vec3 signal_rgb = texture(picture, UV).rgb;
	float falloff = 1.0 - 0.20 * dot(UV - 0.5, UV - 0.5);
	float scan = 1.0 - 0.045 * cos(UV.y * 131.0 * TAU);
	ALBEDO = signal_rgb * falloff * scan;
}
