extends RefCounted

# Outlines from Tomorrow ExtraBold Italic, with a doorway in the second A.
# The transform maps the font's upward Y axis to the original logo bounds.
const SIZE := Vector2(602, 104)
const BASELINE := 102.0

static func texture(scale: float) -> ImageTexture:
	var art := """<svg xmlns="http://www.w3.org/2000/svg" width="602" height="104">
		<g transform="translate(-9 102) scale(0.110271 -0.135)">
			<path transform="translate(0 0)" fill-rule="evenodd" fill="#eef5f7" d="M211 0 121 496 164 737H436L414 186H456L611 737H900L857 496L594 0Z"/>
			<path transform="translate(695 0)" fill-rule="evenodd" fill="#eef5f7" d="M10 0 308 737H798L829 0H537L539 109H351L315 0ZM412 290H542L547 568H505Z"/>
			<path transform="translate(1525 0)" fill-rule="evenodd" fill="#eef5f7" d="M145 0 51 95 147 642 275 737H786L880 642L851 475L553 476L572 584H427L351 153H451L584 251H487L514 404H838L767 0H541L552 61L468 0Z"/>
			<path transform="translate(2327 0)" fill-rule="evenodd" fill="#eef5f7" d="M45 0 175 737H776L871 642L814 322L741 268L791 0H506L471 228H375L335 0ZM402 381H546L581 584H438Z"/>
			<path transform="translate(3114 0)" fill="#ffbd31" d="M355 0L401 270H543L496 0Z"/>
			<path transform="translate(3114 0)" fill-rule="evenodd" fill="#eef5f7" d="M10 0 308 737H798L829 0H537L591 310H367L312 0Z"/>
			<path transform="translate(3944 0)" fill-rule="evenodd" fill="#eef5f7" d="M45 0 175 737H433L534 368L599 737H860L730 0H474L375 385L306 0Z"/>
			<path transform="translate(4709 0)" fill-rule="evenodd" fill="#eef5f7" d="M209 0 304 540H107L142 737H827L792 540H595L500 0Z"/>
		</g>
	</svg>"""
	var image := Image.new()
	if image.load_svg_from_string(art, scale) != OK:
		push_error("Could not draw the logo.")
	return ImageTexture.create_from_image(image)
