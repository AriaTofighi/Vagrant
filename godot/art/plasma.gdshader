shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

// The orb's halo and the shell of its blast. Bright at the rim, with bands of
// noise that eat through it as it fades.
uniform vec4 tint : source_color = vec4(0.58, 0.40, 1.0, 1.0);
uniform vec4 hot : source_color = vec4(0.94, 0.88, 1.0, 1.0);
uniform float power = 2.0;
uniform float fill = 0.12;
instance uniform float fade = 0.0;
instance uniform float seed = 0.0;
varying vec3 local;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	local = normalize(VERTEX);
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), power);
	vec3 p = local * 3.6 + seed;
	vec3 q = p * 2.7 - TIME * 2.3;
	float swirl = 0.5 + 0.5 * sin(q.x + cos(q.y * 1.13)) * cos(q.z - sin(q.x * 0.91));
	float grain = noise(p + TIME * 1.7) * 0.65 + swirl * 0.35;
	float veins = smoothstep(0.10, 0.0, abs(grain - 0.5));
	float eaten = smoothstep(fade - 0.12, fade + 0.12, grain + 0.12);
	float glow = (rim + fill + veins * 0.45) * eaten * (1.0 - fade);
	ALBEDO = mix(tint.rgb, hot.rgb, clamp(rim * 0.5 + veins * 0.6, 0.0, 1.0)) * glow * 1.9;
}
