extends Node
## --autotest: the whole story without a player's hands: teleports to each target, minigames solve themselves,
## dialogues advance on their own. Finds broken steps fast; playtest.gd is the one that really plays.
## Flags: --from <directive id>, --upto <directive id>, --sides (also do every request and page), --chaos (save, leave to the
## title and Continue at every step, ride to a wrong floor, switch innies), --shots, --tag <name for the log>.

const Quests := preload("res://scripts/quests.gd")

var main
var fails := 0
var tag := ""
var shots := false
var chaos := false
var sides := false


func run() -> void:
	tag = str(Game.args.get("tag", "autotest"))
	shots = Game.args.has("shots")
	chaos = Game.args.has("chaos")
	sides = Game.args.has("sides")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://renders"))
	FileAccess.open("res://renders/%s.log" % tag, FileAccess.WRITE)
	Engine.time_scale = float(Game.args.get("speed", 1.0))
	_check_texts()
	await _wait(1.0)
	await _shot("00_title")
	if Game.args.has("from"):
		Game.new_game()
		Game.simulate_to(Quests.index_of(str(Game.args["from"])))
		await main.start_game(false)
	elif Game.args.has("oldsave"):
		# a 2.x save must continue in 3.0: --oldsave <directive number 0..17, or 18 = finished>
		var n := int(str(Game.args["oldsave"]))
		var f := FileAccess.open(Game.save_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"v": 1, "directive": n, "step": 1, "quota": 5.0 * n, "active": "irving", "level": "severed",
			"finished": n >= 18, "code": "4071", "flags": {}, "items": {}, "unlocked": ["mark", "dylan", "irving", "helly"], "lang": "ru"}))
		f.close()
		Game.load_game()
		await main.start_game(false)
		_log("old save %d -> %s q=%d code=%s" % [n, Quests.LIST[Game.directive]["id"] if not Game.finished else "end", int(Game.quota), Game.code])
	else:
		await main.start_game(true)
	await _wait(1.0)
	if Game.args.has("menus"):
		await _menus()
		main.get_tree().quit(0)
		return
	var upto := Quests.index_of(str(Game.args.get("upto", ""))) if Game.args.has("upto") else 999
	while not Game.finished and Game.directive < upto:
		if not await _step():
			break
	if Game.finished:
		await _free_play()
	_log("AUTOTEST DONE fails=%d directive=%s quota=%d finished=%s requests=%d pages=%d" % [fails,
		Quests.LIST[Game.directive]["id"] if not Game.finished else "end", int(Game.quota), str(Game.finished), Game.requests_done(), Game.pages.size()])
	await _wait(0.5)
	main.get_tree().quit(1 if fails > 0 else 0)


func _step() -> bool:
	var di := Game.directive
	var st := Game.step
	var d: Dictionary = Quests.LIST[di]
	await _settle()
	if Game.directive != di or Game.step != st:
		return true
	if chaos:
		await _chaos()
	if sides:
		await _do_sides()
	if Game.level != main.level.lname:
		_fail("level mismatch")
	_log("%s s%d %s q=%d %s %s" % [d["id"], st, str(main.story.cur_step().get("k")), int(Game.quota), Game.shift, main.level.lname])
	var guard := 0
	while Game.directive == di and Game.step == st and not Game.finished and guard < 14:
		guard += 1
		var need: String = main.goal_innie()
		if need != "":
			main.set_active(need)
			if Game.active != need:
				_fail("%s: cannot switch to %s" % [d["id"], need])
				return false
		var g: Dictionary = main.story.main_goal()
		if g.is_empty():
			_fail("%s s%d: no goal" % [d["id"], st])
			return false
		if guard == 1 and st == 0:
			await _shot("%02d_%s" % [di, d["id"]])
		if not await _act(g):
			_fail("%s s%d: cannot reach %s" % [d["id"], st, str(g)])
			return false
		await _settle()
	if Game.directive == di and Game.step == st and not Game.finished:
		_fail("%s s%d stuck" % [d["id"], st])
		await _shot("FAIL_%s" % d["id"])
		return false
	return true


func _act(g: Dictionary) -> bool:
	## stand next to the goal (checking that it can be walked to) and use it
	var p: Actor = main.player()
	if p == null:
		return false
	if p.seated:
		p.stand_up()
	var to: Vector3
	if g["kind"] == "talk":
		var a: Actor = main.actors[g["id"]]
		to = main.level.nearest_walkable(a.global_position + Vector3(0.9, 0, 0.9))
	else:
		if not main.level.interactables.has(g["id"]) or not main.story.available(g["id"]):
			return false
		to = main.level.interactables[g["id"]]["stand"]
	var path: PackedVector3Array = main.level.find_path(p.global_position, to)
	if p.global_position.distance_to(to) > 1.0 and (path.is_empty() or path[-1].distance_to(to) > 1.3):
		_log("no path from %s to %s" % [str(p.global_position), str(to)])
		return false
	p.stop()
	p.global_position = to
	main.snap_camera()
	await main.get_tree().process_frame
	if g["kind"] == "talk":
		main.story.on_talk(g["id"])
	else:
		main.story.on_use(g["id"])
	await main.get_tree().process_frame
	if main.mg_open == null:
		await _wait(1.4)
	if main.mg_open != null and shots:
		await _wait(0.6)
		await _shot("mg_%s_%s" % [main.story.did(), g["id"]])
	return true


