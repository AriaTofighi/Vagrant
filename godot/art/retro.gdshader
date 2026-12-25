shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Paint for the shapes in art/lowpoly.gd. Every pattern is drawn on a coarse
// grid of texels, so surfaces look like small textures seen up close.
// UV is the kind of surface and its glow. UV2 is metres across the face.
// COLOR.a is a random number for the face.
uniform float texels = 8.0;
uniform vec3 trace_light : source_color = vec3(.25, 1., .45);
uniform vec3 line_tint : source_color = vec3(.05, .05, .06);
// A round shadow under the player and the nearest machine.
uniform vec3 player_feet = vec3(0., -1000., 0.);
uniform vec3 hunter_feet = vec3(0., -1000., 0.);
varying vec3 world;
varying flat vec2 kind;
varying flat vec4 paint_in;
varying flat vec3 world_normal;

float grain(vec2 p) {
	vec3 h = fract(p.xyx * vec3(.1031, .1099, .1087));
	h += dot(h, h.yzx + 31.32);
	return fract((h.x + h.y) * h.z);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	kind = UV;
	paint_in = COLOR;
}

float blob(vec3 feet, float reach) {
	vec3 off = world - feet;
	return (1. - smoothstep(.55, 1., length(off.xz) / reach)) * (1. - smoothstep(0., 7., abs(off.y)));
}

void fragment() {
	// The gradient down a wall lives in COLOR (pre-converted with pow(2.2) in lowpoly.gd).
	vec3 paint = COLOR.rgb;
	float number = paint_in.a;
	int what = int(kind.x + .5);
	vec2 texel = floor(UV2 * texels);
	vec2 p = (texel + .5) / texels;
	// Patterns fade into their average before they can shimmer.
	vec2 uv2_fw = fwidth(UV2);
	float blur = length(uv2_fw);
	float near = 1. - smoothstep(.04, .22, blur);
	float far = 1. - smoothstep(.25, 1.2, blur);
	vec3 light = vec3(0.);
	float speck = grain(texel + number * 91.);
	if (what != 5) paint *= 1. + .13 * (speck - .5) * near;
	if (what == 1) {
		vec2 edge = abs(fract(p / 2.) - .5) * 2.;
		float seam = step(1. - 1.2 / texels, max(edge.x, edge.y));
		paint *= 1. - .42 * seam * far;
		paint *= 1. + .10 * (grain(floor(p / 2.) + number * 37.) - .5) * far;
	} else if (what == 2) {
		if (abs(world_normal.y) < 0.2) {
			vec2 unit = vec2(floor(p.x / 1.5), floor(p.y / .5));
			vec2 at = vec2(mod(p.x, 1.5), mod(p.y, .5));
			float gap = max(step(at.y, .13), step(at.x, .13));
			paint *= mix(1., .38, gap * far);
			// Three lights at the end of each unit, on their own clocks.
			float slot = floor(at.x / .25);
			float led = step(.24, at.y) * step(at.y, .4) * step(slot, 3.5) * step(.5, slot) * step(.10, mod(at.x, .25));
			float id = grain(unit * 7.3 + slot * 3.1 + number * 53.);
			float on = step(.35, grain(vec2(id * 97., floor(TIME * (1.2 + 4. * id)))));
			vec3 hue = id < .62 ? vec3(.12, .85, 1.) : (id < .9 ? vec3(.2, 1., .45) : vec3(1., .5, .08));
			light += hue * led * on * 1.9 * far;
			// Far off, the lights are a faint haze.
			light += vec3(.03, .10, .12) * (1. - far);
		}
	} else if (what == 3) {
		vec2 cell = floor(p / 2.);
		vec2 q = fract(p / 2.);
		float pick = grain(cell + number * 11.);
		float d = pick < .35 ? abs(q.x - .5) : (pick < .7 ? abs(q.y - .5) : (pick < .85 ? abs(q.x - q.y) * .7 : abs(length(q) - .5)));
		float wire = step(d, .05);
		float via = step(length(q - .5), .13) * step(.8, grain(cell + 5.));
		float run = fract(TIME * .22 + grain(vec2(cell.y, number)) - (p.x + p.y) * .02);
		float pulse = step(.93, run) * step(.55, grain(cell * 1.7));
		paint = mix(paint, paint * 1.9 + trace_light * .05, max(wire, via) * far);
		light += trace_light * wire * pulse * 1.5 * far;
	} else if (what == 4) {
		vec2 bar = abs(fract(p * 2.) - .5);
		paint *= mix(1., .45, step(.27, max(bar.x, bar.y) - .02) * near);
	} else if (what == 6) {
		vec2 edge = abs(fract(UV2 / 4. + .5) - .5) * 4.;
		vec2 aa = uv2_fw + .0001;
		vec2 line = 1. - smoothstep(vec2(.03), vec2(.03) + aa * 1.5, edge);
		float shown = 1. - smoothstep(.1, 1.5, blur);
		paint = mix(paint, line_tint, max(line.x, line.y) * shown * .8);
	}
	if (what == 5) {
		light = paint * max(kind.y, .0);
		paint *= .1;
	} else {
		light += paint * kind.y;
	}
	float shade = 0.0;
	if (world_normal.y > 0.6) {
		shade = max(blob(player_feet, .85), .8 * blob(hunter_feet, 1.7));
	}
	ALBEDO = paint * (1. - .55 * shade);
	EMISSION = light;
	ROUGHNESS = 1.;
	METALLIC = 0.;
}
