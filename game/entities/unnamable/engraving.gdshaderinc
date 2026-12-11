// Shared look of the entity: pale hatch lines on black whose thickness
// carries the shading, like an engraving. The lines are cut by the room's
// own lights in light(), so the entity is lit, shadowed and tinted by the
// same lamps as everything else.

// Old bone rather than paper white, so it sits in the room's warm light.
const vec3 BONE = vec3(0.62, 0.58, 0.5);

// `coord` counts stripes; `ink` is the lit fraction of each stripe (0..1);
// `stripes_per_pixel` is fwidth(coord), taken in fragment().
float engraved_line(float coord, float ink, float stripes_per_pixel) {
	float from_center = abs(fract(coord) - 0.5) * 2.0;
	float edge = stripes_per_pixel * 1.5;
	float line = 1.0 - smoothstep(ink - edge, ink + edge, from_center);
	// Stripes thinner than a pixel would shimmer; settle to their average tone.
	return mix(line, ink, smoothstep(0.4, 0.8, stripes_per_pixel));
}

// How much of a stripe one light fills. Strong light fattens the lines
// towards solid; weak light leaves hairlines.
float hatch_ink(float light_amount) {
	return clamp(1.0 - exp(-light_amount * 2.5), 0.0, 0.92);
}
