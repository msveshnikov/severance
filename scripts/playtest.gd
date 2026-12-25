extends Node
## --playtest: plays the whole story the way a person does on a phone. Nothing is called directly: every action
## is a touch event (Input.parse_input_event, mouse emulated from touch like on Android) on what is on screen.
## The player follows the HUD: the target marker / arrow, the glowing portrait of the innie to switch to,
## dialogue taps, and each minigame is played through its own buttons in real time.
## Writes renders/<tag>.log; ends with "PLAYTEST DONE fails=N ...". Flags: --from <directive id>, --upto <directive id>, --sides
## (also accept and finish requests), --mouse (a mouse on a PC instead of a finger), --tag <log name>, --skill 0..1.

const Quests := preload("res://scripts/quests.gd")
const STEP_TIMEOUT := 300.0

var main
var fails := 0
var taps := 0
var catches := 0
var hops := 0
var ui_blocked := 0
var _t_start := 0.0
var _step_taps := 0
var _notes := []
var _stall := 0
var tag := "playtest"
var mouse := false
var sides := false


func run() -> void:
	_t_start = _now()
	tag = str(Game.args.get("tag", "playtest"))
	mouse = Game.args.has("mouse")
	sides = Game.args.has("sides")
	var lp := "res://renders/%s.log" % tag
	if FileAccess.file_exists(lp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(lp))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://renders/" + tag))
	_log("start viewport=%s window=%s mobile=%s" % [str(_vp_size()), str(DisplayServer.window_get_size()), str(Game.is_mobile)])
	_heartbeat()
	await _wait(1.5)
	# title screen: tap NEW GAME (or CONTINUE, when the test starts in the middle)
	if Game.args.has("from"):
		Game.new_game()
		Game.simulate_to(Quests.index_of(str(Game.args["from"])))
		main.start_game(false)
	else:
		var nb := _find_button(main.menu, Game.t("new_game"))
		if nb == null:
			_fail("no New game button on the title screen")
			return _done()
		await tap_control(nb)
		await _wait(1.0)
		var yes := _find_button(main.menu_layer, Game.t("yes"))
		if yes:
			await tap_control(yes)
	await _until(func(): return main.state == "play", 10.0)
	await _wait(2.0)
	await _shot("00_start")
	var upto := Quests.index_of(str(Game.args["upto"])) if Game.args.has("upto") else 999
	while not Game.finished and Game.directive < upto:
		if sides and not main.story.stealth_on():
			await _play_sides()
		var di := Game.directive
		var st := Game.step
		var t0 := _now()
		_step_taps = 0
		var ok: bool = await _play({})
		_log("%-4s s%d %-14s %5.1fs taps=%d %s" % [Quests.LIST[di]["id"], st, _step_kind(di, st), _now() - t0, _step_taps, "OK" if ok else "FAIL"])
		if not ok:
			await _shot("FAIL_%s_s%d" % [Quests.LIST[di]["id"], st])
			break
		if Game.directive != di:
			await _shot("%02d_%s" % [di, Quests.LIST[di]["id"]])
	while main.dlg.active:
		await _dialog()
	await _wait(1.0)
	_done()


func _heartbeat() -> void:
	## every 30 s: where are we (for diagnosing a hang)
	while true:
		await _wait(30.0)
		var p: Actor = main.player()
		_log("   .. t=%ds %s s%d dlg=%s mg=%s acting=%s pos=%s moving=%s" % [int(_now() - _t_start), main.story.did(), Game.step,
			str(main.dlg.active), main.mg_open.title_lbl.text if main.mg_open else "-", str(main.story.acting),
			str(p.global_position.snapped(Vector3.ONE * 0.1)) if p else "-", str(p.moving()) if p else "-"])


func _done() -> void:
	for n in _notes:
		_log("NOTE " + str(n))
	_log("PLAYTEST DONE fails=%d directive=%d quota=%d finished=%s taps=%d hops=%d catches=%d ui_blocked=%d time=%ds" % [
		fails, Game.directive, int(Game.quota), str(Game.finished), taps, hops, catches, ui_blocked, int(_now() - _t_start)])
	await _wait(0.5)
	main.get_tree().quit()


