shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

// A shell that is clear in the middle and bright at the rim, with a slow band
// running up it.
void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.2);
	float band = smoothstep(0.86, 1.0, sin((UV.y * 5.0 + TIME * 0.7) * 6.2831853));
	ALBEDO = vec3(0.35, 0.93, 1.0) * 1.5;
	ALPHA = clamp(rim * 0.75 + band * 0.18 + 0.05, 0.0, 0.85);
}
