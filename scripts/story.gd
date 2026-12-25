extends Node
class_name Story
## Runs the directives (LIST) and the optional requests (SIDE) of quests.gd with one step runner: places the cast,
## reacts to talk/use/pickup, opens minigames and dialogues, hands out rewards, and drives the set pieces (patrols,
## cameras, sleeping Graner, OTC, the four breakers, the MDE party).
## A "context" (ctx) is one running quest: {side, id, q = quest, s = current step, i = step index}.

const Quests := preload("res://scripts/quests.gd")
const CONE := preload("res://shaders/cone.gdshader")
const UP := {"testing": "red_elevator_up", "stacks": "stacks_up"}
const VISION := deg_to_rad(36)

var main            # main.gd
var level: Level
var actors := {}
var patrols := {}         # key -> {node, actor (null for a camera), pts, i, cone, alert, range, yaw, sweep}
var graner_awake := false
var graner_t := 0.0
var otc_held := {}        # "otc_a"/"otc_b" -> innie id
var post_held := {}       # innie id -> breaker id
var mde_on := false
var idle_timers := {}
var _caught_lock := false
var _cam_t := 0.0
var acting := false       # a talk/use is running (sitting down, dialogue, minigame): ignore repeat taps


func on_talk(npc: String) -> void:
	if acting:
		return
	acting = true
	await _on_talk(npc)
	acting = false


func on_use(id: String) -> void:
	if acting:
		return
	acting = true
	await _on_use(id)
	acting = false


# ------------------------------------------------------------------ which quests are running
func dir() -> Dictionary:
	if Game.finished or Game.directive >= Quests.LIST.size():
		return {}
	return Quests.LIST[Game.directive]


func did() -> String:
	return dir().get("id", "")


func cur_step() -> Dictionary:
	var d := dir()
	if d.is_empty() or Game.step >= d["steps"].size():
		return {}
	return d["steps"][Game.step]


func passed(id: String) -> bool:
	## directive `id` is finished
	return Game.finished or Quests.index_of(id) < Game.directive


func side_active(q: Dictionary) -> bool:
	return Game.side.has(q["id"]) and Game.side[q["id"]] < Game.SIDE_DONE


func side_offered(q: Dictionary) -> bool:
	return not Game.side.has(q["id"]) and passed(q["after"]) and q.get("shift", "day") == Game.shift


func contexts() -> Array:
	## the main directive first, then the accepted requests of this shift
	var out := []
	var s := cur_step()
	if not s.is_empty():
		out.append({"side": false, "id": did(), "q": dir(), "s": s, "i": Game.step})
	for q in Quests.SIDE:
		if side_active(q) and q.get("shift", "day") == Game.shift:
			var i: int = Game.side[q["id"]]
			if i < q["steps"].size():
				out.append({"side": true, "id": q["id"], "q": q, "s": q["steps"][i], "i": i})
	return out


func step_innie(c: Dictionary) -> String:
	if c["s"]["k"] in ["otc", "posts", "collect"]:
		return ""                       # the step itself says who stands where; anybody can pick things up
	return c["s"].get("by", "" if c["side"] else c["q"].get("who", ""))


func step_level(c: Dictionary) -> String:
	return c["s"].get("level", c["q"].get("level", "severed"))


func _flag_of(c: Dictionary, id: String) -> String:
	return ("got_" + id) if c["s"]["k"] == "collect" else ("v_%s_%s" % [c["id"], id])


func _left(c: Dictionary) -> Array:
	## ids of a collect / visit step that are still to do
	var out := []
	for i in c["s"].get("ids", []):
		if not Game.flag(_flag_of(c, i)):
			out.append(i)
	return out


func _hits(c: Dictionary, kind: String, id: String) -> bool:
	var s: Dictionary = c["s"]
	if step_level(c) != level.lname:
		return false
	if kind == "talk":
		return s["k"] == "talk" and s["who"] == id
	match s["k"]:
		"use", "level":
			return s["id"] == id
		"visit":
			return id in _left(c)
		"otc":
			return id in ["otc_a", "otc_b"]
		"posts":
			return id in s["posts"].values()
	return false


func find_ctx(kind: String, id: String) -> Dictionary:
	## the quest this actor / object belongs to right now; one that needs another innie comes last, with "wrong"
	var wrong := {}
	for c in contexts():
		if _hits(c, kind, id):
			var who := step_innie(c)
			if who == "" or who == Game.active:
				return c
			if wrong.is_empty():
				wrong = c.duplicate()
				wrong["wrong"] = who
	return wrong


func offer_of(giver: String) -> Dictionary:
	for q in Quests.SIDE:
		if q["giver"] == giver and side_offered(q):
			return q
	return {}


func talk_wanted(npc: String) -> bool:
	## a co-worker innie is somebody to talk to (not to switch to) while a step asks for it
	var c := find_ctx("talk", npc)
	return not c.is_empty() and not c.has("wrong")


