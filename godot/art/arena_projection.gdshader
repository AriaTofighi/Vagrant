shader_type spatial;
render_mode unshaded, depth_draw_never;

// A single front moves inward across the floor and climbs each structure.
// This pass is removed entirely once the arena has resolved.
uniform vec3 drop_site;
uniform float radius;
varying vec3 relative;
varying vec3 face;

void vertex() {
	relative = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - drop_site;
	face = abs(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	// Project onto the broad face so the grid continues up the climb walls.
	vec2 plane = face.y > max(face.x, face.z) ? relative.xz :
			(face.x > face.z ? relative.zy : relative.xy);
	vec2 cell = plane / 5.0;
	vec2 width = max(fwidth(cell), vec2(.001));
	vec2 lines = abs(fract(cell + .5) - .5) / width;
	float grid = 1.0 - smoothstep(.15, 1.05, min(lines.x, lines.y));
	grid *= 1.0 - smoothstep(.24, .65, max(width.x, width.y));

	float delay = fract(dot(floor(cell), vec2(.38197, .72361))) - .5;
	float distance_to_front = length(relative.xz) - radius - relative.y * .38 - delay * 3.0;
	float unresolved = 1.0 - smoothstep(-4.0, 5.0, distance_to_front);
	float seam = 1.0 - smoothstep(.2, 1.9, abs(distance_to_front));
	float rim = pow(1.0 - min(1.0, abs(dot(NORMAL, VIEW))), 2.0);
	vec3 tint = vec3(.065, .07, .13) + vec3(.19, .17, .26) * (grid + rim);
	ALBEDO = mix(tint, vec3(1.24, 1.14, 1.48), seam);
	ALPHA = min(1.0, unresolved * .78 + seam * .35);
}
