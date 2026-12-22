extends RefCounted

# The VAGRANT logo. A grapple cable forms the crossbar of the second A, then
# swings up through the N and T to the anchor marker from the HUD. Letters are
# 100 units tall and lean with the rest of the interface. Draw it as a vector
# at the final size so the edges stay sharp.
const SIZE := Vector2(664, 154)
# Baseline of the letters, measured from the top of the artwork.
const BASELINE := 152.0
const LEAN := 12.0
const LETTERS := [
	["M0 0H28L46 66L64 0H92L60 100H32Z", 0],
	["M0 100L32 0H60L92 100H64L46 34L28 100Z", 70],
	["M14 0H76V23H27V77H50V63H40V42H76V100H14L0 86V14Z", 162],
	["M0 0H64L78 14V50L68 60L80 100H52L42 65H27V100H0ZM27 23V43H51V23Z", 248],
	["M0 100L32 0H60L92 100H64L46 34L28 100Z", 332],
	["M0 0H28L57 54V0H84V100H56L27 46V100H0Z", 428],
	["M0 0H78V24H52.5V100H25.5V24H0Z", 520],
]
const CABLE := "M640 -34Q540 66 336 72"

static func texture(scale: float) -> ImageTexture:
	var letters := ""
	for letter: Array in LETTERS:
		letters += '<path transform="translate(%d 0)" fill-rule="evenodd" d="%s"/>' % [letter[1], letter[0]]
	var art := """<svg xmlns="http://www.w3.org/2000/svg" width="664" height="154">
		<g transform="translate(2 52) skewX(-%s)">
			<mask id="gap" maskUnits="userSpaceOnUse" x="-100" y="-100" width="900" height="300">
				<rect x="-100" y="-100" width="900" height="300" fill="#fff"/>
				<path d="%s" fill="none" stroke="#000" stroke-width="11"/>
			</mask>
			<g fill="#fff4d6" mask="url(#gap)">%s</g>
			<path d="%s" fill="none" stroke="#ffbd31" stroke-width="3.6"/>
		</g>
		<path transform="translate(649.2 18)" fill-rule="evenodd" fill="#ffbd31" d="M0 -15L13 0L0 15L-13 0ZM0 -6L-5 0L0 6L5 0Z"/>
	</svg>""" % [LEAN, CABLE, letters, CABLE]
	var image := Image.new()
	if image.load_svg_from_string(art, scale) != OK:
		push_error("Could not draw the logo.")
	return ImageTexture.create_from_image(image)
