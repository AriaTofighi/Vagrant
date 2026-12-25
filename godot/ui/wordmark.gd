extends RefCounted

# The VAGRANT logo. The second A is a wall with a gold door in it, after the
# doorway behind the title. Letters are 100 units tall and lean with the page
# titles. Draw it as a vector at the final size so the edges stay sharp.
const SIZE := Vector2(602, 104)
# Baseline of the letters, measured from the top of the artwork.
const BASELINE := 102.0
const LEAN := 12.0
const LETTERS := [
	["M0 0H28L46 66L64 0H92L60 100H32Z", 0],
	["M0 100L32 0H60L92 100H64L46 34L28 100Z", 70],
	["M14 0H76V23H27V77H50V63H40V42H76V100H14L0 86V14Z", 162],
	["M0 0H64L78 14V50L68 60L80 100H52L42 65H27V100H0ZM27 23V43H51V23Z", 248],
	["M0 100L32 0H60L92 100H58V50H34V100Z", 332],
	["M0 0H28L57 54V0H84V100H56L27 46V100H0Z", 428],
	["M0 0H78V24H52.5V100H25.5V24H0Z", 520],
]
const DOOR := Rect2(371, 55, 14, 45)

static func texture(scale: float) -> ImageTexture:
	var letters := ""
	for letter: Array in LETTERS:
		letters += '<path transform="translate(%d 0)" fill-rule="evenodd" d="%s"/>' % [letter[1], letter[0]]
	var art := """<svg xmlns="http://www.w3.org/2000/svg" width="602" height="104">
		<g transform="translate(2 2) skewX(-%s)">
			<g fill="#eef5f7">%s</g>
			<rect x="%s" y="%s" width="%s" height="%s" fill="#ffbd31"/>
		</g>
	</svg>""" % [LEAN, letters, DOOR.position.x, DOOR.position.y, DOOR.size.x, DOOR.size.y]
	var image := Image.new()
	if image.load_svg_from_string(art, scale) != OK:
		push_error("Could not draw the logo.")
	return ImageTexture.create_from_image(image)