func _reachable(to: Vector3) -> bool:
	var path: PackedVector3Array = main.level.find_path(main.player().global_position, to)
	return not path.is_empty() and path[-1].distance_to(to) < 1.3


func _settle(limit: float = 90.0) -> void:
	## wait until the game gives control back
	var t := 0.0
	var calm := 0
	while calm < 4 and t < limit:
		await main.get_tree().process_frame
		t += get_process_delta_time()
		calm = calm + 1 if not main.ui_busy() and not main.story._caught_lock else 0
	if t >= limit:
		_fail("control never came back (dlg=%s mg=%s acting=%s)" % [str(main.dlg.active), str(main.mg_open), str(main.story.acting)])
		main.story.acting = false


func _do_sides() -> void:
	# pages lying on this floor
	for id in main.level.interactables.keys():
		if main.level.interactables.has(id) and main.level.interactables[id].get("what", "") == "page" and not main.story.stealth_on():
			if not _reachable(main.level.interactables[id]["stand"]):
				continue                       # still behind a locked door; the final count checks that none is left
			await _act({"kind": "use", "id": id})
			await _settle()
			if not Game.pages.has(id):
				_fail("page %s not taken" % id)
	if main.story.stealth_on():
		return
	for q in Quests.SIDE:
		if main.story.side_offered(q) and q.get("level", "severed") == main.level.lname:
			var gv: String = q["giver"]
			if not main.actors.has(gv) and not main.level.interactables.has(gv):
				_fail("%s: giver %s is not here" % [q["id"], gv])
				continue
			if not main.actors.has(gv) or main.story.find_ctx("talk", gv).is_empty():
				await _act({"kind": "talk" if main.actors.has(gv) else "use", "id": gv})
				await _settle()
	for q in Quests.SIDE:
		var guard := 0
		while main.story.side_active(q) and guard < 16:
			guard += 1
			var c := {}
			for x in main.story.contexts():
				if x["id"] == q["id"]:
					c = x
			if c.is_empty() or main.story.step_level(c) != main.level.lname:
				break
			var need: String = main.story.step_innie(c)
			if need != "" and need != Game.active:
				main.set_active(need)
			var g: Dictionary = main.story.ctx_goal(c)
			if g.is_empty() or main.story.find_ctx(g["kind"], g["id"]).get("id", q["id"]) != q["id"]:
				break
			if not await _act(g):
				_fail("%s step %d: cannot do %s" % [q["id"], c["i"], str(g)])
				break
			await _settle()
		if Game.side.get(q["id"], 0) == Game.SIDE_DONE and not has_meta(q["id"]):
			set_meta(q["id"], true)
			_log("   request %s done" % q["id"])


func _chaos() -> void:
	## the things people do that a straight run never does
	var before := [Game.directive, Game.step, Game.active, Game.level, Game.shift, int(Game.quota), Game.items.duplicate()]
	for id in Game.unlocked:
		main.set_active(id)
	if before[2] in Game.unlocked:
		main.set_active(before[2])
	# half of a two-person step, then leave
	if main.story.cur_step().get("k") in ["otc", "posts"]:
		if main.goal_innie() != "":
			main.set_active(main.goal_innie())
		await _act(main.story.main_goal())
		await _settle()
	main.open_pause()
	main.to_title()
	await _wait(0.3)
	if Game.args.has("savefile"):
		Game.load_game()
	await main.start_game(false)
	await _settle()
	var after := [Game.directive, Game.step, Game.active, Game.level, Game.shift, int(Game.quota), Game.items.duplicate()]
	before[2] = after[2]
	for st in [before, after]:
		st[6] = st[6].keys()
		st[6].sort()
	if str(before) != str(after):
		_fail("Continue changed the state: %s -> %s" % [str(before), str(after)])
	var p: Actor = main.player()
	if p.busy:
		_fail("the innie is stuck after Continue")
	# ride to a wrong floor and see whether the game leads back
	var lift: String = {"severed": "red_elevator", "testing": "red_elevator_up", "stacks": "stacks_up"}[main.level.lname]
	if Game.flag("open_red") and main.story.cur_step().get("k") != "level" and not main.story.stealth_on() \
			and not (Game.shift == "night" and Game.directive < Quests.index_of("v3")):
		var home: String = main.level.lname
		await _act({"kind": "use", "id": lift})
		await _settle()
		if main.level.lname == home:
			_fail("the elevator did not go")
		var n := 0
		while main.level.lname != home and n < 3:
			n += 1
			await _act(main.story.main_goal())
			await _settle()
		if main.level.lname != home:
			_fail("GO TO GOAL does not lead back to " + home)


