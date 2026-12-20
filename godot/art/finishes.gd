extends RefCounted

const WEAVE = preload("res://art/twill_normal.png")
const BRUSH = preload("res://art/brushed_roughness.png")

# Configure shared imported materials once at instantiation. StandardMaterial3D
# supplies the view-dependent rim and tangent-space normal mapping.
static func apply(mesh: Mesh) -> void:
	for index in mesh.get_surface_count():
		var paint := mesh.surface_get_material(index) as StandardMaterial3D
		if not paint or paint.emission_enabled:
			continue
		paint.vertex_color_use_as_albedo = true
		paint.rim_enabled = true
		paint.rim = 0.12
		paint.rim_tint = 0.65
		match paint.resource_name:
			"Storm weave", "Ripstop", "Waxed canvas", "Sienna", "Sienna shadow":
				paint.normal_enabled = true
				paint.normal_texture = WEAVE
				paint.normal_scale = 0.32
			"Brushed titanium", "Blue graphite", "Blackened metal", "Brass", "Gunmetal", "Field graphite", \
			"Parkerized steel", "Oxide", "Honed steel", "Forged alloy", "Antique brass":
				paint.roughness_texture = BRUSH
				paint.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
