shader_type spatial;
render_mode unshaded;
// The oscilloscope's phosphor screen. A calm sine for white noise, a jagged
// burst for contamination. The model has no UVs, so the trace is laid out
// from the mesh's own coordinates.

uniform vec2 screen_size = vec2(0.072, 0.058);
uniform float chaos : hint_range(0.0, 1.0) = 0.0;
// Above 1 so the trace is picked up by glow.
uniform float brightness = 2.5;

varying vec2 screen_position;

float hash(vec2 seed) {
	return fract(sin(dot(seed, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	screen_position = VERTEX.xy / screen_size + 0.5;
}

void fragment() {
	vec2 point = screen_position;
	float calm = 0.5 + 0.28 * sin(point.x * TAU * 2.0 + TIME * 7.0);
	float column = floor(point.x * 48.0);
	float spike = (hash(vec2(column, floor(TIME * 24.0))) - 0.5) * 0.9;
	float trace_height = mix(calm, 0.5 + spike, chaos);
	float trace = smoothstep(0.045, 0.0, abs(point.y - trace_height));

	vec2 grid = abs(fract(point * vec2(8.0, 6.0)) - 0.5);
	float graticule = step(0.46, max(grid.x, grid.y)) * 0.12;

	vec3 phosphor = vec3(0.25, 1.0, 0.4);
	ALBEDO = phosphor * (trace * brightness + graticule + 0.04);
}
