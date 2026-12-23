shader_type sky;

uniform float danger = 0.0;
uniform vec3 wash = vec3(1.0);
// Each Space has a sky of its own. The defaults are the first dawn.
uniform vec3 solar_axis = vec3(-.420, .225, -.879);
uniform vec3 near_sun = vec3(1.22, .491, .266);
uniform vec3 band = vec3(.563, .495, .73);
uniform vec3 mid_air = vec3(.121, .259, .594);
uniform vec3 top_air = vec3(.047, .15, .366);
uniform vec3 disc = vec3(4.3, 3.73, 2.32);
uniform float disc_size = .0325;
uniform float halo = 1.0;
uniform float clouds = 0.0;
uniform vec3 cloud_lit = vec3(1.0, .8, .7);
uniform vec3 cloud_dark = vec3(.3, .28, .4);
uniform float stars = 0.0;

float hash(vec2 p) {
	vec3 h = fract(p.xyx * vec3(.1031, .1030, .0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float value(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// Keep the solar disc out of the radiance cube: the directional light
// already supplies its specular highlight. Use a cool lower hemisphere
// to bounce soft blue light into graphite recesses.
void sky() {
	vec3 ray = EYEDIR;
	vec3 solar = normalize(solar_axis);
	float alignment = max(0.0, dot(ray, solar));
	float angle = length(ray - solar);
	float y = ray.y;
	vec3 horizon = mix(band, near_sun, .16 + .84 * pow(alignment, 3.0));
	vec3 upper = mix(mid_air, top_air, smoothstep(.27, .85, y));
	vec3 air = mix(horizon, upper, smoothstep(-.052, .326, y));
	float glow = exp(-angle * 4.7);
	air += vec3(1.28,.50,.142) * glow * halo;
	vec3 lower = mix(vec3(.105, .116, .279), horizon, smoothstep(-.4,.0,y));
	lower += vec3(.45,.148,.089) * pow(alignment, 4.0) * halo;
	vec3 result = mix(lower, air, smoothstep(-.04,.021,y));
	if (AT_CUBEMAP_PASS) {
		result = mix(result, vec3(.292,.364,.583), .44 + .35 * smoothstep(.0, .72, -y));
	} else {
		vec3 warning = mix(vec3(.16, .018, .10), vec3(1.4, .115, .055),
				exp(-abs(y) * 4.0));
		result = mix(result, warning, .88 * danger);
		if (stars > 0.0 && y > 0.0) {
			vec2 at = ray.xz / (.35 + y) * 90.0;
			float spark = hash(floor(at));
			result += stars * step(.985, spark) * (1.0 - smoothstep(.1, .34, length(fract(at) - .5))) * smoothstep(.05, .4, y);
		}
		result += vec3(2.2,1.04,.46) * exp(-angle * 23.0) * halo;
		float face = 1.0 - smoothstep(disc_size - .0015, disc_size, angle);
		// A large disc is a moon, with seas.
		float seas = disc_size > .06 ? .80 + .20 * smoothstep(.35, .6, value(ray.xy * 22.0 + ray.z * 9.0)) : 1.0;
		result = mix(result, disc * seas, face);
		if (clouds > 0.0 && y > .0) {
			// Flat banks with one hard edge, to sit with low-poly shapes.
			vec2 at = ray.xz / (y + .16) * 1.5 + TIME * .004;
			float body = value(at) * .6 + value(at * 2.3) * .28 + value(at * 5.1) * .12;
			float cover = smoothstep(.68 - clouds * .2, .70 - clouds * .2, body);
			float inner = smoothstep(.0, .012, value((at + vec2(.0, .16)) * 1.0) * .6 + value((at + vec2(.0, .16)) * 2.3) * .28 + value((at + vec2(.0, .16)) * 5.1) * .12 - body);
			result = mix(result, mix(cloud_lit, cloud_dark, inner), cover * smoothstep(.0, .14, y) * .82);
		}
	}
	COLOR = result * wash;
}