func _step_kind(di: int, st: int) -> String:
	if di >= Quests.LIST.size():
		return ""
	var s: Array = Quests.LIST[di]["steps"]
	if st >= s.size():
		return ""
	var d: Dictionary = s[st]
	return "%s:%s" % [d["k"], d.get("who", d.get("id", ""))]


# ------------------------------------------------------------------ requests
func _play_sides() -> void:
	for q in Quests.SIDE:
		if q.get("level", "severed") != main.level.lname:
			continue
		if main.story.side_offered(q):
			var gv: String = q["giver"]
			var kind := "talk" if main.actors.has(gv) else "use"
			if not main.story.find_ctx(kind, gv).is_empty():
				continue
			if not await _play({"q": q, "goal": {"kind": kind, "id": gv}}):
				return
		var guard := 0
		while main.story.side_active(q) and guard < 6:
			guard += 1
			var t0 := _now()
			var i: int = Game.side[q["id"]]
			var c := _ctx(q["id"])
			if c.is_empty() or main.story.step_level(c) != main.level.lname:
				break
			var g: Dictionary = main.story.ctx_goal(c)
			if g.is_empty() or main.story.find_ctx(g["kind"], g["id"]).get("id", q["id"]) != q["id"]:
				break
			var ok: bool = await _play({"q": q, "i": i})
			_log("   request %s s%d %5.1fs %s" % [q["id"], i, _now() - t0, "OK" if ok else "FAIL"])
			if not ok:
				await _shot("FAIL_%s_%d" % [q["id"], i])
				return


func _ctx(id: String) -> Dictionary:
	for c in main.story.contexts():
		if c["id"] == id:
			return c
	return {}


# ------------------------------------------------------------------ one step, like a player
func _play(side: Dictionary) -> bool:
	## {} = the main directive's step; {q, goal} = take the request; {q, i} = step i of the request
	var di := Game.directive
	var st := Game.step
	var t0 := _now()
	var tries := 0
	while true:
		if side.is_empty():
			if Game.directive != di or Game.step != st or Game.finished:
				return true
		elif side.has("goal"):
			if Game.side.has(side["q"]["id"]):
				return true
		elif Game.side[side["q"]["id"]] != side["i"]:
			return true
		if side.has("i") and _ctx(side["q"]["id"]).is_empty() and not main.ui_busy():
			_note("the shift ended before request %s was finished (it can be done after the finale)" % side["q"]["id"])
			return true
		if _now() - t0 > STEP_TIMEOUT:
			_fail("%s s%d %s: no progress in %ds" % [main.story.did(), st, str(side), int(STEP_TIMEOUT)])
			return false
		if await _handle_ui():
			continue
		if main.state != "play" or main.get_tree().paused or main.ui_busy():
			await _wait(0.2)
			continue
		var p: Actor = main.player()
		# 1. switch to the innie the HUD asks for (glowing portrait)
		var need: String = main.goal_innie() if side.is_empty() else ""
		if side.has("i"):
			var c := _ctx(side["q"]["id"])
			need = main.story.step_innie(c) if not c.is_empty() else ""
			if need == Game.active:
				need = ""
		if need != "":
			var b: Button = main.hud.team_btns.get(need)
			if b == null:
				_fail("%s: needs %s but no portrait button" % [main.story.did(), need])
				return false
			await tap_control(b)
			await _wait(0.6)
			if Game.active != need:
				tries += 1
				if tries > 5:
					_fail("%s: tapping %s's portrait does not switch" % [main.story.did(), need])
					return false
			continue
		# 2. the objective
		var g: Dictionary = main.story.main_goal() if side.is_empty() else side.get("goal", {})
		if side.has("i"):
			g = main.story.ctx_goal(_ctx(side["q"]["id"]))
		var tp = main.story.goal_pos(g)
		if tp == null:
			await _wait(0.5)
			if _now() - t0 > 20.0:
				_fail("%s s%d: no objective marker" % [main.story.did(), st])
				return false
			continue
		var aim: Vector3 = tp + Vector3(0, 0.9 if g["kind"] == "talk" else (0.0 if tp.y > 0.9 else 0.6), 0)
		await _sneak_wait()
		var sp: Vector2 = main.cam.unproject_position(aim)
		var near: bool = p.global_position.distance_to(Vector3(tp.x, 0, tp.z)) < 9.0
		var blocker := _ui_at(sp)
		if _on_screen(sp, 40.0) and near and blocker == null:
			tries += 1
			if tries > 10:
				_fail("%s s%d: tapped %s %d times, nothing happened (at %s)" % [main.story.did(), st, str(g), tries - 1, str(p.global_position)])
				return false
			await tap(sp)
			await _follow_walk()
			await _wait(0.4)
		else:
			if _on_screen(sp, 40.0) and near and blocker != null:
				ui_blocked += 1
				_note("%s s%d target hidden under %s" % [main.story.did(), st, blocker.get_class()])
			await _hop_towards(Vector3(tp.x, 0, tp.z))
	return true


