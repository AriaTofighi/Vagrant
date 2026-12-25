shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;

// Where the floor of The White Room stops. Three thin lines, drawn only for
// someone close to them. UV.y runs from the wall inwards over three metres.
uniform float seen_at = 34.0;
uniform float clear_at = 12.0;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
	float inward = UV.y * 3.;
	float line = max(step(inward, .24), max(step(abs(inward - 1.2), .06), step(abs(inward - 2.4), .03)));
	ALBEDO = vec3(.01);
	ALPHA = line * (1. - smoothstep(clear_at, seen_at, distance(world.xz, CAMERA_POSITION_WORLD.xz)));
}