# ------------------------------------------------------------------ world state per directive
func apply_world() -> void:
	## puts the cast and the props where the current directive wants them; safe to call any number of times
	level = main.level
	actors = main.actors
	stop_patrols()
	otc_held.clear()
	post_held.clear()
	mde_on = false
	_caught_lock = false
	for id in Game.INNIES:
		if actors.has(id):
			var a: Actor = actors[id]
			a.busy = false
			a.drop_item()
			if a.idle_anim in ["lever", "dance", "dance2", "cheer"]:
				a.idle_anim = "idle"
				a.play("idle")
	var d := dir()
	for lock in d.get("open", []):
		Game.set_flag("open_" + lock)
	for lock in level.doors:
		if Game.flag("open_" + lock):
			level.open_door(lock, true)
	if level.lname == "severed":
		_place_severed(d)
	else:
		_place_below()
	if Game.has("keycard") or passed("d10"):
		_hide_card()
	_start_stealth(d)
	spawn_pickups()
	main.apply_light()
	main.refresh_hud()


func _seat(id: String, seat: String, a: String = "sit_type") -> void:
	if not actors.has(id) or not level.props_by_id.has(seat):
		return
	var s: Node3D = level.props_by_id[seat]
	var act: Actor = actors[id]
	act.global_position = level.nearest_walkable(s.position + Vector3(sin(s.rotation.y), 0, cos(s.rotation.y)) * 0.7)
	act.sit(s.position, s.rotation.y, a)


func _stand(id: String, pos: Vector3, yaw: float, a: String = "idle") -> void:
	if not actors.has(id):
		return
	var act: Actor = actors[id]
	act.stop()
	act.stand_up()
	act.global_position = pos
	act.rotation.y = yaw
	act.yaw_target = yaw
	act.idle_anim = a
	act.play(a)


func _marker_near(kind: String) -> Vector3:
	return level.nearest_walkable(level.marker_pos(kind))


func _place_severed(d: Dictionary) -> void:
	var di: String = d.get("id", "")
	var st: String = d.get("start", "")
	var k := 0
	for id in Game.INNIES:
		if not actors.has(id):
			continue
		if id == "helly" and "helly" not in Game.unlocked:
			var a: Actor = actors["helly"]
			a.global_position = Vector3(16.5, 0.78, 34.25)
			a.rotation.y = 0
			a.yaw_target = 0
			a.idle_anim = "lie"
			a.play("lie")
			a.busy = true
			continue
		if id == Game.active:
			continue
		k += 1
		if st == "night_spread" and level.marker("night_" + id):
			_stand(id, _marker_near("night_" + id), PI)
		elif st == "gather":
			# everyone keeps away from the desks Irving is about to look at
			_stand(id, level.nearest_walkable(Vector3(24.4 + k * 1.6, 0, 18.4)), PI)
		else:
			_seat(id, "seat_" + id)
	if actors.has("milchick"):
		_stand("milchick", level.marker_pos("npc_milchick"), 0.0, "idle")
		if di == "d2" and Game.step >= 1:
			_seat("milchick", "seat_break_m", "sit")
		if di in ["d16", "d17"] or Game.finished:
			_stand("milchick", Vector3(28.0, 0, 17.6), PI, "idle")
		_seat("cobel", "seat_cobel", "sit_type")
		_stand("burt", level.marker_pos("npc_burt"), PI, "idle")
		_seat("casey", "seat_casey", "sit")
	graner_awake = false
	if Game.shift == "night":
		pass                                    # he walks in his sleep: see _start_stealth
	elif st == "graner_sleeps":
		_seat("graner", "seat_graner", "sleep_sit")
		graner_t = 5.0
	else:
		_seat("graner", "seat_graner", "sit_type")
	# somebody sent away by an earlier step of this directive
	for i in mini(Game.step, d.get("steps", []).size()):
		var s: Dictionary = d["steps"][i]
		if s.has("send"):
			_stand(s["send"][0], _marker_near(s["send"][1]), level.marker_yaw(s["send"][1]))
	if Game.finished:
		level.open_door("waffle", true)


func _place_below() -> void:
	var arrive := level.marker_pos("red_arrive")
	var k := 0
	for id in Game.unlocked:
		if not actors.has(id) or id == Game.active:
			continue
		k += 1
		_stand(id, level.nearest_walkable(arrive + Vector3(0.9 * k, 0, (k % 2) * 1.2 - 0.6)), PI / 2)
	if actors.has("keeper"):
		_stand("keeper", level.marker_pos("npc_keeper"), 0.0, "idle")


func _hide_card() -> void:
	if level.props_by_id.has("keycard"):
		var c: Node = level.props_by_id["keycard"].find_child("INT_card", true, false)
		if c:
			c.visible = false


func spawn_pickups() -> void:
	## whatever is lying on this floor for the running steps, plus the handbook pages not found yet
	level.clear_pickups()
	for c in contexts():
		if c["s"]["k"] == "collect" and step_level(c) == level.lname:
			for id in _left(c):
				var m := level.marker(c["s"]["mk"], id)
				if not m.is_empty():
					level.add_pickup(id, Vector3(m["x"], 0, m["y"]), c["s"]["asset"], "%s" % c["s"]["item"], "quest")
	for m in level.markers:
		if m["k"] == "page" and not Game.pages.has(m["id"]):
			level.add_pickup(m["id"], Vector3(m["x"], 0, m["y"]), "book", "item_page", "page")


# ------------------------------------------------------------------ patrols and cameras
func _start_stealth(d: Dictionary) -> void:
	var list: Array = d.get("stealth", {}).get(level.lname, [])
	var guards := 0
	for key in list:
		if String(key).begins_with("cam"):
			_start_camera(key)
		else:
			guards += 1
			_start_patrol(key, true)
	if Game.shift == "night" and level.lname == "severed" and "night" not in list:
		_start_patrol("night", false)
	Game.set_flag("sneaking", guards > 0)
	if guards > 0:
		var p: Actor = main.player()
		if p:
			p.hold_item("book")
	main.music_for_level()


