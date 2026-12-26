extends LineEdit

# A number that takes sums as well: 12/5, +=2, *=1.5 or sin(t*TAU)*4 across a
# selection. Dragging its label sideways changes it too.
const MapMath = preload("res://editor/map_math.gd")
# A step for this many pixels of dragging.
const PIXELS := 5.0

# Returns the number now, or NAN if the selection has different ones.
var read: Callable
# Takes a function of (value, piece, i, n) that returns the new value.
var write: Callable
# Before and after a drag, and before each move of it.
var hold := Callable()
var again := Callable()
var let_go := Callable()
var step := 0.05
var whole := false
var _shown := ""
var _from := 0.0
var _gone := 0.0

func _init() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	select_all_on_focus = true
	context_menu_enabled = false
	text_submitted.connect(func(_words: String) -> void:
		_commit()
		release_focus())
	focus_exited.connect(_commit)

func refresh() -> void:
	if has_focus():
		return
	var now: float = read.call()
	_shown = "" if is_nan(now) else String.num(snappedf(now, 0.001), 3).trim_suffix(".0")
	placeholder_text = "mixed" if is_nan(now) else ""
	text = _shown

func _commit() -> void:
	if text.strip_edges() == _shown:
		return
	var total := MapMath.sum(text)
	_shown = text.strip_edges()
	if total:
		write.call(func(value: float, piece: Dictionary, i: int, n: int) -> float:
			var out := MapMath.worked(total, value, piece, i, n, fposmod(sin(i * 127.1 + 311.7) * 43758.5453, 1.0))
			return value if is_nan(out) else out)
	refresh.call_deferred()

# Let a label change this by dragging.
func pull_with(label: Control) -> void:
	label.mouse_filter = MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = CURSOR_HSIZE
	label.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_from = read.call()
				_gone = 0.0
				if hold.is_valid():
					hold.call()
			elif let_go.is_valid():
				let_go.call()
		elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_gone += event.relative.x
			_pull(roundf(_gone / PIXELS) * (1.0 if whole else step) * (10.0 if event.shift_pressed else 1.0)))

func _pull(by: float) -> void:
	var from := _from
	if again.is_valid():
		again.call()
		write.call(func(value: float, _piece: Dictionary, _i: int, _n: int) -> float: return snappedf(value + by, 0.001))
	elif not is_nan(from):
		write.call(func(_value: float, _piece: Dictionary, _i: int, _n: int) -> float: return snappedf(from + by, 0.001))
