shader_type spatial;

// Unit cylinder, local +Y from the wrist to the ferrule. Bend each
// cross-section perpendicular to the tangent so slack keeps its thickness.
uniform float span;
uniform vec3 bow;
uniform float ripple;
uniform float tension_wave;
uniform float pump;
varying vec2 braid_uv;

void vertex() {
	float t = VERTEX.y + 0.5;
	vec3 across = vec3(ripple, 0.0, 0.0);
	vec3 tangent = normalize(vec3(0.0, span, 0.0)
		+ bow * (PI * cos(PI * t)) + across * (TAU * cos(TAU * t)));
	vec3 radial = vec3(VERTEX.x, 0.0, VERTEX.z);
	// Shortest rotation from +Y to tangent.
	vec3 axis = cross(vec3(0.0, 1.0, 0.0), tangent);
	radial += cross(axis, radial) + cross(axis, cross(axis, radial)) / (1.0 + tangent.y);
	VERTEX = vec3(0.0, span * t, 0.0) + radial
		+ bow * sin(PI * t) + across * sin(TAU * t);
	NORMAL = normalize(radial);
	braid_uv = vec2(UV.x, (1.0 - t) * span);
}

void fragment() {
	// Crossed strands, with paired copper whipping every two metres.
	// Fade the fine weave before it aliases on long swings.
	float d = braid_uv.y;
	float around = braid_uv.x * 4.0;
	float weave = cos(TAU * (around + d * 13.0)) * cos(TAU * (around - d * 13.0));
	float detail = 1.0 - smoothstep(0.012, 0.042, fwidth(d) + fwidth(around) * 0.06);
	float band = abs(mod(d + 0.8, 2.0) - 1.0);
	float aa = clamp(fwidth(d), 0.001, 0.05);
	float wrap = (1.0 - smoothstep(0.021 - aa, 0.021 + aa, abs(band - 0.046)))
		* (1.0 - smoothstep(0.05, 0.16, fwidth(d)));
	vec3 cord = vec3(0.008, 0.56, 0.69) * (1.0 + 0.42 * weave * detail);
	ALBEDO = mix(cord, vec3(0.93, 0.29, 0.055), wrap);
	EMISSION = cord * 0.75 * (1.0 - wrap);
	// The first load sends a brief highlight from the hook to the wrist.
	float front = (1.0 - tension_wave) * span;
	float width = max(0.65, 0.075 * span);
	float pulse = 1.0 - smoothstep(0.0, width, abs(d - front));
	EMISSION += vec3(0.45, 1.1, 1.25) * pulse * smoothstep(0.0, 0.2, tension_wave);
	// Bands travel from the wrist toward the anchor on a powered descent.
	float wave = 0.5 + 0.5 * cos(TAU * ((span - d) / 4.0 - TIME * 3.0));
	EMISSION += vec3(0.46, 1.65, 1.9) * pump * wave * wave * wave;
	METALLIC = 0.12 + 0.48 * wrap;
	ROUGHNESS = 0.48;
}