func _safe(sp: Vector2) -> bool:
	var vs := _vp_size()
	return sp.x > 110 and sp.x < vs.x - 110 and sp.y > 120 and sp.y < vs.y - 120 and _ui_at(sp) == null


func _hop_towards(goal: Vector3) -> void:
	## walk toward an off-screen target the way people do: tap the floor far along the corridor that leads there
	var p: Actor = main.player()
	var d0 := p.global_position.distance_to(goal)
	var path: PackedVector3Array = main.level.find_path(p.global_position, main.level.nearest_walkable(goal))
	var best = null
	var cur := p.global_position
	for q in path:
		var n := int(ceil(cur.distance_to(q) / 0.25)) + 1
		var out := false
		for k in n + 1:
			var w := cur.lerp(q, float(k) / n)
			if _safe(main.cam.unproject_position(w)):
				best = w
			else:
				out = true
				break
		if out:
			break
		cur = q
	if best == null:
		_note("no floor to tap toward the goal from %s" % str(p.global_position))
		await tap_control(main.hud.use_btn)
		await _follow_walk(30.0)
		return
	hops += 1
	var who := Game.active
	await tap(main.cam.unproject_position(best))
	if Game.active != who:
		_note("%s: a floor tap switched the innie to %s" % [main.story.did(), Game.active])
	await _follow_walk(12.0)
	if p.global_position.distance_to(goal) > d0 - 0.3:
		_stall += 1
		if _stall >= 3 and main.hud.use_btn.visible:
			_note("walking by taps got stuck near %s, used the GO TO GOAL button" % str(p.global_position.snapped(Vector3.ONE)))
			_stall = 0
			await tap_control(main.hud.use_btn)
			await _follow_walk(30.0)
	else:
		_stall = 0


func _follow_walk(limit: float = 25.0) -> void:
	## wait while the innie walks; freeze when a sleeping Graner wakes up nearby
	await _wait(0.15)
	var t0 := _now()
	while _now() - t0 < limit:
		var p: Actor = main.player()
		if p == null or main.ui_busy():
			return
		if not p.moving() and main.pending.is_empty():
			return
		var g: Actor = main.actors.get("graner")
		if main.story.graner_awake and g and main.story.dir().get("start", "") == "graner_sleeps" \
				and p.global_position.distance_to(g.global_position) < 3.4 and p.moving():
			# stop on the spot (tap own feet) and wait for the snore
			await tap(main.cam.unproject_position(p.global_position + Vector3(0.05, 0, 0.05)))
			await _until(func(): return not main.story.graner_awake, 8.0)
			return
		await main.get_tree().process_frame


