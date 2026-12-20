shader_type spatial;

// The mesh stores linear paint and baked occlusion in COLOR, and the metal
// response and light output in the two UV channels.
varying vec3 local;

void vertex() {
    local = VERTEX;
}

float hash(vec3 p) {
    p = fract(p * vec3(.1031, .11369, .13787));
    p += dot(p, p.yzx + 19.19);
    return fract((p.x + p.y) * p.z);
}

void fragment() {
    float mottling = sin(local.y * 3.7 + sin(local.z * 2.3)) * sin(local.x * 2.8 + local.z);
    float fade = 1.0 - smoothstep(.008, .028, length(fwidth(local)));
    float grain = (hash(floor(local * 82.0)) - .5) * fade;
    ALBEDO = COLOR.rgb * COLOR.a * (1.0 + .024 * mottling + .055 * grain);
    AO = COLOR.a;
    ROUGHNESS = clamp(UV.x + .045 * mottling + .11 * grain, .21, .9);
    METALLIC = UV.y;
    EMISSION = COLOR.rgb * UV2.x;
}