func _free_play() -> void:
	## after the end: both shifts can be visited, the remaining requests can be finished, the dance replays
	if chaos:
		Game.save_game()
		if Game.args.has("savefile"):
			Game.load_game()
		await main.start_game(false)
	await _settle()
	for i in 3:
		if sides:
			await _do_sides()
			if Game.flag("open_red"):
				await _act({"kind": "use", "id": "red_elevator"})
				await _settle()
				await _do_sides()
				await _act({"kind": "use", "id": "stacks_up" if main.level.lname == "stacks" else "red_elevator_up"})
				await _settle()
		var sh := Game.shift
		await _act({"kind": "use", "id": "elevator_main"})
		await _settle()
		if Game.shift == sh:
			_fail("free play: the shift does not change")
	if Game.shift == "night":
		await _act({"kind": "use", "id": "elevator_main"})
		await _settle()
	await _act({"kind": "talk", "id": "milchick"})
	await _settle()
	await _shot("99_end")
	if sides and (Game.requests_done() < Quests.SIDE.size() or Game.pages.size() < Quests.PAGES):
		_fail("left over: %d/%d requests, %d/%d pages" % [Game.requests_done(), Quests.SIDE.size(), Game.pages.size(), Quests.PAGES])


func _check_texts() -> void:
	## every key the quest tables will ask for exists in both languages
	var keys := []
	var lines := []
	for list in [Quests.LIST, Quests.SIDE]:
		for q in list:
			keys.append_array([q["id"] + "_title", q["id"] + "_desc"])
			for k in ["done", "intro"]:
				if q.get(k, "") != "":
					lines.append(q[k])
			if q.has("giver"):
				lines.append(q["id"] + "_offer")
				keys.append("perk_" + q["perk"])
			if q.has("after") and q.has("act"):
				keys.append(q["after"])
			for i in q["steps"].size():
				var s: Dictionary = q["steps"][i]
				if s["k"] not in ["otc", "dance"] and not (q["id"] == "d17"):
					keys.append("%s_s%d" % [q["id"], i])
				if s.has("label"):
					keys.append(s["label"])
				if s.has("item"):
					keys.append(s["item"])
				if s.has("give"):
					keys.append("item_" + s["give"])
				if s.has("toast"):
					keys.append(s["toast"])
				if s.get("dlg", "") != "":
					if s["k"] == "visit":
						for id in s["ids"]:
							lines.append("%s_%s" % [s["dlg"], id])
					else:
						lines.append(s["dlg"])
	for l in Quests.LABELS.values():
		keys.append(l)
	lines.append_array(Quests.FLAVOUR.values())
	for lang in ["en", "ru"]:
		for k in keys:
			if not Game._txt[lang].has(k):
				_fail("no text %s/%s" % [lang, k])
		for k in lines:
			if not Game._dlg[lang].has(k):
				_fail("no dialogue %s/%s" % [lang, k])


func _shot(name: String) -> void:
	if not shots or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://renders/auto"))
	main.get_viewport().get_texture().get_image().save_png("res://renders/auto/%s.png" % name)


func _menus() -> void:
	## --menus: screenshots of every window of the pause menu, with requests running and pages found
	for q in Quests.SIDE.slice(0, 5):
		Game.side[q["id"]] = 0 if q != Quests.SIDE[0] else Game.SIDE_DONE
	Game.pages = {"pg1": true, "pg3": true}
	await _settle()
	await _wait(5.0)
	await _shot("m0_hud")
	main.open_map()
	await _wait(0.8)
	await _shot("m1_map")
	main.close_menu()
	for tab in ["archive", "requests", "pages"]:
		main.open_archive(tab)
		await _wait(0.8)
		await _shot("m2_" + tab)
		main.close_menu()
	main.open_pause()
	await _wait(0.8)
	await _shot("m3_pause")


func _wait(t: float) -> void:
	await main.get_tree().create_timer(t).timeout


func _fail(s: String) -> void:
	fails += 1
	_log("FAIL " + s)


func _log(s: String) -> void:
	print("AUTOTEST ", s)
	var f := FileAccess.open("res://renders/%s.log" % tag, FileAccess.READ_WRITE)
	if f:
		f.seek_end()
		f.store_line(s)
