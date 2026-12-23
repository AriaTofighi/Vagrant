shader_type sky;

uniform float danger = 0.0;
uniform vec3 wash = vec3(1.0);

// Keep the solar disc out of the radiance cube: the directional light
// already supplies its specular highlight. Use a cool lower hemisphere
// to bounce soft blue light into graphite recesses.
void sky() {
	vec3 ray = EYEDIR;
	vec3 solar = normalize(vec3(-.420, .225, -.879));
	float alignment = max(0.0, dot(ray, solar));
	float angle = length(ray - solar);
	float y = ray.y;
	vec3 apricot = vec3(1.22, .491, .266);
	vec3 horizon = mix(vec3(.563, .495, .73), apricot, .16 + .84 * pow(alignment, 3.0));
	vec3 zenith = vec3(.047, .15, .366);
	vec3 upper = mix(vec3(.121, .259, .594), zenith, smoothstep(.27, .85, y));
	vec3 air = mix(horizon, upper, smoothstep(-.052, .326, y));
	float glow = exp(-angle * 4.7);
	air += vec3(1.28,.50,.142) * glow;
	vec3 lower = mix(vec3(.105, .116, .279), horizon, smoothstep(-.4,.0,y));
	lower += vec3(.45,.148,.089) * pow(alignment, 4.0);
	vec3 result = mix(lower, air, smoothstep(-.04,.021,y));
	if (AT_CUBEMAP_PASS) {
		result = mix(result, vec3(.292,.364,.583), .44 + .35 * smoothstep(.0, .72, -y));
	} else {
		vec3 warning = mix(vec3(.16, .018, .10), vec3(1.4, .115, .055),
				exp(-abs(y) * 4.0));
		result = mix(result, warning, .88 * danger);
		result += vec3(2.2,1.04,.46) * exp(-angle * 23.0);
		result += vec3(4.3,3.73,2.32) * (1.0 - smoothstep(.031,.0325,angle));
	}
	COLOR = result * wash;
}