func _sneak_wait() -> void:
	## stealth: don't step out while a patrol is looking our way (people see the cones)
	if not main.story.stealth_on():
		return
	var t0 := _now()
	while _now() - t0 < 6.0:
		var p: Actor = main.player()
		var bad := false
		for id in main.story.patrols:
			var pt: Dictionary = main.story.patrols[id]
			var a: Node3D = pt["node"]
			var to: Vector3 = p.global_position - a.global_position
			to.y = 0
			var fwd := Vector3(sin(a.rotation.y), 0, cos(a.rotation.y))
			if to.length() < pt["range"] + 1.0 and fwd.angle_to(to) < deg_to_rad(60) \
					and main.level.line_clear(a.global_position, p.global_position, 0.0):
				bad = true
		if not bad:
			return
		await main.get_tree().process_frame


# ------------------------------------------------------------------ dialogues, minigames, caught
func _handle_ui() -> bool:
	if main.dlg.active:
		await _dialog()
		return true
	var open_mgs := 0
	for c in main.mg_layer.get_children():
		if c is Minigame and not c.is_queued_for_deletion():
			open_mgs += 1
	if open_mgs > 1:
		_fail("%d minigames open at once" % open_mgs)
	if main.mg_open != null:
		await _minigame(main.mg_open)
		return true
	if main.story._caught_lock:
		catches += 1
		_note("caught in %s (%d total)" % [main.story.did(), catches])
		await _until(func(): return not main.story._caught_lock, 20.0)
		return true
	return false


func _dialog() -> void:
	var t0 := _now()
	var n := 0
	while main.dlg.active and _now() - t0 < 120.0:
		await _wait(0.45)
		if not main.dlg.active:
			break
		var ch: BoxContainer = main.dlg.choices
		var opts := []
		for c in ch.get_children():
			if c is Button and not c.is_queued_for_deletion():
				opts.append(c)
		if opts.size() > 0:
			await tap_control(opts[n % opts.size()])
		elif main.dlg.card.visible:
			await tap(_vp_size() / 2.0)
		else:
			await tap_control(main.dlg.panel)
		n += 1
	if main.dlg.active:
		var d = main.dlg
		_fail("dialogue does not advance on taps: idx=%d/%d line=%s card=%s choices=%d typed=%d/%d hovered=%s" % [
			d.idx, d.lines.size(), str(d.lines[d.idx]) if d.idx < d.lines.size() else "-", str(d.card.visible),
			d.choices.get_child_count(), d.text_lbl.visible_characters, d._full, str(main.get_viewport().gui_get_hovered_control())])
		await _shot("FAIL_dialog")


func _minigame(mg: Minigame) -> void:
	var kind := str(mg.get_script().resource_path.get_file()) + ":" + mg.title_lbl.text
	var t0 := _now()
	await _wait(0.8)
	while is_instance_valid(mg) and not mg.finished and _now() - t0 < 240.0:
		if mg.has_method("select_group"):
			await _mg_mdr(mg)
		elif "need" in mg and "zone_c" in mg:
			await _mg_compunction(mg)
		elif "band" in mg and "temp" in mg:
			await _mg_printer(mg)
		elif "calm" in mg:
			await _mg_wellness(mg)
		elif "goats" in mg:
			await _mg_goats(mg)
		elif "entry" in mg:
			await _mg_keypad(mg)
		elif "notes" in mg:
			await _mg_dance(mg)
		elif "letters" in mg:
			await tap_control(mg.slots[mg.answer()])
			await _wait(0.35)
		elif "lamps" in mg:
			await _mg_circuit(mg)
		elif "pads" in mg:
			await _mg_tones(mg)
		elif "clues" in mg:
			await _wait(1.0)
			await tap_control(mg.btns[mg.answer])
			await _wait(0.6)
		elif "mons" in mg:
			await _wait(2.5)
			if _alive(mg):
				await tap_control(mg.mons[mg.odd])
		elif "art" in mg:
			await _mg_jigsaw(mg)
		elif "lb" in mg:
			for id in mg.left:
				if _alive(mg) and not mg.done_ids.has(id):
					await tap_control(mg.lb[id])
					await _wait(0.3)
					await tap_control(mg.rb[id])
					await _wait(0.4)
		elif "ok" in mg:
			await tap_control(mg.btns[(mg.ok + 1) % 4])      # a wrong answer first: it must not end the game
			await _wait(0.8)
			await tap_control(mg.btns[mg.ok])
			await _wait(0.5)
		else:
			await _wait(0.5)
	var ok: bool = is_instance_valid(mg) and mg.finished or not is_instance_valid(mg)
	if ok and is_instance_valid(mg):
		await _shot("mg_%s_%s" % [main.story.did(), str(mg.title_lbl.text).to_lower().replace(" ", "_").left(14).validate_filename()])
	_log("   minigame %s %.1fs %s" % [kind, _now() - t0, "ok" if ok else "TIMEOUT"])
	if not ok:
		_fail("minigame %s not finished in 240s" % kind)
	await _until(func(): return main.mg_open == null, 5.0)