func stealth_on() -> bool:
	for k in patrols:
		if patrols[k]["sees"]:
			return true
	return false


func _cone(r: float) -> MeshInstance3D:
	var cone := MeshInstance3D.new()
	cone.mesh = _cone_mesh(r, VISION * 2.0)
	var m := ShaderMaterial.new()
	m.shader = CONE
	cone.material_override = m
	cone.position.y = 0.04
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return cone


func _start_patrol(key: String, sees: bool) -> void:
	var id := "graner" if key == "night" else key
	if not actors.has(id) or not level.data["routes"].has(key):
		return
	var pts := PackedVector3Array()
	for p in level.data["routes"][key]:
		pts.append(Vector3(p[0], 0, p[1]))
	var a: Actor = actors[id]
	a.stop()
	a.stand_up()
	a.idle_anim = "idle"
	a.global_position = pts[0]
	var r := 6.0
	if id == "graner" and Game.perk("blind_eye"):
		r = 4.2
	var cone: MeshInstance3D = null
	if sees:
		cone = _cone(r)
		a.add_child(cone)
	patrols[key] = {"node": a, "actor": a, "pts": pts, "i": 1, "cone": cone, "alert": 0.0, "range": r, "sees": sees}
	a.walk_route(PackedVector3Array([pts[1]]), 1.5 if sees else 1.1)


