shader_type spatial;

#include "engraving.gdshaderinc"

// The mesh stays fixed in its socket (+Z out of the mass, +Y up) and the
// shader moves the iris, so the lids do not rotate along with the gaze.
instance uniform vec3 gaze = vec3(0.0, 0.0, 1.0);
instance uniform float lid_open = 1.0;
instance uniform float pupil_dilation = 0.5;

uniform vec3 iris_color : source_color = vec3(1.0, 0.5, 0.06);
uniform float iris_angle = 0.62;
// The irises give off a dim light of their own, so the eyes stay readable
// in the dark. Kept under 1 so they glow without blooming.
uniform float iris_glow = 0.7;
uniform float line_gain = 1.6;

varying vec3 socket_position;
// 1 on the lids, which are hatched; 0 on the eyeball, which is wet and smooth.
varying float lid_mask;
varying float lid_stripe;
varying float lid_stripe_width;

void vertex() {
	socket_position = VERTEX;
}

vec3 iris_and_pupil(vec3 on_sphere, float angle_from_gaze) {
	vec3 gaze_right = normalize(cross(vec3(0.0, 1.0, 0.0), gaze));
	vec3 gaze_up = cross(gaze, gaze_right);
	float around = atan(dot(on_sphere, gaze_up), dot(on_sphere, gaze_right));

	float fibers = sin(around * 34.0 + sin(angle_from_gaze * 38.0) * 1.4);
	vec3 color = mix(iris_color * 0.4, iris_color, smoothstep(-0.4, 0.5, fibers));
	color *= mix(1.2, 0.45, smoothstep(iris_angle * 0.55, iris_angle, angle_from_gaze));

	float pupil_angle = mix(0.13, 0.34, pupil_dilation);
	float outside_pupil = smoothstep(pupil_angle - 0.015, pupil_angle + 0.015, angle_from_gaze);
	return color * outside_pupil;
}

void fragment() {
	vec3 on_sphere = normalize(socket_position);
	float angle_from_gaze = acos(clamp(dot(on_sphere, normalize(gaze)), -1.0, 1.0));
	float in_iris = 1.0 - smoothstep(iris_angle - 0.02, iris_angle + 0.02, angle_from_gaze);
	vec3 iris = iris_and_pupil(on_sphere, angle_from_gaze);
	float rings = 0.5 + 0.5 * cos(angle_from_gaze * 24.0 * TAU);

	// Lids hinge on the socket's X axis, which gives the opening its almond shape.
	float elevation = atan(on_sphere.y, on_sphere.z);
	float upper_edge = mix(-0.04, 0.5, lid_open);
	float lower_edge = mix(-0.04, -0.62, lid_open);
	float past_edge = max(elevation - upper_edge, lower_edge - elevation);
	lid_mask = smoothstep(0.0, 0.02, past_edge);
	lid_stripe = elevation * 11.0;
	lid_stripe_width = fwidth(lid_stripe);
	// The dark band at the edge reads as the thickness of the lid.
	float lid_edge = smoothstep(0.02, 0.12, past_edge);

	vec3 sclera = BONE * mix(0.8, 1.0, rings);
	vec3 eyeball = mix(sclera, iris * 0.3, in_iris);
	ALBEDO = mix(eyeball, BONE, lid_mask);
	ROUGHNESS = mix(0.15, 0.6, lid_mask);
	AO = mix(1.0, 0.05 * lid_edge, lid_mask);
	EMISSION = iris * in_iris * iris_glow * (1.0 - lid_mask);
}

void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float light_amount = facing * ATTENUATION * length(LIGHT_COLOR) / PI;
	float lid_line = engraved_line(lid_stripe, hatch_ink(light_amount * 1.5), lid_stripe_width) * line_gain;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION / PI * mix(facing, lid_line, lid_mask);
	// A tight wet highlight on the eyeball only.
	vec3 half_vector = normalize(LIGHT + VIEW);
	float shine = pow(clamp(dot(NORMAL, half_vector), 0.0, 1.0), 90.0) * facing;
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * shine * 1.5 * (1.0 - lid_mask);
}