func _alive(mg) -> bool:
	## keep playing this minigame? (each solver gives up after 200 s so the outer loop can report it)
	if not is_instance_valid(mg) or mg.finished:
		return false
	if not mg.has_meta("pt_t0"):
		mg.set_meta("pt_t0", _now())
	return _now() - float(mg.get_meta("pt_t0")) < 200.0


func _mg_circuit(mg) -> void:
	while _alive(mg):
		var i: int = mg.wrong_tile()
		if i < 0:
			return
		await tap(mg.board.get_global_rect().position + mg.tile_rect(i).get_center())
		await _wait(0.12)


func _mg_tones(mg) -> void:
	while _alive(mg):
		if mg.listening:
			await main.get_tree().process_frame
			continue
		await tap_control(mg.pads[mg.seq[mg.pos]])
		await _wait(0.25)


func _mg_jigsaw(mg) -> void:
	for i in mg.order.size():
		if not _alive(mg):
			return
		if mg.order[i] != i:
			await tap_control(mg.btns[i])
			await _wait(0.15)
			await tap_control(mg.btns[mg.order.find(i)])
			await _wait(0.2)


func _mg_mdr(mg) -> void:
	await _wait(0.3)
	for gi in mg.groups.size():
		if mg.finished or not is_instance_valid(mg):
			return
		var g: Dictionary = mg.groups[gi]
		if g["done"]:
			continue
		var cell: int = g["cells"][g["cells"].size() / 2]
		var f: Control = mg.field
		await tap(f.get_global_rect().position + f.cell_pos(cell))
		await _wait(0.2)
		if mg.selected != gi:
			_log("   MDR: tap at %s on group %d did not select (selected=%d, hovered=%s, field=%s)" % [
				str(f.get_global_rect().position + f.cell_pos(cell)), gi, mg.selected,
				_ctl_info(main.get_viewport().gui_get_hovered_control()), str(f.get_global_rect())])
			await _wait(0.5)
			continue
		await tap_control(mg.bins[g["temper"]])
		await _wait(0.35)


func _mg_compunction(mg) -> void:
	var b := _find_button(mg, Game.t("comp_btn"))
	while _alive(mg):
		var ahead: float = 0.5 + 0.5 * sin((mg._tt + 0.06) * mg.spd * 2.0)
		if absf(ahead - mg.zone_c) < mg.zone_w * 0.35:
			await tap_control(b)
			await _wait(0.25)
		await main.get_tree().process_frame


func _mg_printer(mg) -> void:
	var b := _find_button(mg, Game.t("pr_hold"))
	var c := b.get_global_rect().get_center()
	var down := false
	while _alive(mg):
		var want: bool = mg.temp < mg.band - 2.0 - mg.vel * 0.35
		if want != down:
			_touch(c, want)
			down = want
		await main.get_tree().process_frame
	if down:
		_touch(c, false)


func _mg_wellness(mg) -> void:
	var b := _find_button(mg, Game.t("wl_tap"))
	while _alive(mg):
		if absf(mg._phase() - 0.72) < 0.03:
			await tap_control(b)
			await _wait(0.5)
		await main.get_tree().process_frame


