shader_type spatial;
render_mode unshaded, cull_disabled;
void vertex() {
	float seed = INSTANCE_CUSTOM.x * 8.0 + float(INSTANCE_ID);
	float t = TIME * .38 + seed;
	vec3 p = VERTEX;
	float c = cos(t), s = sin(t);
	p.xy = mat2(vec2(c,s),vec2(-s,c)) * p.xy;
	p.xz = mat2(vec2(s,c),vec2(-c,s)) * p.xz;
	VERTEX = p + vec3(1.45 * sin(t), 1.35 * cos(t*.68 + seed), .62 * sin(t * .91));
}
void fragment() {
	ALBEDO = mix(vec3(.51,.78,.92), vec3(1.54,.72,.301), COLOR.r);
}
