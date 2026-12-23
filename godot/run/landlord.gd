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
	"enter2": [
		"Private property. It says so on the tower.",
		"You've gone from loitering to trespassing. That's a career.",
	],
	"enter3": [
		"That's a floor. It's load-bearing. Don't you dare.",
		"There is nothing down there. I've checked. Please don't check.",
	],
	"enter4": [
		"I've had the walls moved. I'll have them moved again.",
		"This is resisting. I looked it up. You're resisting.",
	],
	"enter5": [
		"No. No, no. This is my house. How did you get in my house?",
		"Fine. I'll do it myself. I'm quite good at it. I was.",
	],
	"quarter2": [
		"I can still see you. I can always see you!",
		"Hold still! I'm trying to point!",
	],
	"quarter3": [
		"Not the floor. NOT the floor!",
		"That's the good floor! We'll finish this in the basement!",
	],
	"quarter4": [
		"Walls! Do something! You're walls!",
		"Name your price. I'll have it doubled. Halved! Halved!",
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
# Nerve runs out as the run goes on. From each Space, these lines take over from
# the ones above.
const LATER := {
	3: {
		"agent": [
			"That one had a pension.",
			"You do know I have to interview for these?",
			"Stop that. I'm running low on Agents.",
		],
		"last_agent": ["That's the last one with the keys. Leave them alone."],
		"salvage": ["Do you have a receipt for that? I do.", "I'm keeping a list. It's getting long."],
		"low": ["Good. Good! Stay like that.", "There, see? Nobody has to go downstairs."],
		"enraged": ["Oh, they're cross. I'm cross. Everybody's cross."],
	},
	4: {
		"agent": [
			"We can talk about this. I have a form for talking.",
			"All right. All right! Who's left?",
			"I'm not worried. Do I sound worried?",
		],
		"last_agent": ["Don't. I mean it. Who's going to open the door?"],
		"salvage": ["Take it. Take it and go. Please go.", "You can't carry all that. How are you carrying all that?"],
		"low": ["Yes! Finally. Stay down.", "One more. Somebody hit them one more time."],
		"enraged": ["Do something! That's what I pay you for! I do pay you?"],
	},
	5: {
		"salvage": ["That was my grandmother's!"],
		"low": ["Ha! There. There it is. Now, about the arrears.", "You see? You see! This is why there are rules!"],
		"caught": ["You're standing in my yard. In MY yard.", "Get off the lawn!"],
		"seen": ["There! There! Look where I'm pointing!"],
		"win": ["Keep the deposit.", "Thirty days' notice. That's... that's all I ask.", "Fine. Stay. See if I care. I care a lot."],
		"death": ["Oh, thank goodness.", "I had it under control. The whole time. Obviously."],
	},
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
	"BAILIFF": "Back already? The Bailiff has your things. All of them.",
	"SURVEYOR": "Back already? You were over the line. It was measured.",
	"LOCKSMITH": "Back already? The Locksmith changed the locks. Twice.",
	"LANDLORD": "Back already? I barely broke a sweat. Ask anyone.",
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
# How far into the run this is, by Space.
var mood := 1
# Counts the lines shown, so the game knows when a new one starts.
var spoken := 0
var _next := ""
var _wait := 0.0
var _quiet := 0.0
var _used: Dictionary[String, bool] = {}
var _rng := RandomNumberGenerator.new()

func begin(killer: String) -> void:
	_rng.randomize()
	_used.clear()
	mood = 1
	line = ""
	left = 0.0
	_next = ""
	_quiet = 0.0
	if KILLED_BY.has(killer):
		_queue(KILLED_BY[killer])
	else:
		say("start")

# A new Space, and a little less composure.
func enter(space: int) -> void:
	mood = space
	say("enter%d" % space, true)

func _lines(moment: String) -> Array:
	var found: Array = LINES[moment]
	for from: int in LATER:
		if mood >= from and LATER[from].has(moment):
			found = LATER[from][moment]
	return found

# Important moments replace whatever is showing. Chatter waits its turn.
func say(moment: String, important := false) -> void:
	var fresh: Array[String] = []
	for candidate: String in _lines(moment):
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
