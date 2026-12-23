extends RefCounted

# The Landlord owns the Realm, watches every run and thinks you owe them.
# Lines are display only and never affect the simulation. A line waits while
# an enemy is winding up an attack, and is dropped if it waits too long.
const PATIENCE := 4.0
const GAP := 5.0
const LINES := {
	"start": [
		"You can't sleep here. You can't stand here, either.",
		"Ah. The one who left without giving notice.",
		"This is private property. All of it. Everywhere.",
		"I'd ask for references, but I've seen how you live.",
	],
	"wave": [
		"I'm charging you for the noise.",
		"That was a load-bearing robot.",
		"Do you know what those cost to replace? You will.",
		"I've added that to your bill.",
		"You missed a spot. Several, in fact.",
		"Other tenants manage without the grappling hook.",
		"I'm sending someone round. Quite a few someones.",
	],
	"salvage": [
		"That's coming out of your deposit.",
		"Put that back. It's on the inventory.",
		"Fixtures and fittings stay with the property!",
		"That was bolted down for a reason.",
	],
	"low": [
		"Shall I call it a night for you?",
		"You're looking a bit run-down. Like the east wing.",
		"I can have the space cleaned by morning.",
	],
	"boss": [
		"Constable, there's someone loitering.",
		"I didn't want to involve the Constable. That's a lie.",
	],
	"agent": [
		"That's coming out of your deposit.",
		"Do you know how long they had worked here?",
		"The others heard that, by the way. They're taking notes.",
	],
	"last_agent": [
		"Go on, then. They've been practising.",
		"One left. The good one, as it happens.",
	],
	"caught": [
		"There. Standing. That's the offence.",
		"Move along, or be moved along.",
		"Is this your spot now? Is that what this is?",
	],
	"trespass": [
		"Private property. It says so on the tower.",
		"You've gone from loitering to trespassing. That's a career.",
	],
	"seen": [
		"There you are. Everyone, there they are.",
		"Smile. That light's connected to something.",
		"I see you. I see everything. It's in the lease.",
	],
	"enraged": [
		"They haven't had to run in years. Look what you've done.",
		"Now you've made it personal. And expensive.",
	],
	"win": [
		"Fine. Stay. The rent just went up.",
		"I have a drawer full of those, you know.",
	],
	"death": [
		"Vacant again. Lovely.",
		"I'll put the notice back up, then.",
		"And they said you were hard to move on.",
		"Your deposit is non-refundable, by the way.",
	],
}
const KILLED_BY := {
	"SKITTERER": "Back already? The little ones got you last time.",
	"WEAVER": "Back already? Do look out for the slow-moving orbs.",
	"STRIDER": "Back already? It ran in a straight line, you know.",
	"KESTREL": "Back already? Try not standing in the red light.",
	"WARDEN": "Back already? The big slow one sends its regards.",
	"CONSTABLE": "Back already? The Constable kept your shoes.",
	"WITNESS": "Back already? There was a witness, you know.",
	"TURNKEY": "Back already? The Turnkey has a room ready.",
	"RUNNER": "Back already? The Runner beat you to it.",
	"INFORMANT": "Back already? Someone mentioned you'd be round.",
	"MAGISTRATE": "Back already? The sentence stands.",
}
const HAS_BUILD := {
	"dead_air": "You float a lot for someone with nowhere to go.",
	"no_fixed_address": "Running won't help. Oh. It is helping.",
	"backdraft": "Stop setting fire to my airspace.",
	"hard_landing": "Mind the floor! That's original paving.",
	"second_wind": "Twice? Nobody needs to dash twice.",
	"bank_shot": "Those bounce marks won't buff out.",
}

var enabled := true
var line := ""
var left := 0.0
var _next := ""
var _wait := 0.0
var _quiet := 0.0
var _used: Dictionary[String, bool] = {}
var _rng := RandomNumberGenerator.new()

func begin(killer: String) -> void:
	_rng.randomize()
	_used.clear()
	line = ""
	left = 0.0
	_next = ""
	_quiet = 0.0
	if KILLED_BY.has(killer):
		_queue(KILLED_BY[killer])
	else:
		say("start")

# Important moments replace whatever is showing. Chatter waits its turn.
func say(moment: String, important := false) -> void:
	var fresh: Array[String] = []
	for candidate: String in LINES[moment]:
		if not _used.has(candidate):
			fresh.append(candidate)
	if not fresh.is_empty():
		_queue(fresh[_rng.randi_range(0, fresh.size() - 1)], important)

func remark(upgrades: Array[String]) -> bool:
	for id in upgrades:
		if HAS_BUILD.has(id) and not _used.has(HAS_BUILD[id]):
			_queue(HAS_BUILD[id])
			return true
	return false

func _queue(text: String, important := false) -> void:
	if not enabled or (not important and (_next != "" or _quiet > 0.0)):
		return
	_next = text
	_wait = PATIENCE
	if important:
		left = 0.0
		_quiet = 0.0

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
		_used[line] = true
		left = 2.2 + line.length() * 0.035
		_quiet = left + GAP
	_next = ""
