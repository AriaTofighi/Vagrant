shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// The electrical buses of Memory Lane. Four conductors run the length of each
// one. A surge first fills the bus with coral from one end to the other, then
// the whole bus blazes for as long as it hurts.
uniform vec3 from_at;
uniform vec3 way = vec3(0., 0., -1.);
uniform float reach = 1.;
// How far the warning has got, whether it is live, and the rule's clock.
uniform vec3 surge = vec3(0.);
uniform vec3 danger : source_color = vec3(1., .26, .22);
uniform vec3 calm : source_color = vec3(.35, .95, .6);
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
	vec3 off = world - from_at;
	// Drawn on the same coarse grid as everything else.
	float along = floor(dot(off, way) * 8.) / 8.;
	float side = floor(dot(off, vec3(-way.z, 0., way.x)) * 8.) / 8.;
	float blur = 1. - smoothstep(.2, 1., length(fwidth(off.xz)));
	float seam = step(1.2, mod(side + 30., 1.5)) * blur;
	vec3 paint = pow(COLOR.rgb, vec3(2.2)) * (1. - .55 * seam);
	// At rest a small green pulse drifts the way a surge will go.
	float drift = step(.94, fract(along / 24. - surge.z * .35));
	vec3 light = calm * drift * (1. - seam) * .5;
	// Arrows that run with the current.
	float arrow = step(.55, fract((along - abs(side)) / 4. - surge.z * 4.));
	float filled = step(along, surge.x * reach) * step(.001, surge.x);
	float front = filled * step(surge.x * reach - 3., along) * step(surge.x, .999);
	vec3 warned = danger * (.45 + .55 * arrow) * (1. - .5 * seam) + danger * front * 1.6;
	light = mix(light, warned, filled);
	vec3 blaze = mix(danger * 1.8, vec3(2.4, 1.7, 1.4), arrow * .75);
	light = mix(light, blaze, surge.y);
	ALBEDO = paint * (1. - .8 * max(filled, surge.y));
	EMISSION = light;
	ROUGHNESS = 1.;
}