func _start_camera(key: String) -> void:
	var m := level.marker("cam", key)
	if m.is_empty():
		return
	var n := Node3D.new()
	n.position = Vector3(m["x"], 0, m["y"])
	level.add_child(n)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.15, 0.16)
	var lens := StandardMaterial3D.new()
	lens.albedo_color = Color(1, 0.25, 0.2)
	lens.emission_enabled = true
	lens.emission = Color(1, 0.2, 0.15)
	lens.emission_energy_multiplier = 2.5
	for b in [[Vector3(0.08, 2.3, 0.08), Vector3(0, 1.15, 0), mat], [Vector3(0.24, 0.2, 0.42), Vector3(0, 2.35, 0.1), mat],
			[Vector3(0.12, 0.12, 0.06), Vector3(0, 2.35, 0.33), lens]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b[0]
		mi.mesh = bm
		mi.position = b[1]
		mi.material_override = b[2]
		n.add_child(mi)
	var cone := _cone(6.5)
	n.add_child(cone)
	var yaw := deg_to_rad(m.get("yaw", 0.0))
	n.rotation.y = yaw
	patrols[key] = {"node": n, "actor": null, "cone": cone, "alert": 0.0, "range": 6.5, "sees": true, "yaw": yaw,
		"sweep": deg_to_rad(m.get("sweep", 70.0)) * 0.5, "ph": patrols.size() * 1.7}


func _cone_mesh(r: float, ang: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 14
	for i in n:
		var a0 := -ang / 2 + ang * i / n
		var a1 := -ang / 2 + ang * (i + 1) / n
		st.set_uv(Vector2(0, 0))
		st.add_vertex(Vector3.ZERO)
		st.set_uv(Vector2(1, 0))
		st.add_vertex(Vector3(sin(a0), 0, cos(a0)) * r)
		st.set_uv(Vector2(1, 0))
		st.add_vertex(Vector3(sin(a1), 0, cos(a1)) * r)
	return st.commit()


func stop_patrols() -> void:
	for key in patrols:
		var p: Dictionary = patrols[key]
		if p["actor"] == null:
			if is_instance_valid(p["node"]):
				p["node"].queue_free()
			continue
		if p["cone"] != null and is_instance_valid(p["cone"]):
			p["cone"].queue_free()
		if is_instance_valid(p["actor"]):
			(p["actor"] as Actor).stop()
	patrols.clear()


# ------------------------------------------------------------------ queries for main / HUD
func ctx_text(c: Dictionary) -> String:
	var s: Dictionary = c["s"]
	var n: int = c["i"]
	if c["id"] == "d15" and s["k"] == "otc":
		n = 1 if otc_held.is_empty() else 2
	elif c["id"] == "d17" and n == 1:
		n = 2
	var vars := {}
	if s.has("ids"):
		vars["n"] = s["ids"].size() - _left(c).size()
	elif s["k"] == "posts":
		vars["n"] = post_held.size()
	var key := "%s_s%d" % [c["id"], n]
	var t := Game.t(key, vars) if Game.has_text(key) else Game.t(c["id"] + "_desc")
	if step_level(c) != level.lname:
		t = Game.t("wrong_floor", {"floor": Game.t("floor_" + step_level(c))}) + " " + t
	return t


func step_text() -> String:
	if Game.finished:
		return Game.t("free_play")
	for c in contexts():
		if not c["side"]:
			return ctx_text(c)
	return ""


func needed_innie() -> String:
	## who has to do the current main step ("" = anybody)
	for c in contexts():
		if c["side"]:
			break
		if step_level(c) != level.lname:
			return ""
		match c["s"]["k"]:
			"otc":
				if otc_held.has("otc_a"):
					return _free_innie(["dylan"]) if Game.active == "dylan" else ""
				return "dylan" if Game.active != "dylan" else ""
			"posts":
				return _free_innie(post_held.keys()) if post_held.has(Game.active) else ""
		return step_innie(c)
	return ""


func _free_innie(taken: Array) -> String:
	for id in Game.unlocked:
		if id not in taken:
			return id
	return ""


func travel_id() -> String:
	## the elevator to take when the main step is on another floor ("" = we are on the right one)
	for c in contexts():
		if not c["side"] and step_level(c) != level.lname:
			return UP.get(level.lname, "red_elevator")
	return ""


func ctx_goal(c: Dictionary) -> Dictionary:
	## what to act on for this context right now: {kind: "use"/"talk", id} or {}
	var s: Dictionary = c["s"]
	if step_level(c) != level.lname:
		return {} if c["side"] else {"kind": "use", "id": UP.get(level.lname, "red_elevator")}
	match s["k"]:
		"talk":
			if actors.has(s["who"]):
				return {"kind": "talk", "id": s["who"]}
		"dance":
			if actors.has("milchick"):
				return {"kind": "talk", "id": "milchick"}
		"use", "level":
			if level.interactables.has(s["id"]):
				return {"kind": "use", "id": s["id"]}
		"collect", "visit":
			var best := ""
			var bd := 1e9
			for i in _left(c):
				if level.interactables.has(i):
					var d: float = main.player().global_position.distance_to(level.interactables[i]["pos"])
					if d < bd:
						bd = d
						best = i
			if best != "":
				return {"kind": "use", "id": best}
		"otc":
			var id := "otc_b" if otc_held.has("otc_a") else "otc_a"
			if level.interactables.has(id):
				return {"kind": "use", "id": id}
		"posts":
			if not post_held.has(Game.active):
				return {"kind": "use", "id": s["posts"][Game.active]}
	return {}


func goal_pos(g: Dictionary) -> Variant:
	if g.is_empty():
		return null
	if g["kind"] == "talk":
		return (actors[g["id"]] as Actor).global_position
	return level.interactables[g["id"]]["pos"] if level.interactables.has(g["id"]) else null


func main_goal() -> Dictionary:
	if main.level == null or level == null:
		return {}
	for c in contexts():
		if not c["side"]:
			return ctx_goal(c)
	return {}


func target_pos() -> Variant:
	return goal_pos(main_goal())


func side_marks() -> Array:
	## gold markers on this floor: [{pos, offer}] for people / things with a request and for the running requests
	var out := []
	if level == null:
		return out
	for q in Quests.SIDE:
		if side_offered(q) and q.get("level", "severed") == level.lname:
			var g: String = q["giver"]
			if actors.has(g):
				out.append({"kind": "talk", "id": g, "pos": (actors[g] as Actor).global_position, "offer": true})
			elif level.interactables.has(g):
				out.append({"kind": "use", "id": g, "pos": level.interactables[g]["pos"], "offer": true})
	for c in contexts():
		if not c["side"]:
			continue
		var s: Dictionary = c["s"]
		if s.has("ids"):
			# a search: things show up only when you are near (the map shows them all)
			for i in _left(c):
				if step_level(c) == level.lname and level.interactables.has(i):
					var p: Vector3 = level.interactables[i]["pos"]
					out.append({"kind": "use", "id": i, "pos": p, "offer": false, "far": p.distance_to(main.player().global_position) > 12.0})
		else:
			var cg := ctx_goal(c)
			var gp = goal_pos(cg)
			if gp != null:
				out.append({"kind": cg["kind"], "id": cg["id"], "pos": gp, "offer": false})
	return out


func available(id: String) -> bool:
	## should this interactable show a prompt right now?
	if not level.interactables.has(id):
		return false
	if level.interactables[id]["kind"] == "pickup":
		return true
	if not find_ctx("use", id).is_empty() or not offer_of(id).is_empty():
		return true
	if Quests.FLAVOUR.has(id) or id == "term_" + Game.active:
		return true
	if id in ["red_elevator", "red_elevator_up", "stacks_up"]:
		return true
	return id == "waffle_table" and Game.finished


func label_for(id: String) -> String:
	var c := find_ctx("use", id)
	if not c.is_empty() and c["s"].has("label"):
		return Game.t(c["s"]["label"])
	if id == "red_elevator" and c.is_empty() and not Game.flag("open_red"):
		return Game.t("locked")
	if id == "elevator_main" and Game.finished:
		return Game.t("i_swap_shift")
	var lk: String = level.interactables.get(id, {}).get("label", "")
	return Game.t(lk) if lk != "" else ""


# ------------------------------------------------------------------ actions
func _refuse(who: String) -> void:
	main.hud.toast(Game.t("need_innie", {"name": Game.actor_name(who)}), UiKit.C_GOLD)
	Sfx.play("wrong", 0.5)


func _vars() -> Dictionary:
	return {"code": Game.code, "q": int(Game.quota)}


func _on_talk(npc: String) -> void:
	if not actors.has(npc):
		return
	var p: Actor = main.player()
	var c := find_ctx("talk", npc)
	if not c.is_empty() and not c.has("wrong"):
		_face_pair(p, npc)
		await _run_step(c)
		return
	if cur_step().get("k") == "dance" and npc == "milchick":
		await _start_mde()
		return
	var q := offer_of(npc)
	if not q.is_empty():
		_face_pair(p, npc)
		await _accept(q)
		return
	if c.has("wrong"):
		_refuse(c["wrong"])
		return
	_face_pair(p, npc)
	if Game.finished and npc == "milchick":
		await _start_mde()
		return
	var a: Actor = actors[npc]
	var bark := Game.lines("bark_%s_night" % a.id) if Game.shift == "night" else []
	if bark.is_empty():
		bark = Game.lines("bark_" + a.id)
	if bark.size() > 0:
		var l: Array = bark.pick_random()
		a.say(l[1], 3.0)
		Sfx.play("blip_lo" if a.id in ["milchick", "burt", "graner"] else "blip_hi", 0.5)
		if a.id == "goat":
			Sfx.play("bleat", 0.8, randf_range(1.0, 1.4))


func _face_pair(p: Actor, npc: String) -> void:
	var n: Actor = actors[npc]
	p.face(n.global_position)
	if not n.seated and not n.moving() and not (npc == "helly" and "helly" not in Game.unlocked):
		n.face(p.global_position)


func _on_use(id: String) -> void:
	var p: Actor = main.player()
	var it: Dictionary = level.interactables.get(id, {})
	if it.is_empty():
		return
	if it["kind"] == "pickup":
		await _pickup(id)
		return
	p.face(it.get("look", it["pos"]))
	var c := find_ctx("use", id)
	if not c.is_empty() and not c.has("wrong"):
		match c["s"]["k"]:
			"otc":
				await _otc(id, c)
			"posts":
				await _post(id, c)
			"visit":
				await _visit(id, c)
			_:
				await _run_step(c)
		return
	var q := offer_of(id)
	if not q.is_empty():
		await _accept(q)
		return
	if c.has("wrong"):
		_refuse(c["wrong"])
		return
	# free actions
	if id == "term_" + Game.active:
		await _sit_at(it, id)
		await main.minigame("mdr", {"file": randi() % Quests.FILES.size(), "free": true, "night": Game.shift == "night"})
		return
	if id in ["red_elevator", "red_elevator_up", "stacks_up"]:
		if not Game.flag("open_red") or (Game.shift == "night" and not Game.finished and Game.directive < Quests.index_of("v3")):
			await main.dialog("locked_red")
			return
		await ride("severed" if id != "red_elevator" else ("stacks" if Game.shift == "night" else "testing"))
		return
	if id == "waffle_table" and Game.finished:
		await main.dialog("d17_end")
		return
	if id == "elevator_main" and Game.finished:
		await main.dialog("elevator_free")
		await main.change_shift("day" if Game.shift == "night" else "night")
		Game.save_game()
		return
	if Quests.FLAVOUR.has(id):
		var key: String = Quests.FLAVOUR[id]
		if Game.shift == "night" and Game.has_lines(key + "_night"):
			key += "_night"
		await main.dialog(key, _vars())


func _sit_at(it: Dictionary, id: String) -> void:
	if it.get("seat", "") != "" and it.has("seat_pos"):
		var p: Actor = main.player()
		p.sit(it["seat_pos"], it["seat_yaw"], "sit_type" if id.contains("term") else "sit")
		await main.get_tree().create_timer(1.1).timeout


func _run_step(c: Dictionary) -> void:
	## a talk / use / level step, for the main directive and for requests alike
	var s: Dictionary = c["s"]
	var p: Actor = main.player()
	if s["k"] == "level":
		await ride(s["to"])
		await _complete_step(c)
		return
	if s["k"] == "use":
		var id: String = s["id"]
		if id == "keycard" and graner_awake:
			await _caught("d10_caught", Vector3(51.5, 0, 26.5))
			return
		if id == "otc_door":
			level.open_door("otc")
			Sfx.play("beep", 0.8)
		else:
			await _sit_at(level.interactables[id], id)
	if s.get("dlg", "") != "":
		await main.dialog(s["dlg"], _vars())
	if s.has("mg"):
		var ok: bool = await main.minigame(s["mg"], s.get("mg_args", {}))
		if not ok:
			p.stand_up()
			return
		if s["mg"] == "keypad":
			level.open_door("cryo")
	if s.has("give"):
		_give(s["give"])
		if s["give"] == "keycard":
			_hide_card()
	if s.has("take"):
		Game.take(s["take"])
	if s.has("send"):
		var a: Actor = actors.get(s["send"][0])
		if a:
			a.idle_anim = "idle"
			a.walk_to(_marker_near(s["send"][1]), false)
	await _complete_step(c)


func _give(item: String) -> void:
	Game.give(item)
	main.hud.toast(Game.t("item_got", {"item": Game.t("item_" + item)}), UiKit.C_GOLD)
	Sfx.play("pickup", 0.8)


func _visit(id: String, c: Dictionary) -> void:
	var s: Dictionary = c["s"]
	var key: String = s.get("dlg", "")
	if key != "":
		await main.dialog("%s_%s" % [key, id], _vars())
	Sfx.play("good", 0.7)
	main.fx_sparkle(level.interactables[id]["pos"] + Vector3(0, 1, 0))
	if s.has("toast"):
		main.hud.toast(Game.t(s["toast"]), UiKit.C_GOLD)
	Game.set_flag(_flag_of(c, id))
	await _after_part(c)


func _after_part(c: Dictionary) -> void:
	if _left(c).is_empty():
		await _complete_step(c)
	else:
		Game.save_game()
		main.refresh_hud()


func _pickup(id: String) -> void:
	var it: Dictionary = level.interactables[id]
	level.remove_interactable(id)
	Sfx.play("bleat" if it["asset"] == "goat" else "pickup", 0.9, 1.1)
	main.fx_sparkle(main.player().global_position + Vector3(0, 1, 0))
	if it["what"] == "page":
		Game.pages[id] = true
		main.hud.toast(Game.t("page_got", {"n": Game.pages.size(), "m": Quests.PAGES}), UiKit.C_GOLD)
		await main.play_lines([["", Game.t(id)]])
		if Game.pages.size() >= Quests.PAGES:
			await main.play_lines([["", Game.t("pages_all")]])
		Game.save_game()
		return
	Game.set_flag("got_" + id)
	main.hud.toast(Game.t("item_got", {"item": Game.t(it["label"])}), UiKit.C_GOLD)
	for c in contexts():
		if c["s"]["k"] == "collect" and id in c["s"]["ids"]:
			await _after_part(c)
			return


func _hold(it: Dictionary) -> void:
	var p: Actor = main.player()
	p.stop()
	p.global_position = it["stand"]
	p.face(it["pos"])
	p.busy = true
	p.idle_anim = "lever"
	p.play("lever")
	var lever := (it["node"] as Node3D).find_child("INT_lever", true, false) as Node3D
	if lever:
		create_tween().tween_property(lever, "rotation:x", 0.9, 0.4)
	Sfx.play("lever", 0.9)


func _release(ids: Array) -> void:
	for k in ids:
		var a: Actor = actors[k]
		a.busy = false
		a.idle_anim = "idle"
		a.play("idle")


func _otc(id: String, c: Dictionary) -> void:
	## Dylan takes the left switch, anybody else the right one, in any order
	if otc_held.has(id) or Game.active in otc_held.values():
		return
	if id == "otc_a" and Game.active != "dylan":
		_refuse("dylan")
		return
	if id == "otc_b" and Game.active == "dylan":
		main.hud.toast(Game.t("otc_not_dylan"), UiKit.C_GOLD)
		Sfx.play("wrong", 0.5)
		return
	otc_held[id] = Game.active
	_hold(level.interactables[id])
	if otc_held.size() == 1:
		main.hud.toast(Game.t("otc_hold" if id == "otc_a" else "otc_hold2"), UiKit.C_GOLD)
		main.refresh_hud()
		if id == "otc_a":
			await main.dialog("d15_dylan")
		return
	main.flash(Color(1, 0.2, 0.15), 0.8)
	Sfx.play("alarm", 1.0)
	_release(otc_held.values())
	otc_held.clear()
	await _complete_step(c)


func _post(id: String, c: Dictionary) -> void:
	## the four breakers: everybody holds their own
	var posts: Dictionary = c["s"]["posts"]
	if post_held.has(Game.active):
		return
	if posts[Game.active] != id:
		main.hud.toast(Game.t("post_wrong", {"name": Game.actor_name(posts.find_key(id))}), UiKit.C_GOLD)
		Sfx.play("wrong", 0.5)
		return
	post_held[Game.active] = id
	_hold(level.interactables[id])
	main.hud.toast(Game.t("posts_progress", {"n": post_held.size()}), UiKit.C_GOLD)
	main.refresh_hud()
	if post_held.size() < posts.size():
		return
	await main.get_tree().create_timer(0.6).timeout
	main.flash(Color(0.5, 1.0, 0.9), 1.6)
	Sfx.play("ding", 1.0, 0.8)
	Sfx.play("alarm", 0.5, 0.6)
	_release(post_held.keys())
	post_held.clear()
	await _complete_step(c)


func _caught(dlg: String, back: Vector3) -> void:
	if _caught_lock:
		return
	_caught_lock = true
	Sfx.play("caught", 1.0)
	main.hud.show_banner(Game.t("caught"), Game.t("caught_cam") if dlg == "cam_caught" else "", 1.0)
	main.flash(Color(0.8, 0.1, 0.1), 0.5)
	var p: Actor = main.player()
	p.stop()
	main.pending = {}
	await main.dialog(dlg)
	p.global_position = level.nearest_walkable(back)
	main.snap_camera()
	for id in patrols:
		patrols[id]["alert"] = 0.0
	_caught_lock = false


func ride(to: String) -> void:
	level.slide_elevator(UP.get(level.lname, "red_elevator"), true)
	Sfx.play("ding", 1.0)
	await main.get_tree().create_timer(0.6).timeout
	await main.change_level(to, "red_arrive")
	Game.save_game()


# ------------------------------------------------------------------ requests
func _accept(q: Dictionary) -> void:
	await main.dialog(q["id"] + "_offer", _vars())
	Game.side[q["id"]] = 0
	Sfx.play("chime", 0.8)
	main.hud.show_banner(Game.t("request_new"), Game.t(q["id"] + "_title"), 1.8)
	spawn_pickups()
	main.refresh_hud()
	Game.save_game()


func _complete_side(q: Dictionary) -> void:
	Game.side[q["id"]] = Game.SIDE_DONE
	Game.perks[q["perk"]] = true
	if q["id"] == "s_stars":
		main.fx_stars()
	await main.dialog(q["id"] + "_done", _vars())
	Sfx.play("directive", 1.0)
	main.hud.show_banner(Game.t("request_done"), Game.t(q["id"] + "_title"), 1.8)
	main.hud.toast(Game.t("perk", {"name": Game.t("perk_" + q["perk"])}), UiKit.C_GOLD)
	main.fx_confetti()
	main.refresh_hud()
	Game.save_game()


# ------------------------------------------------------------------ progression
func _complete_step(c: Dictionary) -> void:
	if c["side"]:
		Game.side[c["id"]] = c["i"] + 1
		if Game.side[c["id"]] >= c["q"]["steps"].size():
			await _complete_side(c["q"])
			return
		Sfx.play("step_done", 0.8)
		spawn_pickups()
		main.refresh_hud()
		Game.save_game()
		return
	Game.step += 1
	if Game.step >= c["q"]["steps"].size():
		await _complete_directive()
		return
	Sfx.play("step_done", 0.8)
	Game.save_game()
	if c["id"] == "d2" and Game.step == 1:
		_milchick_to_break_room()
	spawn_pickups()
	main.apply_light()
	main.refresh_hud()


func _milchick_to_break_room() -> void:
	var m: Actor = actors.get("milchick")
	var seat: Node3D = level.props_by_id.get("seat_break_m")
	if m == null or seat == null:
		return
	m.walk_to(level.nearest_walkable(seat.position + Vector3(0, 0, -0.7)), false)
	await m.arrived
	if did() == "d2" and Game.step == 1:
		_seat("milchick", "seat_break_m", "sit")


func _complete_directive() -> void:
	var d := dir()
	stop_patrols()
	Game.set_flag("sneaking", false)
	main.music_for_level()
	main.player().drop_item()
	if d.has("unlock"):
		Game.unlock(d["unlock"])
		if d["unlock"] == "helly" and actors.has("helly"):
			var h: Actor = actors["helly"]
			h.busy = false
			h.idle_anim = "idle"
			h.global_position = level.nearest_walkable(Vector3(18.5, 0, 34.5))
			h.play("idle")
	if d.has("take"):
		Game.take(d["take"])
	if d.has("give"):
		_give(d["give"])
	for lock in d.get("open_done", []):
		level.open_door(lock)
	var q: float = d.get("quota", 0)
	if q != 0:
		var before := Game.quota
		Game.add_quota(q if q < 100 else 100.0 - Game.quota)
		var diff := int(round(Game.quota - before))
		if diff > 0:
			main.hud.toast(Game.t("quota_up", {"n": diff}), UiKit.C_TEAL)
		elif diff < 0:
			main.hud.toast(Game.t("quota_down", {"n": -diff}), UiKit.C_RED)
	Sfx.play("directive", 1.0)
	main.hud.show_banner(Game.t("directive_done"), Game.t(d["id"] + "_title"), 2.0)
	main.fx_confetti()
	if d.get("done", "") != "":
		await main.get_tree().create_timer(1.2).timeout
		await main.dialog(d["done"], _vars())
	if d.has("after"):
		main.hud.toast(Game.t(d["after"]), UiKit.C_GOLD)
	Game.directive += 1
	Game.step = 0
	if Game.directive >= Quests.LIST.size():
		Game.finished = true
		Game.save_game()
		main.refresh_hud()
		await main.play_lines([["", "%s\n%s" % [Game.t("epilogue_title"), stats_text()]]])
		main.hud.show_banner(Game.t("done_title"), Game.t("done_desc"), 4.0)
		return
	Game.save_game()
	if d.has("after_level") and level.lname != d["after_level"]:
		await ride(d["after_level"])
	await begin_directive()


func stats_text() -> String:
	return Game.t("stats", {"r": Game.requests_done(), "rm": Quests.SIDE.size(), "p": Game.pages.size(), "pm": Quests.PAGES,
		"t": Game.time_text()})


func begin_directive(resumed: bool = false) -> void:
	## resumed: the world has just been built for this directive (Continue), no need to rearrange it
	var d := dir()
	if d.is_empty():
		return
	var was := acting
	acting = true
	if d.get("shift", "day") != Game.shift:
		if d["who"] != "":
			main.make_active(d["who"])
		await main.change_shift(d.get("shift", "day"), d.get("intro", ""))
	else:
		for lock in d.get("open", []):
			level.open_door(lock)
		if not resumed and (d.has("start") or d.has("stealth")):
			await main.cut(apply_world)
		else:
			spawn_pickups()
			main.apply_light()
	Game.save_game()
	main.refresh_hud()
	acting = was
	_announce(d)


func _announce(d: Dictionary) -> void:
	var di := Quests.index_of(d["id"])
	if di == 0 or Quests.LIST[di - 1]["act"] != d["act"]:
		main.hud.show_banner(Game.t("act%d" % d["act"]), "", 2.4)
		await main.get_tree().create_timer(2.6).timeout
		if did() != d["id"]:
			return
	main.hud.show_banner(Game.t("new_directive"), Game.t(d["id"] + "_title"), 2.2)
	Sfx.play("chime", 0.8)
	if not patrols.is_empty() and stealth_on():
		main.hud.toast(Game.t("stealth_on"), UiKit.C_RED)
	var who := needed_innie()
	if who != "" and who != Game.active and who in Game.unlocked:
		main.hud.toast(Game.t("switch_to", {"name": Game.actor_name(who)}), UiKit.C_GOLD)


# ------------------------------------------------------------------ the MDE party
func _start_mde() -> void:
	if mde_on:
		return
	var story_dance := not Game.finished
	_face_pair(main.player(), "milchick")
	if story_dance:
		await main.dialog("d17_milchick")
	mde_on = true
	var spots := [Vector3(26.3, 0, 16.7), Vector3(29.7, 0, 16.7), Vector3(25.0, 0, 18.2), Vector3(31.0, 0, 18.2)]
	var k := 0
	for id in Game.INNIES:
		if actors.has(id):
			_stand(id, spots[k], 0.0, "dance" if k % 2 == 0 else "dance2")
			k += 1
	var m: Actor = actors["milchick"]
	m.idle_anim = "dance2"
	m.play("dance2", 0.2, 0.8)
	main.party(true)
	var ok: bool = await main.minigame("dance", {})
	main.party(false)
	for id in Game.INNIES:
		if actors.has(id):
			(actors[id] as Actor).play("cheer")
	await main.get_tree().create_timer(1.0).timeout
	for id in Game.INNIES + ["milchick"]:
		if actors.has(id):
			(actors[id] as Actor).idle_anim = "idle"
			(actors[id] as Actor).play("idle")
	mde_on = false
	if ok and story_dance:
		await main.dialog("d17_done")
		level.open_door("waffle")
		for c in contexts():
			if not c["side"]:
				await _complete_step(c)
				return


# ------------------------------------------------------------------ per-frame: patrols, Graner, idle innies
func _process(delta: float) -> void:
	if main == null or main.level == null or level != main.level:
		return
	var p: Actor = main.player()
	_watch(p, delta)
	# Graner's naps
	if dir().get("start", "") == "graner_sleeps" and actors.has("graner") and level.lname == "severed" and not main.ui_busy():
		graner_t -= delta
		var g: Actor = actors["graner"]
		if graner_t <= 0.0:
			graner_awake = not graner_awake
			graner_t = randf_range(1.8, 2.8) if graner_awake else randf_range(4.0, 6.5)
			g.play("sit_type" if graner_awake else "sleep_sit", 0.3)
			g.say(Game.t("hey") if graner_awake else Game.t("zzz"), graner_t * 0.9, UiKit.C_RED if graner_awake else Color.WHITE)
			if graner_awake:
				Sfx.play("snort", 0.7)
		if graner_awake and p and p.global_position.distance_to(g.global_position) < 2.2 and p.moving():
			_caught("d10_caught", Vector3(51.5, 0, 26.5))
	_drift(delta)


func _watch(p: Actor, delta: float) -> void:
	var busy: bool = _caught_lock or main.ui_busy()
	if not busy:
		_cam_t += delta
	for key in patrols:
		var pt: Dictionary = patrols[key]
		var n: Node3D = pt["node"]
		if pt["actor"] != null:
			var a: Actor = pt["actor"]
			if not a.moving() and not busy:
				pt["i"] = (pt["i"] + 1) % pt["pts"].size()
				a.walk_route(PackedVector3Array([pt["pts"][pt["i"]]]), 1.5 if pt["sees"] else 1.1)
				if not pt["sees"] and randf() < 0.6:
					a.say(Game.t("zzz"), 2.5)
		else:
			n.rotation.y = pt["yaw"] + sin(_cam_t * 0.75 + pt["ph"]) * pt["sweep"]
		if not pt["sees"] or p == null or busy:
			continue
		var to := p.global_position - n.global_position
		to.y = 0
		var fwd := Vector3(sin(n.rotation.y), 0, cos(n.rotation.y))
		var seen: bool = to.length() < pt["range"] and to.length() > 0.1 and fwd.angle_to(to) < VISION \
			and level.line_clear(n.global_position, p.global_position, 0.0)
		if pt["actor"] != null and to.length() < 1.1:
			seen = true
		pt["alert"] = clampf(pt["alert"] + (delta * 2.2 if seen else -delta), 0.0, 1.0)
		((pt["cone"] as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("alert", pt["alert"])
		if seen and pt["alert"] > 0.2 and pt["actor"] != null and randf() < delta * 3.0:
			(pt["actor"] as Actor).say(Game.t("hey"), 0.6, UiKit.C_RED)
		if pt["alert"] >= 1.0:
			busy = true
			if pt["actor"] == null:
				_caught("cam_caught", level.marker_pos("red_arrive"))
			elif key == "night":
				_caught("v_caught", Vector3(28, 0, 17.0))
			else:
				_caught("d6_caught" if key == "milchick" else "d6_caught_g", level.marker_pos("npc_milchick") + Vector3(-1.5, 0, 0))


func _drift(delta: float) -> void:
	## innies left standing about go back to their desks after a while
	if level.lname != "severed" or mde_on or main.state != "play" or dir().get("start", "") in ["night_spread", "gather", "mde"] \
			or cur_step().get("k") in ["otc", "posts"]:
		return
	for id in Game.unlocked:
		if id == Game.active or not actors.has(id):
			continue
		var a: Actor = actors[id]
		if a.seated or a.busy or a.moving():
			idle_timers[id] = 0.0
			continue
		idle_timers[id] = idle_timers.get(id, 0.0) + delta
		if idle_timers[id] > 25.0:
			idle_timers[id] = 0.0
			var seat: Node3D = level.props_by_id.get("seat_" + id)
			if seat:
				a.walk_to(level.nearest_walkable(seat.position + Vector3(sin(seat.rotation.y), 0, cos(seat.rotation.y)) * 0.7), false)
				a.arrived.connect(func():
					if id != Game.active and not a.busy:
						_seat(id, "seat_" + id), CONNECT_ONE_SHOT)
