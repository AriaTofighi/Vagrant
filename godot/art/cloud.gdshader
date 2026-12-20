shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform sampler2D cloud_light : filter_linear_mipmap, repeat_disable;
instance uniform float variant = 0.0;
instance uniform float phase = 0.0;
instance uniform float depth_tint = 0.0;
instance uniform float opacity = 1.0;
varying float warmth;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	float t = TIME * .055 + phase;
	VERTEX.x += 1.9 * sin(t + .012 * world.z);
	VERTEX.y += .62 * sin(t * 1.36 + .032 * world.x);
	vec3 ray = normalize(world - CAMERA_POSITION_WORLD);
	warmth = pow(max(dot(ray, vec3(-.42,.225,-.879)),0.), 3.);
}

void fragment() {
	vec2 coord = vec2(UV.x, (variant + .018 + .964 * UV.y) * .25);
	vec4 baked = texture(cloud_light,coord);
	float elevation = 1.0 - smoothstep(.18,.81, UV.y);
	vec3 shade = mix(vec3(.117,.114,.285), vec3(.246,.242,.484), elevation);
	vec3 pearl = mix(vec3(1.06,.754,.691), vec3(1.68,.805,.387), warmth);
	float light = clamp(.44*baked.r*baked.r + .37*baked.g*baked.g + .10*elevation,0.,1.);
	vec3 lit = mix(shade,pearl,light) + baked.b * elevation * vec3(.55,.326,.173);
	vec3 haze = mix(vec3(.545,.463,.71),vec3(1.26,.566,.274),warmth);
	ALBEDO = mix(lit,haze,depth_tint);
	ALPHA = baked.a * opacity * (1.0 - smoothstep(.54,.9, UV.y)) * smoothstep(.016,.095,UV.y);
}
