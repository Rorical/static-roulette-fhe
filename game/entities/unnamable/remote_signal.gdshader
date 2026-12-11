shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform bool awaiting_move = false;
uniform float interference = 0.0;

float hash(vec2 point) {
	return fract(sin(dot(point, vec2(12.9898, 78.233))) * 43758.5453);
}

float ellipse(vec2 point, vec2 center, vec2 radius) {
	return length((point - center) / radius) - 1.0;
}

float portrait(vec2 point, float bow) {
	vec2 head = point - vec2(-bow * 0.085, -0.24 + bow * 0.105);
	head.x += head.y * bow * 0.26;
	float skull = ellipse(head, vec2(0.0), vec2(0.285, 0.38));
	float neck = ellipse(point, vec2(-0.025, 0.095), vec2(0.17, 0.29));
	float shoulders = ellipse(point, vec2(0.0, 0.62), vec2(0.76, 0.43));
	return min(skull, min(neck, shoulders));
}

void fragment() {
	vec2 pixel = floor(UV * vec2(145.0, 112.0));
	vec2 point = pixel / vec2(145.0, 112.0) * 2.0 - 1.0;
	float noise = hash(pixel + vec2(floor(TIME * 16.0), 0.0));
	float row_noise = hash(vec2(floor(pixel.y * 0.45), floor(TIME * 9.0)));
	float drop = step(0.965 - interference * 0.15, row_noise);
	point.x += drop * (row_noise - 0.85) * sin(TIME * 15.0);
	float bow = awaiting_move ? 0.63 + sin(TIME * 1.8) * 0.24 : 0.13;
	float edge = portrait(point, bow);
	float scan = fract(point.y * 0.5 - TIME * (awaiting_move ? 0.28 : 0.095));
	float sweep = pow(scan, 18.0);

	// A dark human outline with a bright sync edge, scan lines and tracking snow.
	float stripes = mod(pixel.y, 3.0) == 0.0 ? 0.48 : 1.0;
	float rim = exp(-abs(edge + 0.012) * 24.0);
	float fade = 1.0 - smoothstep(0.54, 0.96, point.y);
	vec3 color = vec3(0.03, 0.10, 0.11) + vec3(0.17, 0.64, 0.59) *
		(rim * 0.86 + noise * 0.30 + drop * 0.35 + sweep * 0.58) * stripes;
	float signal = (1.0 - smoothstep(-0.015, 0.09, edge)) * fade;
	float snow = step(0.982, noise) * (1.0 - smoothstep(0.0, 0.26, edge)) * fade;

	ALBEDO = color;
	ALPHA = max(signal * (0.48 + stripes * 0.46), snow * 0.62);
}
