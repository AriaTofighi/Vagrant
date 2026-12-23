shader_type spatial;

uniform sampler2D occlusion_map : filter_linear_mipmap, repeat_disable;
uniform vec2 map_start;
uniform vec2 map_size;
uniform vec3 player_feet;
uniform vec3 hunter_feet;
uniform vec3 left_sole;
uniform vec3 right_sole;
uniform bool bowl = false;
instance uniform bool range_floor = false;
instance uniform float bay_width = 7.0;
instance uniform vec2 deck_half = vec2(10.0);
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
	vec3 paint = vec3(.57,.565,.55) * (.82 + .085 * grain(tile) + .017 * weather + .019 * fine);
	paint = mix(paint * .42, paint, seam) + vec3(.065 * bevel - .095 * bolt);
	// Frame the actual footprint. A chamfered inset keeps the middle
	// unmarked for route paint, even on narrow or rotated platforms.
	vec2 rim = deck_half - abs(p);
	float inset = min(min(rim.x, rim.y), (rim.x + rim.y - 1.12) * .707);
	float strip = 1. - smoothstep(.34-aa, .34+aa, inset);
	float trim = 1. - smoothstep(.034-aa, .034+aa, abs(inset-.44));
	float collar = 1. - smoothstep(.13-aa, .13+aa, abs(inset-.47));
	paint = mix(paint, vec3(.075,.088,.12), .86 * strip);
	paint = mix(paint, vec3(.16,.18,.215), .6 * collar);
	paint = mix(paint, vec3(.56,.31,.125), .92 * trim);
	if (bowl) {
		// Wind-worn stone. A darker band follows the bank at its steepest.
		float radius = length(p);
		float strata = sin(radius * .64 + weather * .3 + sin(p.x * .14) * 2.);
		float bank = 1. - smoothstep(1., 11., abs(radius - 50.));
		float drift = sin(p.x * .13 + sin(p.y * .19)) * cos(p.y * .08);
		paint = mix(vec3(.47,.398,.356), vec3(.35,.305,.303), smoothstep(39.,65.,radius));
		paint *= 1. + .052 * drift + .019 * weather + .042 * fine - bank * (.11 + .048 * strata);
		strip = 0.;
		trim = 0.;
	}
	if (range_floor) {
		float border = abs(mod(p.y + deck_half.y + .5*bay_width, bay_width) - .5*bay_width);
		float bay = 1. - smoothstep(.11-aa,.11+aa,border);
		float fire_line = abs(p.x + deck_half.x - 2.);
		float tick = 1. - smoothstep(.08-aa,.08+aa,abs(mod(p.x + deck_half.x + .5, 5.) - 2.5));
		paint = mix(paint, vec3(.046,.056,.088), .88 * max(bay, 1.-smoothstep(.26-aa,.26+aa,fire_line)));
		paint = mix(paint, vec3(.98,.54,.09), max(bay*tick, 1.-smoothstep(.11-aa,.11+aa,fire_line)));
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
	METALLIC = .025 + strip*.17 + trim*.42;
}
