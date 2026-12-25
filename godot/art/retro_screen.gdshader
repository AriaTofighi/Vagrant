shader_type canvas_item;
render_mode unshaded;

// The 3D picture as an old console would show it: fewer lines and fewer colours,
// with an ordered dither between them. It sits under the interface, which stays
// at the window's own resolution.
uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform float lines = 540.0;
uniform float levels = 36.0;

const float BAYER[16] = float[16](0., 8., 2., 10., 12., 4., 14., 6., 3., 11., 1., 9., 15., 7., 13., 5.);

void fragment() {
	vec2 size = 1. / SCREEN_PIXEL_SIZE;
	float block = max(1., floor(size.y / lines + .5));
	vec2 cell = floor(FRAGCOORD.xy / block);
	vec3 paint = textureLod(screen, (cell + .5) * block * SCREEN_PIXEL_SIZE, 0.).rgb;
	ivec2 at = ivec2(mod(cell, 4.));
	float threshold = (BAYER[at.y * 4 + at.x] + .5) / 16.;
	COLOR = vec4(floor(paint * levels + threshold) / levels, 1.);
}
