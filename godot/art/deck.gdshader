shader_type spatial;

uniform sampler2D occlusion_map : filter_linear_mipmap, repeat_disable;
uniform vec2 map_start;
uniform vec2 map_size;
uniform vec3 player_feet;
uniform vec3 hunter_feet;
uniform vec3 left_sole;
uniform vec3 right_sole;
instance uniform bool range_floor = false;
varying vec3 world;
varying vec3 local;
varying vec3 local_normal;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	local = VERTEX;
	local_normal = NORMAL;
}

float grain(vec2 p) {
	vec3 h = fract(p.xyx * vec3(.1031,.1099,.1087));
	h += dot(h, h.yzx + 31.32);
	return fract((h.x + h.y) * h.z);
}

void fragment() {
	vec2 p = local.xz;
	vec2 uv = p + vec2(2.5, 0.);
	vec2 tile = floor(uv / vec2(5.0, 4.0));
	vec2 pos = abs(mod(uv, vec2(5.0, 4.0)) - vec2(2.5, 2.0));
	vec2 edge = vec2(2.5, 2.0) - pos;
	float aa = max(.003, length(fwidth(p)) * .48);
	float lip = min(min(edge.x, edge.y), (edge.x + edge.y - .095) * .707);
	float seam = mix(smoothstep(.012 - aa, .012 + aa, lip),1.,smoothstep(.015,.1,aa));
	float bevel = seam * (1.0 - smoothstep(.034 - aa, .034 + aa, lip));
	float bolt = 1.0 - smoothstep(.023 - aa, .023 + aa, length(edge - vec2(.124)));
	float fine = grain(floor(p * 62.0)) * (1.0 - smoothstep(.004, .012, aa));
	float weather = sin(p.x * 2.1 + sin(p.y)) * sin(p.y * 1.3 + sin(p.x * 1.7));
	vec3 paint = vec3(.535,.551,.585) * (.79 + .145 * grain(tile) + .017 * weather + .019 * fine);
	paint = mix(paint * .42, paint, seam) + vec3(.065 * bevel - .095 * bolt);
	float x = abs(p.x);
	float lane = 1. - smoothstep(.086-aa,.086+aa,abs(x-2.27));
	float ink = 1. - smoothstep(.034-aa,.034+aa,abs(x-2.13));
	float gap = smoothstep(.65-aa,.65+aa,abs(mod(p.y,4.)-2.));
	float strip = (1.-smoothstep(.53-aa,.53+aa,abs(x-7.5)));
	float channel = 1.-smoothstep(.397-aa,.397+aa,abs(x-7.5));
	float trim = 1.-smoothstep(.032-aa,.032+aa,abs(abs(x-7.5)-.451));
	float tick = 1.-smoothstep(.045-aa,.045+aa,abs(mod(p.y,1.)-.5));
	float ring = abs(length(p)-12.5);
	float inlay = (1.-smoothstep(.07-aa,.07+aa,ring)) * smoothstep(3.,4.,x) * step(50.,-MODEL_MATRIX[3].z);
	if (range_floor) {
		float border = abs(mod(p.y + 3.5, 7.) - 3.5);
		lane = 1. - smoothstep(.13-aa, .13+aa, abs(p.x+22.));
		ink = 1. - smoothstep(.27-aa, .27+aa, abs(p.x+22.));
		gap = 1.;
		strip = 1. - smoothstep(.14-aa, .14+aa, border);
		channel = 1. - smoothstep(.09-aa, .09+aa, border);
		trim = 0.;
		tick = 1. - smoothstep(.085-aa, .085+aa, abs(mod(p.x+2.5, 5.) - 2.5));
	}
	paint = mix(paint,vec3(.115,.132,.168),strip*.80 + ink*.78);
	paint = mix(paint, vec3(.061,.078,.137),channel*(.84-tick*.15));
	paint = mix(paint,vec3(.68,.233,.051),max(max(lane*gap, inlay*.8), trim*.85));
	EMISSION = vec3(.17,.85,1.) * channel * tick * (1.-gap) * (1.-smoothstep(.012,.065,aa));
	if (range_floor) {
		EMISSION = vec3(.17,.85,1.) * channel * tick;
	}
	float shade = texture(occlusion_map,(world.xz-map_start)/map_size).r;
	vec3 a = (world-player_feet) * vec3(1.62,1.15,1.62);
	vec3 b = (world-hunter_feet) * vec3(.74,1.09,.74);
	float contact = clamp(1.0 - min(dot(a,a),dot(b,b)),0.,1.);
	shade *= 1.0 - .38 * contact * contact;
	// Tighten the shadow under a loaded foot. Let it fade as the heel rises.
	vec3 left = (world - left_sole) * vec3(4.2, 6.0, 4.2);
	vec3 right = (world - right_sole) * vec3(4.2, 6.0, 4.2);
	float sole = max(0.0, 1.0 - min(dot(left,left), dot(right,right)));
	shade *= 1.0 - .58 * sole * sole;
	AO = shade;
	paint *= mix(vec3(.08,.09,.16),vec3(1.),shade);
	ALBEDO = mix(vec3(.176,.168,.231), paint, step(.8, local_normal.y));
	ROUGHNESS = clamp(.78 + .10 * grain(tile) + .027 * weather - .14*strip, .53, .92);
	METALLIC = .025 + strip*.17 + lane*.19;
}
