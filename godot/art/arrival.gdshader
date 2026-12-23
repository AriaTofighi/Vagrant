shader_type spatial;
render_mode unshaded, depth_prepass_alpha;

uniform float sweep;
uniform float opacity;
uniform vec3 feet;
varying vec3 offset;

void vertex() {
	offset = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - feet;
}

void fragment() {
	// Small strips lock into place at slightly different heights. The scan
	// follows the actual skinned silhouette even during a jump or a turn.
	vec3 cell = floor(offset * vec3(14.0, 43.0, 14.0));
	float seed = fract(dot(fract(cell * vec3(.173, .319, .267)), vec3(3.1, 7.7, 4.3)));
	float front = mix(-.32, 2.7, smoothstep(.02, 1.0, sweep));
	float depth = front - offset.y + (seed - .5) * .18;
	if (depth < 0.0) {
		discard;
	}
	float edge = 1.0 - smoothstep(.0, .24, depth);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float band = .5 + .5 * cos(offset.y * 145.0 - sweep * 14.0);
	vec3 body = mix(vec3(.13, .10, .21), vec3(.78, .67, 1.0), .16 * band + .82 * rim);
	ALBEDO = body + vec3(2.6, 2.2, 2.8) * edge;
	ALPHA = opacity;
}
