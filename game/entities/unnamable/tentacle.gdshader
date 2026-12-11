shader_type spatial;

#include "engraving.gdshaderinc"

uniform float heave_amplitude = 0.04;
uniform float pulse_amount = 0.14;
uniform float crawl_speed = 0.35;
// Brightens the lines a light cuts, since they cover only part of the surface.
uniform float line_gain = 1.6;

varying float tube_phase;
varying float stripe;
varying float stripe_width;
varying float facing_camera;

void vertex() {
	float tube_radius = UV2.x;
	float along = UV2.y;
	tube_phase = COLOR.r;

	vec3 ring_center = VERTEX - NORMAL * tube_radius;
	vec3 away_from_core = normalize(ring_center);
	// Whole numbers of waves per tube keep closed loops from tearing at the join.
	float heave = sin(TAU * (3.0 * along + tube_phase) + TIME * 0.7);
	float pulse = sin(TAU * (5.0 * along + tube_phase * 7.0) - TIME * 1.3);
	// Only the limbs that leave the knot sway; the knot itself just breathes.
	float reach = max(length(ring_center) - 1.0, 0.0);
	vec3 sideways = cross(away_from_core, vec3(0.0, 1.0, 0.0));
	float sway = sin(TIME * 0.6 + tube_phase * TAU + reach * 2.5) * reach * 0.18;

	// A tube holding on to something keeps its far end still.
	float held = COLOR.g * smoothstep(0.3, 0.75, along);
	VERTEX += (away_from_core * heave * heave_amplitude + sideways * sway) * (1.0 - held)
		+ NORMAL * pulse * tube_radius * pulse_amount;
}

void fragment() {
	float crawl_direction = tube_phase < 0.5 ? -1.0 : 1.0;
	float waviness = sin(UV.x * TAU * 2.0 + UV.y * 0.6) * 0.14;
	stripe = UV.y + waviness + TIME * crawl_speed * crawl_direction;
	stripe_width = fwidth(stripe);
	// Fading the lines out at grazing angles leaves a black gap between
	// neighbouring tentacles, which is what keeps them readable as separate tubes.
	facing_camera = smoothstep(0.05, 0.45, dot(normalize(NORMAL), VIEW));

	ALBEDO = BONE;
	ROUGHNESS = 0.6;
	// Ambient light shows only as faint hairlines, so the unlit side stays dark.
	AO = 0.05 + 0.5 * engraved_line(stripe, 0.25, stripe_width) * facing_camera;
}

void light() {
	float light_amount = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * length(LIGHT_COLOR) / PI;
	float line = engraved_line(stripe, hatch_ink(light_amount * 1.5), stripe_width) * facing_camera;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * line * line_gain;
}
