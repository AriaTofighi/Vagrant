shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// The floor grid of the map editor. Lines fall on whole steps of the map, and
// fade out away from the piece in hand.
uniform vec3 middle;
uniform float step_size = 1.;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

float lines(float step_here, vec2 fade) {
	vec2 from_line = abs(fract(world.xz / step_here - .5) - .5) * step_here;
	vec2 on = 1. - smoothstep(vec2(0.), fade * 1.5, from_line);
	return max(on.x, on.y) * (1. - smoothstep(.15, .6, max(fade.x, fade.y) / step_here));
}

void fragment() {
	vec2 fade = fwidth(world.xz) + .0001;
	float near = 1. - smoothstep(12., 56., distance(world.xz, middle.xz));
	ALBEDO = vec3(1., .82, .5);
	ALPHA = near * max(lines(step_size, fade) * .32, lines(step_size * 8., fade) * .6);
}
