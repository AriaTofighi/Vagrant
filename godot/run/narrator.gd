extends RefCounted

# The Oracle, thinking aloud about the run. DESIGN.md, section 10: it is not
# talking to you, only processing your existence, and you happen to hear it. No
# lines are written yet. Add some to a moment below and they are heard, shown and
# quoted on the results screen. An empty moment stays silent.
#
# Lines are display only and never affect the simulation. A line waits while an
# enemy is winding up an attack, and is dropped if it waits too long.
const PATIENCE := 4.0
const GAP := 5.0
# When each moment comes:
#   start       a run begins
#   enter2, enter3  the second and third Space
#   wave        a wave is over
#   last_agent  the last wave of a Space is over
#   agent       an Agent has fallen
#   enraged     an Agent is at half health
#   phase2 to phase4  the last Agent changes
#   caught      the player has stood still for too long
#   salvage     an upgrade crate is opened
#   low         the player is nearly down
#   win, death  the run is over
const LINES := {
	"start": [], "enter2": [], "enter3": [], "wave": [], "last_agent": [], "agent": [], "enraged": [],
	"phase2": [], "phase3": [], "phase4": [], "caught": [], "salvage": [], "low": [], "win": [], "death": [],
}

var enabled := true
var line := ""
var left := 0.0
# How far into the run this is, by Space.
var mood := 1
# Counts the lines shown, so the game knows when a new one starts.
var spoken := 0
var _next := ""
var _wait := 0.0
var _quiet := 0.0
var _used: Dictionary[String, bool] = {}
var _rng := RandomNumberGenerator.new()

# Whether anything has been written yet.
static func written() -> bool:
	return LINES.values().any(func(lines: Array) -> bool: return not lines.is_empty())

func begin() -> void:
	_rng.randomize()
	_used.clear()
	mood = 1
	line = ""
	left = 0.0
	_next = ""
	_quiet = 0.0
	say("start")

func enter(space: int) -> void:
	mood = space
	# The first Space has the opening line of the run.
	say("enter%d" % space if LINES.has("enter%d" % space) else "start", true)

# Important moments replace whatever is showing. The rest wait their turn.
func say(moment: String, important := false) -> void:
	var fresh: Array[String] = []
	for candidate: String in LINES[moment]:
		if not _used.has(candidate):
			fresh.append(candidate)
	if fresh.is_empty() or not enabled or (not important and (_next != "" or _quiet > 0.0)):
		return
	_next = fresh[_rng.randi_range(0, fresh.size() - 1)]
	_wait = PATIENCE
	if important:
		left = 0.0
		_quiet = 0.0

# What the results screen quotes.
func last_word() -> String:
	return _next if _next != "" else line

func tick(dt: float, warning: bool) -> void:
	if not enabled:
		line = ""
		_next = ""
		return
	left = maxf(0.0, left - dt)
	_quiet = maxf(0.0, _quiet - dt)
	if left == 0.0:
		line = ""
	if _next == "" or left > 0.0:
		return
	_wait -= dt
	if warning and _wait > 0.0:
		return
	if not warning:
		line = _next
		spoken += 1
		_used[line] = true
		left = 2.2 + line.length() * 0.035
		_quiet = left + GAP
	_next = ""
