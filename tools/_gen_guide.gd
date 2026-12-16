extends SceneTree

func _c(group: String, label: String, actions: Array, verb: String, hint: String, fallback: String = "") -> GuideControl:
	var c := GuideControl.new()
	c.group = group
	c.label = label
	c.actions = PackedStringArray(actions)
	c.verb = verb
	c.hint = hint
	c.keyboard_fallback = fallback
	return c

func _e(file: String, section: String, order: int, title: String, summary: String, steps: Array, tips: Array, timeline: Array = [], caption: String = "", frames: bool = true) -> void:
	var e := GuideEntry.new()
	e.id = StringName(file)
	e.section = section
	e.order = order
	e.title = title
	e.summary = summary
	e.steps = PackedStringArray(steps)
	e.tips = PackedStringArray(tips)
	e.timeline = PackedStringArray(timeline)
	e.timeline_caption = caption
	e.timeline_in_frames = frames
	var err := ResourceSaver.save(e, "res://data/guide/mechanics/%s.tres" % file)
	assert(err == OK)

func _init() -> void:
	var c := GuideControls.new()
	c.rows = [
		_c("Move", "Move", ["move_forward", "move_left", "move_back", "move_right"], "", "Walk. Hold sprint to run."),
		_c("Move", "Look", ["look_left", "look_right", "look_up", "look_down"], "", "Turn the camera. While locked on, it follows the opponent.", "Mouse"),
		_c("Move", "Jump", ["jump"], "", "Jump. You can't guard in the air."),
		_c("Move", "Sprint", ["sprint"], "hold", "Run faster. Costs stamina while you run."),
		_c("Move", "Dash", ["dash"], "", "A quick step that dodges through attacks for a moment. Costs {dash_stamina} stamina and cancels the end of your attacks."),
		_c("Move", "Lock-on", ["lock_on"], "", "Keeps you and the camera facing the opponent. Press again to let go."),
		_c("Fight", "Jab", ["light_attack"], "", "Press up to three times for a combo. The third jab hits harder and knocks back."),
		_c("Fight", "Heavy", ["heavy_attack"], "", "A slower, harder hit ({heavy.damage} damage) that breaks a guard."),
		_c("Fight", "Barrage", ["barrage"], "hold", "A flurry of punches for up to {barrage_max_frames|s}. When two barrages meet, mash it to win the clash."),
		_c("Fight", "Guard", ["guard"], "hold", "Blocks hits from the front. Blocked hits drain stamina, and your guard breaks at zero. Press it just before a hit for a perfect block."),
		_c("Fight", "Grab", ["grab"], "", "Beats a guard but loses to any strike. If you get grabbed, press it fast to break free."),
		_c("Hamon & more", "Breathe", ["breathe"], "hold", "Charges Hamon, which stays banked. Your next fresh jab or heavy spends it."),
		_c("Hamon & more", "Menu", ["release_mouse"], "", "Character swap, training dummy, feedback and this guide. The fight keeps going."),
	]
	assert(ResourceSaver.save(c, "res://data/guide/controls.tres") == OK)

	_e("stamina", "Basics", 0, "Stamina",
		"Attacks, dashes, sprinting and blocked hits all spend stamina. It refills after a short pause.",
		[], ["Run out while guarding and your guard breaks: you can't act for {guard_broken_frames|s}.",
			"It refills slower while you hold guard."])
	_e("jab_combo", "Basics", 10, "Jab combo",
		"Three quick jabs. The third hits harder and knocks the opponent back.",
		["Press [light_attack] up to three times.", "If they block, cancel the end with [dash] and get out."],
		["Hits for {jabs[0].damage}, {jabs[1].damage}, then {jabs[2].damage}."])
	_e("heavy", "Basics", 20, "Heavy",
		"A slower swing that breaks through a guard and leaves the blocker open.",
		["Press [heavy_attack]."],
		["Hits for {heavy.damage}.", "The wind-up is easy to see, so a quick dash can punish it."])
	_e("dash", "Basics", 30, "Dash",
		"A fast quickstep that goes through attacks for a moment. Costs {dash_stamina} stamina.",
		["Press [dash] while moving in any direction.", "Press [dash] during the end of an attack to cancel it."],
		[], ["Dodges|{dash_iframe_end - dash_iframe_start + 1}|window", "Open|{dash_frames - dash_iframe_end}|plain"],
		"You can't be hit during the pink part.")
	_e("dash_attacks", "Basics", 40, "Dash attacks",
		"Attack as a dash ends for a faster version with more reach.",
		["Press [dash], then [light_attack], [heavy_attack] or [barrage] as it ends."],
		["The dash heavy breaks guard too.", "Great right after a perfect dash."],
		["Dash|{dash_attack_from}|plain", "Attack now|{dash_frames - dash_attack_from + dash_attack_grace}|gold"],
		"Press the attack inside the gold part.")
	_e("barrage", "Basics", 50, "Barrage",
		"Hold for a flurry of fast punches, up to {barrage_max_frames|s}. Each hit is small, but it adds up.",
		["Hold [barrage]."],
		["After a barrage you wait {barrage_cooldown|s} to use it again.", "Two barrages that meet start a clash."])
	_e("guard", "Defense", 0, "Guard",
		"Hold to block hits from the front. Blocked hits cost stamina instead of health.",
		["Hold [guard]."],
		["Heavies, dash heavies and the Hamon special break a guard.", "A grab goes straight through it.", "You move slower while guarding."])
	_e("perfect_block", "Defense", 10, "Perfect block",
		"Press guard just before a hit lands to deflect it. The attacker staggers and time slows for a moment.",
		["Press [guard] right before the hit lands."],
		["You get {perfect_block_stamina_refund} stamina back.",
			"The attacker staggers for {parry_stagger_frames|s}. Hit them back."],
		["Plain block|24|plain", "Perfect|{perfect_block_frames}|gold", "Hit|5|hit"],
		"Mashing guard shrinks the window to {perfect_block_spam_frames|s}.")
	_e("perfect_dash", "Defense", 20, "Perfect dash",
		"Dash through an attack at the last moment. Time slows and the attacker staggers, open to a dash attack.",
		["Press [dash] just as the hit is about to land."],
		["Follow up with a dash jab or dash heavy.", "Dashing backward takes you too far to punish."],
		["Perfect|{perfect_dash_frames}|gold", "Dodges|{dash_iframe_end - perfect_dash_frames}|window", "Open|{dash_frames - dash_iframe_end}|plain"],
		"The hit has to land in the first part of your dash.")
	_e("clash", "Defense", 30, "Barrage clash",
		"When two barrages meet, both fighters lock together. Mash to win, and the winner lands a finisher.",
		["Barrage into their barrage, or answer a blocked barrage with [barrage].", "Mash [barrage] faster than them."],
		["The finisher hits for {clash_finisher.damage}.", "An even mash knocks you both back."])
	_e("grab", "Grabs", 0, "Grab",
		"Beats a guard but loses to any strike. A caught fighter takes a knee and a headbutt.",
		["Get close and press [grab]."],
		["Deals {throw_knee.damage + throw_finish.damage} in total.", "Can't catch someone who is attacking, stunned or dashing.",
			"A miss leaves you open for {grab.recovery|s}."])
	_e("grab_break", "Grabs", 10, "Break a grab",
		"Caught? Press grab right away to break free and push you both apart.",
		["Press [grab] as soon as you're caught."],
		[], ["Break|{throw_break_frames}|gold", "Knee|{throw_knee_frame - throw_break_frames}|risk", "Headbutt|{throw_frame - throw_knee_frame}|risk"],
		"You have {throw_break_frames|s} to react.")
	_e("hamon_bank", "Hamon", 0, "Breathe & bank",
		"Hold breathe to charge Hamon. It stays banked until you spend it, fading slowly.",
		["Hold [breathe] to charge."],
		["You move slowly while breathing, and a hit stops it.",
			"Breathing for over {breath_max_frames|s} leaves you winded for {winded_frames|s}."],
		["Charging|{hamon_strike_cost}|plain", "Strike ready|{hamon_special_cost - hamon_strike_cost}|window", "Special ready|{max_hamon - hamon_special_cost}|gold"],
		"A full charge takes {max_hamon / hamon_charge_per_second} s of breathing.", false)
	_e("hamon_strike", "Hamon", 10, "Hamon strike",
		"With {hamon_strike_cost} or more banked, your next fresh jab becomes a Hamon strike.",
		["Bank Hamon with [breathe].", "Press [light_attack]."],
		["Hits for {hamon_strike.damage} and spends {hamon_strike_cost}.", "Jabs later in a combo and dash attacks never spend Hamon."])
	_e("hamon_special", "Hamon", 20, "Hamon special",
		"With {hamon_special_cost} or more banked, your next heavy becomes the Hamon special. It breaks guard.",
		["Bank Hamon with [breathe].", "Press [heavy_attack]."],
		["Hits for {hamon_special.damage} and spends {hamon_special_cost}."])
	print("guide data written")
	quit()
