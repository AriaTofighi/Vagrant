extends RefCounted

const WEAVE = preload("res://art/twill_normal.png")
const KNIT = preload("res://art/knit_normal.png")
const CANVAS = preload("res://art/canvas_normal.png")
const NYLON = preload("res://art/nylon_normal.png")
const LEATHER = preload("res://art/leather_normal.png")
const STRANDS = preload("res://art/hair_strands.png")
# The player's clothes: weave, relief and shine. Cloth has no plastic sheen.
const CLOTH := {
	"Hoodie": [KNIT, 1.0, .25], "Rib knit": [KNIT, .8, .25], "Lace": [KNIT, .7, .25],
	"Canvas": [CANVAS, 1.0, .25], "Nylon": [NYLON, .9, .38], "Leather": [LEATHER, .9, .42],
	"Thread": [null, 0.0, .2], "Dark thread": [null, 0.0, .2], "Rubber": [null, 0.0, .3],
	"Skin": [null, 0.0, .4], "Nails": [null, 0.0, .5], "Scalp": [null, 0.0, .1], "Hair": [null, 0.0, .35],
}
const BRUSH = preload("res://art/brushed_roughness.png")
# Baked in art/gunsmith.py. Colour, then shade, roughness and metal, then relief.
const GUNS := {
	"Carbine finish": [preload("res://art/carbine_albedo.webp"), preload("res://art/carbine_surface.webp"), preload("res://art/carbine_normal.webp")],
	"Shotgun finish": [preload("res://art/shotgun_albedo.webp"), preload("res://art/shotgun_surface.webp"), preload("res://art/shotgun_normal.webp")],
	"Locator finish": [preload("res://art/locator_albedo.webp"), preload("res://art/locator_surface.webp"), preload("res://art/locator_normal.webp")],
	"Blaster finish": [preload("res://art/blaster_albedo.webp"), preload("res://art/blaster_surface.webp"), preload("res://art/blaster_normal.webp")],
}

# Configure shared imported materials once at instantiation. StandardMaterial3D
# supplies the view-dependent rim and tangent-space normal mapping.
static func apply(mesh: Mesh) -> void:
	for index in mesh.get_surface_count():
		var paint := mesh.surface_get_material(index) as StandardMaterial3D
		if not paint or paint.emission_enabled:
			continue
		if paint.resource_name in GUNS:
			coat(paint)
			continue
		paint.vertex_color_use_as_albedo = true
		if paint.resource_name in CLOTH:
			dress(paint)
			continue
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

static func coat(paint: StandardMaterial3D) -> void:
	var maps: Array = GUNS[paint.resource_name]
	paint.albedo_color = Color.WHITE
	paint.albedo_texture = maps[0]
	paint.ao_enabled = true
	paint.ao_texture = maps[1]
	paint.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	paint.roughness = 1.0
	paint.roughness_texture = maps[1]
	paint.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	paint.metallic = 1.0
	paint.metallic_texture = maps[1]
	paint.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	paint.normal_enabled = true
	paint.normal_texture = maps[2]
	paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

static func dress(paint: StandardMaterial3D) -> void:
	var cloth: Array = CLOTH[paint.resource_name]
	paint.metallic_specular = cloth[2]
	if cloth[0]:
		paint.normal_enabled = true
		paint.normal_texture = cloth[0]
		paint.normal_scale = cloth[1]
		# The weave is fine, so keep it sharp when a surface turns away.
		paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if paint.resource_name == "Hair":
		paint.albedo_texture = STRANDS
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		paint.alpha_scissor_threshold = 0.42
		paint.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
		paint.alpha_antialiasing_edge = 0.3
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED
