shader_type spatial;
render_mode diffuse_burley, specular_disabled, shadows_disabled;

uniform float interference = 0.0;
uniform vec4 surface_color : source_color;

varying vec3 sample_position;

float hash(vec3 point) {
	return fract(sin(dot(point, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	// World-height buckets tear across the clothing, face and sleeves together.
	sample_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float band = floor(sample_position.y * 58.0);
	float tick = floor(TIME * 13.0);
	float dropout = hash(vec3(band, tick, 3.0));
	float slip = step(0.975 - interference * 0.22, dropout);
	float jitter = (hash(vec3(band, tick, 8.0)) - 0.5) * (0.018 + interference * 0.22);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * vec3(slip * jitter, 0.0, 0.0);
}

void fragment() {
	vec3 cell = floor(sample_position * vec3(300.0, 445.0, 260.0));
	float tick = floor(TIME * 18.0);
	float grain = hash(cell + vec3(tick, 0.0, 0.0));
	float line = hash(vec3(0.0, floor(sample_position.y * 82.0), tick));
	float rim = 1.0 - abs(dot(normalize(NORMAL), VIEW));
	float tear = smoothstep(0.54, 0.97, rim) * (0.60 + interference * 0.26);
	float speckle = 0.40 + grain * 0.86;
	float sweep = pow(fract(sample_position.y * 0.72 - TIME * 0.17), 22.0);

	// The lamp and room lights shape the volume. Static modulates its surface,
	// with small gaps at grazing angles like a damaged broadcast.
	ALBEDO = surface_color.rgb * speckle * (0.67 + line * 0.53 + sweep * 0.50);
	ROUGHNESS = 0.92;
	ALPHA = step(tear, grain);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
