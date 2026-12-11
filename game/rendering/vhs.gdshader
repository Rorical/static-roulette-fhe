shader_type canvas_item;
// Full-screen pass that makes the frame look like it was played back from tape.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

uniform float scanline_count = 360.0;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.16;
// Horizontal offsets are in screen widths so they scale with the window.
uniform float chroma_shift = 0.0008;
uniform float line_jitter = 0.0006;
uniform float tracking_band_shift = 0.006;
uniform float grain : hint_range(0.0, 1.0) = 0.07;
uniform float vignette : hint_range(0.0, 1.0) = 0.45;
// Set from the game for a moment when something hits; scales every artefact.
uniform float disturbance : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 seed) {
	return fract(sin(dot(seed, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float scanline = floor(uv.y * scanline_count);
	float frame = floor(TIME * 30.0);

	// A disturbed picture jumps vertically now and then, as a tape losing sync does.
	uv.y += disturbance * step(0.6, hash(vec2(frame, 7.0))) * (hash(vec2(frame, 3.0)) - 0.5) * 0.06;
	float offset = (hash(vec2(scanline, frame)) - 0.5) * line_jitter * (1.0 + disturbance * 14.0);
	// A band of mistracked lines that rolls slowly up the picture.
	float band_center = fract(-TIME * 0.06);
	float band_width = 0.035 + disturbance * 0.12;
	float in_band = smoothstep(band_width, 0.0, abs(uv.y - band_center));
	offset += in_band * (hash(vec2(scanline * 0.5, frame)) - 0.3) * tracking_band_shift * (1.0 + disturbance * 4.0);
	uv.x += offset;
	float shift = chroma_shift * (1.0 + disturbance * 8.0);

	// Tape stores colour at lower bandwidth than brightness, so it smears sideways.
	vec3 color;
	color.r = texture(screen_texture, uv + vec2(shift, 0.0)).r;
	color.g = texture(screen_texture, uv).g;
	color.b = texture(screen_texture, uv - vec2(shift, 0.0)).b;

	color *= 1.0 - scanline_strength * (0.5 + 0.5 * cos(uv.y * scanline_count * TAU));
	color += (hash(uv * 720.0 + frame) - 0.5) * grain * (1.0 + in_band * 3.0 + disturbance * 4.0);

	vec2 from_center = SCREEN_UV - 0.5;
	color *= 1.0 - vignette * dot(from_center, from_center) * 2.0;

	COLOR = vec4(color, 1.0);
}