func _mg_goats(mg) -> void:
	while _alive(mg):
		for g in mg.goats:
			if g["state"] == "hungry" and g["fed"] < mg.need:
				await tap_control(g["btn"])
		await main.get_tree().process_frame


func _mg_keypad(mg) -> void:
	# the code was told in an earlier dialogue; a player who wrote it down types it
	for ch in Game.code:
		await tap_control(_find_button(mg, ch, true))
		await _wait(0.15)
	await tap_control(_find_button(mg, "OK", true))
	await _wait(1.0)


func _mg_dance(mg) -> void:
	var lc: Control = mg.lane_ctl
	while _alive(mg):
		for n in mg.notes:
			if not n["hit"] and absf(n["t"] - mg.now) < 0.035:
				var lw: float = lc.size.x / 4.0
				var r := lc.get_global_rect()
				await tap(r.position + Vector2(lw * (n["lane"] + 0.5), lc.size.y - 70.0), 1)
		await main.get_tree().process_frame


# ------------------------------------------------------------------ touch input
func _touch(p: Vector2, pressed: bool) -> void:
	if mouse:
		var pos: Vector2 = main.get_viewport().get_final_transform() * p
		var mv := InputEventMouseMotion.new()
		mv.position = pos
		mv.global_position = pos
		mv.button_mask = 0 if pressed else MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mv)
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_LEFT
		m.position = pos
		m.global_position = pos
		m.pressed = pressed
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		Input.parse_input_event(m)
		return
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = main.get_viewport().get_final_transform() * p
	e.pressed = pressed
	Input.parse_input_event(e)


func tap(p: Vector2, hold_frames: int = 3) -> void:
	taps += 1
	_step_taps += 1
	_touch(p, true)
	for i in hold_frames:
		await main.get_tree().process_frame
	_touch(p, false)
	await main.get_tree().process_frame
	await main.get_tree().process_frame


func tap_control(c: Control) -> void:
	if c == null or not is_instance_valid(c):
		_note("tap on a missing control")
		return
	await tap(c.get_global_rect().get_center())


func _ui_at(sp: Vector2) -> Control:
	## the HUD control that would swallow a tap here (what a thumb would hit instead of the world)
	var best: Control = null
	for c in _all_controls(main.hud):
		if not c.is_visible_in_tree() or c.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		if c.get_global_rect().has_point(sp):
			best = c
	return best


func _all_controls(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c is Control:
			out.append(c)
		out.append_array(_all_controls(c))
	return out


func _find_button(root: Node, text: String, exact: bool = false) -> Button:
	if root == null:
		return null
	for c in _all_controls(root):
		if c is Button and c.is_visible_in_tree():
			var bt: String = (c as Button).text
			if (exact and bt == text) or (not exact and bt.to_lower().contains(text.to_lower())):
				return c
	return null


# ------------------------------------------------------------------ util
func _ctl_info(c: Control) -> String:
	if c == null:
		return "none"
	return "%s rect=%s filter=%d" % [str(c.get_path()), str(c.get_global_rect()), c.mouse_filter]


func _on_screen(sp: Vector2, m: float) -> bool:
	var vs := _vp_size()
	return sp.x > m and sp.y > m and sp.x < vs.x - m and sp.y < vs.y - m


func _vp_size() -> Vector2:
	return main.get_viewport().get_visible_rect().size


func _now() -> float:
	return Game.clock


func _wait(t: float) -> void:
	await main.get_tree().create_timer(t, true).timeout


func _until(cond: Callable, limit: float) -> void:
	var t0 := _now()
	while not cond.call() and _now() - t0 < limit:
		await main.get_tree().process_frame


func _fail(s: String) -> void:
	fails += 1
	_log("FAIL " + s)


func _note(s: String) -> void:
	if s not in _notes:
		_notes.append(s)


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	main.get_viewport().get_texture().get_image().save_png("res://renders/%s/%s.png" % [tag, name])


func _log(s: String) -> void:
	print("PLAYTEST ", s)
	var path := "res://renders/%s.log" % tag
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(s)
