extends RefCounted

# A run in eight letters: its random seed and the options it drew from. Typing
# the code brings back the same run, even after unlocking more.
# No I, L, O or U, so nothing in a code looks like something else.
const LETTERS := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const SEED_BITS := 32

static func code(value: int, pool: int) -> String:
	var bits := (value & 0xFFFFFFFF) | ((pool & 0xFF) << SEED_BITS)
	var text := ""
	for i in 8:
		text = LETTERS[bits & 31] + text
		bits >>= 5
	return text.insert(4, "-")

# The seed and the pool, or nothing when this is not a code.
static func read(text: String) -> Array[int]:
	text = text.to_upper().replace("-", "").replace(" ", "").replace("O", "0").replace("I", "1").replace("L", "1")
	if text.length() != 8:
		return []
	var bits := 0
	for letter in text:
		var digit := LETTERS.find(letter)
		if digit < 0:
			return []
		bits = (bits << 5) | digit
	return [bits & 0xFFFFFFFF, bits >> SEED_BITS]
