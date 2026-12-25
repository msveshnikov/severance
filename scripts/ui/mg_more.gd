extends RefCounted
## Minigames of the 3.0 story: mail sorting, circuits, four tones, records, CCTV, torn paper, names, a question.
## Same contract as mg_small.gd: inner classes extending Minigame, created with MgMore.make(kind, args).

const DEPTS := ["mdr", "od", "well", "mgmt"]
const DEPT_COL := [Color(0.45, 0.62, 0.95), Color(0.98, 0.85, 0.35), Color(0.55, 0.9, 0.55), Color(0.98, 0.42, 0.38)]


static func make(kind: String, args: Dictionary) -> Minigame:
	match kind:
		"mail":
			return Mail.new(args)
		"circuit":
			return Circuit.new(args)
		"tones":
			return Tones.new(args)
		"records":
			return Records.new(args)
		"cctv":
			return Cctv.new(args)
		"jigsaw":
			return Jigsaw.new(args)
		"match":
			return Match4.new(args)
		"quiz":
			return Quiz.new(args)
	return null


# =============================================================================== Mailroom
class Mail extends Minigame:
	var total := 16
	var letters := []         # {stamp, mark ("", "urgent", "return")}
	var cur := 0
	var errors := 0
	var rule_lbl: Label
	var letter: Control
	var slots := []
	var _x := 0.0
	var _phase := 0

	func _build() -> void:
		title_lbl.text = Game.t("ml_title")
		total = args.get("n", 16)
		var v := UiKit.column(body)
		v.add_child(UiKit.hint(Game.t("ml_hint"), 15))
		rule_lbl = UiKit.hint("", 19)
		rule_lbl.add_theme_color_override("font_color", UiKit.C_GOLD)
		rule_lbl.custom_minimum_size = Vector2(0, 84)
		rule_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		v.add_child(rule_lbl)
		letter = Control.new()
		letter.size_flags_vertical = Control.SIZE_EXPAND_FILL
		letter.draw.connect(_draw_letter)
		v.add_child(letter)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)
		for i in 4:
			var b := UiKit.crt_button(Game.t("ml_" + DEPTS[i]), 19, DEPT_COL[i])
			b.custom_minimum_size = Vector2(0, 92)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.pressed.connect(_drop.bind(i))
			var ic := Control.new()
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			UiKit.full(ic)
			ic.draw.connect(func(): UiKit.draw_symbol(ic, i, Vector2(ic.size.x / 2, 17), 9, DEPT_COL[i]))
			b.add_child(ic)
			h.add_child(b)
			slots.append(b)
		_fill()

	func _fill() -> void:
		letters.clear()
		cur = 0
		errors = 0
		_phase = -1
		var third := ceili(total / 3.0)
		var last := -1
		for i in total:
			var st := randi() % 4
			if st == last:
				st = (st + 1 + randi() % 3) % 4
			var mark := ""
			if i >= third and randf() < 0.45:
				mark = "urgent"
			if i >= third * 2 and randf() < 0.55:
				mark = "return"
				st = randi() % 3
			# the first letter under a new rule always shows it
			if i == third:
				mark = "urgent"
				st = randi() % 3
			elif i == third * 2:
				mark = "return"
				st = randi() % 3
			last = st
			letters.append({"stamp": st, "mark": mark})
		_update()

	func answer() -> int:
		var l: Dictionary = letters[cur]
		if l["mark"] == "urgent":
			return 3
		if l["mark"] == "return":
			return l["stamp"] + 1
		return l["stamp"]

	func _update() -> void:
		info_lbl.text = Game.t("ml_left", {"n": total - cur, "e": errors}) + "   "
		var third := ceili(total / 3.0)
		var ph := mini(cur / third, 2)
		if ph != _phase:
			_phase = ph
			var t := Game.t("ml_rule0")
			for k in range(1, ph + 1):
				t += "\n" + Game.t("ml_rule%d" % k)
			rule_lbl.text = t
			if ph > 0:
				Sfx.play("chime", 0.8)
		_x = 1.0
		letter.queue_redraw()

	func _drop(i: int) -> void:
		if finished or cur >= total:
			return
		if i == answer():
			Sfx.play("good", 0.6, randf_range(0.95, 1.1))
			cur += 1
			if cur >= total:
				letter.queue_redraw()
				finish(true)
				return
		else:
			errors += 1
			Sfx.play("wrong", 0.8)
			shake(slots[i])
			if errors >= 3:
				flash_info(Game.t("ml_fail"))
				_fill()
				return
		_update()

	func _tick(delta: float) -> void:
		if _x > 0.0:
			_x = maxf(0.0, _x - delta * 5.0)
			letter.queue_redraw()

	func _unhandled_input(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and not e.echo and e.keycode >= KEY_1 and e.keycode <= KEY_4:
			_drop(e.keycode - KEY_1)

	func _draw_letter() -> void:
		if cur >= total:
			return
		var l: Dictionary = letters[cur]
		var hh := minf(letter.size.y * 0.92, 190.0)
		var w := hh * 1.75
		var o := Vector2((letter.size.x - w) / 2 - _x * 260.0, (letter.size.y - hh) / 2)
		# the letters still waiting
		for k in range(mini(total - cur - 1, 4), 0, -1):
			letter.draw_rect(Rect2(o + Vector2(_x * 260.0 + k * 7, -k * 5), Vector2(w, hh)), Color(0.72, 0.7, 0.62).darkened(k * 0.12), true)
		letter.draw_rect(Rect2(o, Vector2(w, hh)), Color(0.93, 0.91, 0.84), true)
		letter.draw_line(o, o + Vector2(w / 2, hh * 0.45), Color(0.75, 0.72, 0.64), 2.0, true)
		letter.draw_line(o + Vector2(w, 0), o + Vector2(w / 2, hh * 0.45), Color(0.75, 0.72, 0.64), 2.0, true)
		var sc := o + Vector2(w - hh * 0.27, hh * 0.27)
		letter.draw_rect(Rect2(sc - Vector2.ONE * hh * 0.2, Vector2.ONE * hh * 0.4), Color(1, 1, 1), true)
		UiKit.draw_symbol(letter, l["stamp"], sc, hh * 0.13, DEPT_COL[l["stamp"]].darkened(0.12))
		for k in 3:
			letter.draw_line(o + Vector2(w * 0.12, hh * (0.6 + k * 0.11)), o + Vector2(w * (0.5 - k * 0.07), hh * (0.6 + k * 0.11)), Color(0.4, 0.42, 0.45), 2.0)
		if l["mark"] != "":
			var tx := Game.t("ml_" + String(l["mark"]))
			letter.draw_set_transform(o + Vector2(w * 0.42, hh * 0.86), -0.12)
			var fs := int(hh * 0.17)
			var tw := UiKit.MONO.get_string_size(tx, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			letter.draw_rect(Rect2(-8, -fs - 2, tw + 16, fs + 12), Color(0.8, 0.15, 0.12), false, 3.0)
			letter.draw_string(UiKit.MONO, Vector2(0, 0), tx, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.8, 0.15, 0.12))
			letter.draw_set_transform(Vector2.ZERO)

	func autosolve() -> void:
		_drop(answer())
		if not finished:
			_auto_t = 0.08


# =============================================================================== Fuse box / boiler / vending
class Circuit extends Minigame:
	## a spanning tree over the grid with every tile turned at random; every leaf is a lamp
	const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]   # N E S W = bits 1 2 4 8
	var w := 6
	var h := 4
	var tiles := []           # current connection bits
	var goal := []            # solved bits
	var lit := {}
	var src := 0
	var lamps := []
	var board: Control
	var idle := 0.0
	var _tt := 0.0
	var _spin := {}

	func _build() -> void:
		title_lbl.text = Game.t("ci_title")
		w = args.get("w", 6)
		h = args.get("h", 4)
		var v := UiKit.column(body)
		v.add_child(UiKit.hint(Game.t("ci_hint")))
		board = Control.new()
		board.size_flags_vertical = Control.SIZE_EXPAND_FILL
		board.draw.connect(_draw_board)
		board.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
				var i := tile_at(e.position)
				if i >= 0:
					turn(i, 1 if e.button_index == MOUSE_BUTTON_LEFT else 3))
		v.add_child(board)
		_generate()

	func _generate() -> void:
		goal = []
		goal.resize(w * h)
		goal.fill(0)
		src = (h / 2) * w
		var seen := {src: true}
		var open := [src]
		while seen.size() < w * h:
			# growing tree: mostly the newest cell (corridors), sometimes a random one (branches)
			var at: int = open[-1] if randf() < 0.65 else open.pick_random()
			var c := Vector2i(at % w, at / w)
			var ways := []
			for d in 4:
				var n: Vector2i = c + DIRS[d]
				if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and not seen.has(n.y * w + n.x):
					ways.append(d)
			if ways.is_empty() or _count(goal[at]) >= 3:
				open.erase(at)
				if open.is_empty():
					_generate()            # boxed in by the "at most three ways" rule: start over
					return
				continue
			var d: int = ways.pick_random()
			var nb: int = (c.y + DIRS[d].y) * w + c.x + DIRS[d].x
			goal[at] |= 1 << d
			goal[nb] |= 1 << ((d + 2) % 4)
			seen[nb] = true
			open.append(nb)
		lamps = []
		tiles = []
		for i in w * h:
			if _count(goal[i]) == 1 and i != src:
				lamps.append(i)
			tiles.append(_rot(goal[i], randi() % 4))
		_flood()
		if lit_lamps() == lamps.size():
			_generate()

	func _count(b: int) -> int:
		return (b & 1) + (b >> 1 & 1) + (b >> 2 & 1) + (b >> 3 & 1)

	func _rot(b: int, n: int) -> int:
		for k in n:
			b = ((b << 1) | (b >> 3)) & 15
		return b

	func turn(i: int, n: int = 1) -> void:
		if finished:
			return
		tiles[i] = _rot(tiles[i], n)
		_spin[i] = 1.0 if n == 1 else -1.0
		idle = 0.0 if tiles[i] == goal[i] else idle
		Sfx.play("tick", 0.6, randf_range(0.9, 1.2))
		var before := lit_lamps()
		_flood()
		if lit_lamps() > before:
			Sfx.play("good", 0.5)
		if lit_lamps() == lamps.size():
			finish(true)

	func _flood() -> void:
		lit = {src: true}
		var q := [src]
		while not q.is_empty():
			var at: int = q.pop_back()
			for d in 4:
				if tiles[at] & (1 << d) == 0:
					continue
				var c: Vector2i = Vector2i(at % w, at / w) + DIRS[d]
				if c.x < 0 or c.y < 0 or c.x >= w or c.y >= h:
					continue
				var nb: int = c.y * w + c.x
				if not lit.has(nb) and tiles[nb] & (1 << ((d + 2) % 4)):
					lit[nb] = true
					q.append(nb)
		info_lbl.text = Game.t("ci_lit", {"n": lit_lamps(), "m": lamps.size()}) + "   "

	func lit_lamps() -> int:
		var n := 0
		for i in lamps:
			if lit.has(i):
				n += 1
		return n

	func cell() -> float:
		return floorf(minf(board.size.x / (w + 1.0), board.size.y / h))

	func tile_rect(i: int) -> Rect2:
		var c: float = cell()
		var o := (board.size - Vector2(w, h) * c) / 2
		return Rect2(o + Vector2(i % w, i / w) * c, Vector2(c, c))

	func tile_at(p: Vector2) -> int:
		for i in w * h:
			if tile_rect(i).has_point(p):
				return i
		return -1

	func wrong_tile() -> int:
		for i in w * h:
			if tiles[i] != goal[i]:
				return i
		return -1

	func _tick(delta: float) -> void:
		_tt += delta
		idle += delta
		for i in _spin.keys():
			_spin[i] = move_toward(_spin[i], 0.0, delta * 7.0)
			if _spin[i] == 0.0:
				_spin.erase(i)
		board.queue_redraw()

	func _draw_board() -> void:
		var c: float = cell()
		var help := wrong_tile() if idle > (25.0 if Game.perk("lens") else 45.0) else -1
		var s0 := tile_rect(src)
		var hot := Color(1.0, 0.86, 0.4)
		board.draw_line(s0.position + Vector2(-c * 0.5, c / 2), s0.position + Vector2(0, c / 2), hot, c * 0.13)
		board.draw_circle(s0.position + Vector2(-c * 0.5, c / 2), c * 0.16, hot)
		for i in w * h:
			var r := tile_rect(i)
			var mid := r.get_center()
			var bg := Color(0.08, 0.2, 0.18) if (i % w + i / w) % 2 == 0 else Color(0.06, 0.16, 0.145)
			if i == help:
				bg = bg.lerp(UiKit.C_GOLD, 0.35 + 0.25 * sin(_tt * 6.0))
			board.draw_rect(r.grow(-1.5), bg, true)
			var on := lit.has(i)
			var col := hot if on else Color(0.35, 0.5, 0.47)
			board.draw_set_transform(mid, -PI / 2 * _spin.get(i, 0.0))
			for d in 4:
				if tiles[i] & (1 << d):
					board.draw_line(Vector2.ZERO, Vector2(DIRS[d]) * c * 0.5, col, c * 0.13)
			board.draw_circle(Vector2.ZERO, c * 0.065, col)
			board.draw_set_transform(Vector2.ZERO)
			if i in lamps:
				if on:
					board.draw_circle(mid, c * 0.3, Color(1, 0.9, 0.5, 0.22))
				board.draw_circle(mid, c * 0.19, Color(1.0, 0.95, 0.7) if on else Color(0.16, 0.28, 0.27))
				board.draw_arc(mid, c * 0.19, 0, TAU, 24, col, 2.5, true)
			elif i == src:
				board.draw_rect(Rect2(mid - Vector2.ONE * c * 0.13, Vector2.ONE * c * 0.26), hot, true)

	func autosolve() -> void:
		var i := wrong_tile()
		if i >= 0:
			turn(i)
		if not finished:
			_auto_t = 0.03


# =============================================================================== Four tones
class Tones extends Minigame:
	const PITCH := [0.75, 0.94, 1.12, 1.5]
	var rounds := 4
	var seq := []
	var round_i := 0
	var pos := 0
	var listening := true
	var pads := []
	var state_lbl: Label
	var glow := [0.0, 0.0, 0.0, 0.0]
	var _wait := 1.0
	var _play_i := 0

	func _build() -> void:
		title_lbl.text = Game.t("tn_title")
		rounds = args.get("rounds", 4)
		var v := UiKit.column(body, 14)
		v.add_child(UiKit.hint(Game.t("tn_hint")))
		state_lbl = UiKit.label("", 30, UiKit.C_TEAL, true, HORIZONTAL_ALIGNMENT_CENTER)
		v.add_child(state_lbl)
		var hb := HBoxContainer.new()
		hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		hb.add_theme_constant_override("separation", 16)
		v.add_child(hb)
		for i in 4:
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			for st in ["normal", "hover", "pressed", "focus"]:
				b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
			b.draw.connect(_draw_pad.bind(i, b))
			b.pressed.connect(_hit.bind(i))
			hb.add_child(b)
			pads.append(b)
		_next_round()

	func _next_round() -> void:
		if seq.is_empty():
			seq = [randi() % 4]
		var n := randi() % 4
		if seq.size() > 1 and seq[-1] == n and seq[-2] == n:
			n = (n + 1) % 4
		seq.append(n)
		_listen()

	func _listen() -> void:
		listening = true
		_play_i = 0
		pos = 0
		_wait = 0.9
		state_lbl.text = Game.t("tn_listen")
		info_lbl.text = Game.t("tn_round", {"n": round_i + 1, "m": rounds}) + "   "

	func _sound(i: int) -> void:
		glow[i] = 1.0
		Sfx.play("ding", 0.9, PITCH[i])

	func _hit(i: int) -> void:
		if listening or finished:
			return
		_sound(i)
		if seq[pos] != i:
			flash_info(Game.t("tn_wrong"))
			Sfx.play("wrong", 0.5)
			_listen()
			return
		pos += 1
		if pos >= seq.size():
			round_i += 1
			if round_i >= rounds:
				finish(true)
			else:
				_next_round()

	func _tick(delta: float) -> void:
		for i in 4:
			glow[i] = maxf(0.0, glow[i] - delta * 2.2)
			pads[i].queue_redraw()
		if not listening or finished:
			return
		_wait -= delta
		if _wait > 0.0:
			return
		if _play_i < seq.size():
			_sound(seq[_play_i])
			_play_i += 1
			_wait = 0.72 if Game.perk("calm") else 0.58
		else:
			listening = false
			state_lbl.text = Game.t("tn_repeat")

	func _unhandled_input(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and not e.echo:
			var i := [KEY_1, KEY_2, KEY_3, KEY_4].find(e.keycode)
			if i < 0:
				i = [KEY_D, KEY_F, KEY_J, KEY_K].find(e.keycode)
			if i >= 0:
				_hit(i)

	func _draw_pad(i: int, b: Button) -> void:
		var c := b.size / 2
		var r := minf(c.x, c.y) * 0.86
		var col: Color = DEPT_COL[i]
		b.draw_circle(c, r, col.darkened(0.72).lerp(col, glow[i] * 0.85))
		b.draw_arc(c, r, 0, TAU, 64, col, 4.0, true)
		b.draw_arc(c, r * (0.45 + 0.3 * (1.0 - glow[i])), 0, TAU, 48, Color(col, glow[i]), 3.0, true)
		UiKit.draw_symbol(b, i, c, r * 0.24, col.lightened(0.3 * glow[i]))

	func autosolve() -> void:
		if not listening:
			_hit(seq[pos])
		if not finished:
			_auto_t = 0.1


# =============================================================================== Records
class Records extends Minigame:
	const SETS := {
		"night": {"fields": {"chair": ["low", "mid", "high"], "hand": ["left", "right"], "drink": ["coffee", "tea", "cocoa", "water"],
				"habit": ["hums", "folds", "counts", "pencils"]},
			"targets": [["high", "left", "tea", "hums"], ["low", "right", "water", "folds"], ["mid", "right", "cocoa", "counts"],
				["high", "right", "coffee", "pencils"]]},
		"fridge": {"fields": {"lid": ["red", "blue", "white"], "shelf": ["top", "bottom"], "taste": ["plum", "pear", "plain", "honey"],
				"mark": ["star", "initial", "nothing", "tooth"]},
			"targets": [["white", "top", "pear", "initial"], ["red", "bottom", "plain", "tooth"], ["blue", "top", "honey", "star"]]},
		"ledger": {"fields": {"ink": ["black", "blue", "red"], "seal": ["round", "square"], "quarter": ["q1", "q2", "q3", "q4"],
				"total": ["plus", "minus", "zero", "blank"]},
			"targets": [["black", "round", "q4", "plus"], ["blue", "square", "q4", "minus"], ["red", "round", "q4", "zero"]]},
	}
	var set_id := "night"
	var fields := []
	var values := {}
	var round_i := 0
	var cards := []           # [[value per field], ...]
	var answer := 0
	var clues := []           # {f, v, not}
	var clue_box: VBoxContainer
	var grid: GridContainer
	var btns := []
	var clue_lbls := []

	func _build() -> void:
		title_lbl.text = Game.t("rc_title")
		set_id = args.get("set", "night")
		values = SETS[set_id]["fields"]
		fields = values.keys()
		var v := UiKit.column(body)
		v.add_child(UiKit.hint(Game.t("rc_hint")))
		var h := HBoxContainer.new()
		h.size_flags_vertical = Control.SIZE_EXPAND_FILL
		h.add_theme_constant_override("separation", 18)
		v.add_child(h)
		clue_box = VBoxContainer.new()
		clue_box.custom_minimum_size = Vector2(270, 0)
		clue_box.alignment = BoxContainer.ALIGNMENT_CENTER
		clue_box.add_theme_constant_override("separation", 16)
		h.add_child(clue_box)
		grid = GridContainer.new()
		grid.columns = 4
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		h.add_child(grid)
		_deal()

	func _breaks(card: Array, c: Dictionary) -> bool:
		return (card[c["f"]] == c["v"]) == c["not"]

	func _deal() -> void:
		var t: Array = SETS[set_id]["targets"][round_i]
		info_lbl.text = Game.t("rc_round", {"n": round_i + 1, "m": SETS[set_id]["targets"].size()}) + "   "
		# one field stays untold, the others are told as "is" or "is not": later files say "not" more often
		var order := range(fields.size())
		order.shuffle()
		clues = []
		for k in fields.size():
			var f: int = order[k]
			var vals: Array = values[fields[f]]
			if k == 0:
				clues.append({"f": f, "v": t[f], "not": false})
			elif k == 1 and round_i < 2:
				clues.append({"f": f, "v": t[f], "not": false})
			else:
				var others := vals.filter(func(x): return x != t[f])
				others.shuffle()
				for x in others.slice(0, mini(1 + int(vals.size() > 3), others.size())):
					clues.append({"f": f, "v": x, "not": true})
		# seven other cards, each breaking one or two clues only, so a glance is not enough
		cards = [t.duplicate()]
		var guard := 0
		while cards.size() < 8 and guard < 4000:
			guard += 1
			var c := []
			for f in fields.size():
				c.append(t[f] if randf() < 0.62 else values[fields[f]].pick_random())
			var bad := 0
			for q in clues:
				if _breaks(c, q):
					bad += 1
			if bad >= 1 and bad <= (3 if guard > 1500 else 2) and c not in cards:
				cards.append(c)
		cards.shuffle()
		answer = cards.find(t)
		for x in clue_box.get_children() + grid.get_children():
			x.queue_free()
		btns = []
		clue_lbls = []
		for q in clues:
			var tx: String = Game.t("rc_f_" + fields[q["f"]]) + ": " + (Game.t("rc_not") + " " if q["not"] else "") + Game.t("rc_v_" + q["v"])
			var l := UiKit.label("▸ " + tx, 21, UiKit.C_GOLD, true)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(260, 0)
			clue_box.add_child(l)
			clue_lbls.append(l)
		for i in cards.size():
			var tx := ""
			for f in fields.size():
				tx += Game.t("rc_f_" + fields[f]).to_upper() + "\n" + Game.t("rc_v_" + cards[i][f]) + ("\n" if f < fields.size() - 1 else "")
			var b := UiKit.crt_button(tx, 17)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_vertical = Control.SIZE_EXPAND_FILL
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.pressed.connect(_pick.bind(i))
			grid.add_child(b)
			btns.append(b)

	func _pick(i: int) -> void:
		if finished or btns[i].disabled:
			return
		if i != answer:
			Sfx.play("wrong", 0.8)
			flash_info(Game.t("rc_wrong"))
			btns[i].disabled = true
			btns[i].modulate = Color(1, 1, 1, 0.35)
			for k in clues.size():
				if _breaks(cards[i], clues[k]):
					var tw := create_tween()
					clue_lbls[k].modulate = UiKit.C_RED
					tw.tween_property(clue_lbls[k], "modulate", Color.WHITE, 1.4)
			return
		Sfx.play("good", 0.9)
		flash_info(Game.t("rc_%s_%d" % [set_id, round_i]), UiKit.C_TEAL)
		round_i += 1
		if round_i >= SETS[set_id]["targets"].size():
			finish(true)
		else:
			_deal()

	func autosolve() -> void:
		_pick(answer)
		if not finished:
			_auto_t = 0.4


# =============================================================================== CCTV archive
class Cctv extends Minigame:
	const KINDS := ["desk", "chair", "plant", "lamp", "frame", "person", "cup", "box"]
	var rounds := 5
	var found := 0
	var scenes := []          # per monitor: {slot: kind}
	var alt := {}             # the changed monitor's other scene
	var odd := 0
	var show_alt := false
	var _t2 := 0.0
	var _blank := 0.0
	var _round_t := 0.0
	var mons := []

	func _build() -> void:
		title_lbl.text = Game.t("cc_title")
		rounds = args.get("rounds", 5)
		var v := UiKit.column(body)
		v.add_child(UiKit.hint(Game.t("cc_hint")))
		var g := GridContainer.new()
		g.columns = 3
		g.size_flags_vertical = Control.SIZE_EXPAND_FILL
		g.add_theme_constant_override("h_separation", 12)
		g.add_theme_constant_override("v_separation", 12)
		v.add_child(g)
		for i in 6:
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_vertical = Control.SIZE_EXPAND_FILL
			b.clip_contents = true
			b.add_theme_stylebox_override("normal", UiKit.sb(Color(0.05, 0.14, 0.17), 6, 2, Color(0.3, 0.6, 0.6)))
			b.add_theme_stylebox_override("hover", UiKit.sb(Color(0.06, 0.17, 0.2), 6, 2, UiKit.C_TEAL))
			b.add_theme_stylebox_override("pressed", UiKit.sb(Color(0.08, 0.22, 0.24), 6, 2, UiKit.C_TEAL))
			b.draw.connect(_draw_mon.bind(i, b))
			b.pressed.connect(_pick.bind(i))
			g.add_child(b)
			mons.append(b)
		_deal()

	func _deal() -> void:
		scenes = []
		for i in 6:
			var s := {}
			var slots := range(8)
			slots.shuffle()
			for k in randi_range(4, 5):
				s[slots[k]] = KINDS.pick_random()
			scenes.append(s)
		odd = randi() % 6
		alt = scenes[odd].duplicate()
		var at = alt.keys().pick_random()
		var free := range(8).filter(func(x): return not alt.has(x))
		match randi() % 3:
			0:
				alt.erase(at)
			1:
				var k: String = alt[at]
				alt.erase(at)
				alt[free.pick_random()] = k
			_:
				alt[at] = KINDS[(KINDS.find(alt[at]) + randi_range(1, 7)) % 8]
		show_alt = false
		_t2 = 1.7
		_round_t = 0.0
		info_lbl.text = Game.t("cc_round", {"n": found, "m": rounds}) + "   "

	func _pick(i: int) -> void:
		if finished:
			return
		if i != odd:
			Sfx.play("wrong", 0.7)
			flash_info(Game.t("cc_wrong"))
			return
		Sfx.play("good", 0.9)
		found += 1
		if found >= rounds:
			info_lbl.text = Game.t("cc_round", {"n": found, "m": rounds}) + "   "
			finish(true)
		else:
			_deal()
			_blank = 0.5

	func _tick(delta: float) -> void:
		_round_t += delta
		if _blank > 0.0:
			_blank -= delta
		else:
			_t2 -= delta
			if _t2 <= 0.0:
				_t2 = 1.7
				_blank = 0.22
				show_alt = not show_alt
				Sfx.play("tick", 0.25, 0.7)
		for b in mons:
			b.queue_redraw()

	func _draw_mon(i: int, b: Button) -> void:
		var s := b.size
		var c := Color(0.55, 0.9, 0.95)
		if _blank > 0.0:
			for k in 30:
				var y := randf() * s.y
				b.draw_line(Vector2(4, y), Vector2(s.x - 4, y), Color(c, randf() * 0.25), 2.0)
			return
		b.draw_line(Vector2(4, s.y * 0.45), Vector2(s.x - 4, s.y * 0.45), Color(c, 0.4), 1.5)
		var sc: Dictionary = alt if show_alt and i == odd else scenes[i]
		for k in sc:
			var p := Vector2(s.x * (0.14 + 0.24 * (k % 4)), s.y * (0.56 if k < 4 else 0.9))
			_item(b, sc[k], p, s.y * (0.26 if k < 4 else 0.34), c)
		# after a long look the right monitor starts to flicker
		if i == odd and _round_t > (14.0 if Game.perk("lens") else 25.0):
			b.draw_rect(Rect2(Vector2(3, 3), s - Vector2(6, 6)), Color(UiKit.C_GOLD, 0.3 + 0.3 * sin(_round_t * 6.0)), false, 4.0)
		b.draw_string(UiKit.MONO, Vector2(10, 20), Game.t("cc_mon", {"n": i + 1}), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(c, 0.8))

	func _item(b: Button, kind: String, p: Vector2, u: float, c: Color) -> void:
		## little outline pictures standing on p, about u tall
		var f := Color(c, 0.22)
		match kind:
			"desk":
				b.draw_rect(Rect2(p + Vector2(-u * 0.6, -u * 0.55), Vector2(u * 1.2, u * 0.14)), c, true)
				b.draw_line(p + Vector2(-u * 0.5, -u * 0.5), p + Vector2(-u * 0.5, 0), c, 2.0)
				b.draw_line(p + Vector2(u * 0.5, -u * 0.5), p + Vector2(u * 0.5, 0), c, 2.0)
			"chair":
				b.draw_line(p + Vector2(-u * 0.2, -u * 0.9), p + Vector2(-u * 0.2, 0), c, 3.0)
				b.draw_line(p + Vector2(-u * 0.2, -u * 0.42), p + Vector2(u * 0.25, -u * 0.42), c, 3.0)
				b.draw_line(p + Vector2(u * 0.25, -u * 0.42), p + Vector2(u * 0.25, 0), c, 3.0)
			"plant":
				b.draw_rect(Rect2(p + Vector2(-u * 0.18, -u * 0.3), Vector2(u * 0.36, u * 0.3)), c, false, 2.0)
				for a in [-0.7, 0.0, 0.7]:
					b.draw_line(p + Vector2(0, -u * 0.3), p + Vector2(sin(a) * u * 0.6, -u * 0.3 - cos(a) * u * 0.65), c, 3.0)
			"lamp":
				b.draw_line(p, p + Vector2(0, -u * 0.75), c, 2.0)
				b.draw_colored_polygon(PackedVector2Array([p + Vector2(-u * 0.3, -u * 0.7), p + Vector2(u * 0.3, -u * 0.7), p + Vector2(u * 0.14, -u), p + Vector2(-u * 0.14, -u)]), c)
			"frame":
				b.draw_rect(Rect2(p + Vector2(-u * 0.45, -u * 1.05), Vector2(u * 0.9, u * 0.62)), f, true)
				b.draw_rect(Rect2(p + Vector2(-u * 0.45, -u * 1.05), Vector2(u * 0.9, u * 0.62)), c, false, 2.0)
			"person":
				b.draw_circle(p + Vector2(0, -u * 0.95), u * 0.17, c)
				b.draw_rect(Rect2(p + Vector2(-u * 0.2, -u * 0.76), Vector2(u * 0.4, u * 0.76)), c, true)
			"cup":
				b.draw_rect(Rect2(p + Vector2(-u * 0.17, -u * 0.34), Vector2(u * 0.34, u * 0.34)), c, true)
				b.draw_arc(p + Vector2(u * 0.19, -u * 0.17), u * 0.11, -PI / 2, PI / 2, 12, c, 2.0)
			"box":
				b.draw_rect(Rect2(p + Vector2(-u * 0.35, -u * 0.5), Vector2(u * 0.7, u * 0.5)), f, true)
				b.draw_rect(Rect2(p + Vector2(-u * 0.35, -u * 0.5), Vector2(u * 0.7, u * 0.5)), c, false, 2.0)
				b.draw_line(p + Vector2(0, -u * 0.5), p, c, 2.0)

	func autosolve() -> void:
		_pick(odd)
		if not finished:
			_auto_t = 0.3


# =============================================================================== Torn paper
class Jigsaw extends Minigame:
	var w := 4
	var h := 3
	var art := "map"
	var order := []           # order[place] = piece
	var sel := -1
	var board: Control
	var btns := []
	var size_px := Vector2(600, 400)

	func _build() -> void:
		title_lbl.text = Game.t("jg_title")
		w = args.get("w", 4)
		h = args.get("h", 3)
		art = args.get("art", "map")
		var v := UiKit.column(body)
		v.add_child(UiKit.hint(Game.t("jg_hint")))
		board = Control.new()
		board.size_flags_vertical = Control.SIZE_EXPAND_FILL
		board.resized.connect(_layout_tiles)
		v.add_child(board)
		order = range(w * h)
		while in_place() > 1:
			order.shuffle()
		for i in w * h:
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.clip_contents = true
			for st in ["normal", "hover", "pressed", "focus", "disabled"]:
				b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
			var a := Art.new()
			a.kind = art
			a.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(a)
			var fr := Control.new()
			fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			UiKit.full(fr)
			fr.draw.connect(_draw_frame.bind(i, fr))
			b.add_child(fr)
			b.pressed.connect(_pick.bind(i))
			board.add_child(b)
			btns.append(b)
		_layout_tiles.call_deferred()
		_info()

	func in_place() -> int:
		var n := 0
		for i in order.size():
			if order[i] == i:
				n += 1
		return n

	func _info() -> void:
		info_lbl.text = Game.t("jg_left", {"n": in_place(), "m": w * h}) + "   "

	func _layout_tiles() -> void:
		var asp := 1.5
		var ww := minf(board.size.x, board.size.y * asp)
		size_px = Vector2(ww, ww / asp)
		var o := (board.size - size_px) / 2
		var c := size_px / Vector2(w, h)
		for i in btns.size():
			var b: Button = btns[i]
			b.position = o + Vector2(i % w, i / w) * c
			b.size = c
			var pc: int = order[i]
			var a: Art = b.get_child(0)
			a.size = size_px
			a.position = -Vector2(pc % w, pc / w) * c
			a.queue_redraw()
			b.get_child(1).queue_redraw()

	func _draw_frame(i: int, c: Control) -> void:
		var r := Rect2(Vector2(1, 1), c.size - Vector2(2, 2))
		if i == sel:
			c.draw_rect(r.grow(-2), UiKit.C_GOLD, false, 5.0)
		elif order[i] != i:
			c.draw_rect(r, Color(0.05, 0.1, 0.1, 0.9), false, 3.0)

	func _pick(i: int) -> void:
		if finished or order[i] == i:
			return                         # a piece in its place stays there
		if sel < 0:
			sel = i
			Sfx.play("select", 0.6)
		elif sel == i:
			sel = -1
		else:
			var t: int = order[sel]
			order[sel] = order[i]
			order[i] = t
			var good: bool = order[i] == i or order[sel] == sel
			sel = -1
			Sfx.play("good" if good else "tick", 0.7)
			_info()
			if in_place() == w * h:
				finish(true)
		_layout_tiles()

	func autosolve() -> void:
		for i in order.size():
			if order[i] != i:
				sel = -1
				_pick(i)
				_pick(order.find(i))
				break
		if not finished:
			_auto_t = 0.08


class Art extends Control:
	## the picture that was torn: drawn once at full size, every tile shows its own part of it
	var kind := "map"
	var tex: Texture2D = preload("res://assets/ui/map_severed.png")   # a member: a texture loaded inside _draw() is freed at once and draws white

	func _draw() -> void:
		var s := size
		if s.y < 40.0:
			return
		match kind:
			"map":
				draw_rect(Rect2(Vector2.ZERO, s), Color(0.9, 0.86, 0.74), true)
				draw_texture_rect(tex, Rect2(s * 0.03, s * 0.94), false, Color(1, 0.97, 0.88))
				draw_arc(s * Vector2(0.92, 0.47), s.y * 0.07, 0, TAU, 32, Color(0.85, 0.15, 0.12), 5.0, true)
				draw_string(UiKit.FONT, s * Vector2(0.03, 0.97), "P. K.", HORIZONTAL_ALIGNMENT_LEFT, -1, int(s.y * 0.07), Color(0.85, 0.15, 0.12))
			"orchid":
				_orchid(s)
			"ledger":
				_ledger(s)

	func _petal(c: Vector2, ang: float, ln: float, wd: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for k in 21:
			var t := float(k) / 20.0
			pts.append(c + Vector2(t * ln, sin(t * PI) * wd).rotated(ang))
		for k in range(19, 0, -1):
			var t := float(k) / 20.0
			pts.append(c + Vector2(t * ln, -sin(t * PI) * wd).rotated(ang))
		draw_colored_polygon(pts, col)
		pts.append(pts[0])
		draw_polyline(pts, col.darkened(0.35), 2.0, true)
		draw_line(c, c + Vector2(ln * 0.8, 0).rotated(ang), col.darkened(0.2), 1.5, true)

	func _orchid(s: Vector2) -> void:
		for k in 12:
			draw_rect(Rect2(0, s.y * k / 12.0, s.x, s.y / 12.0 + 1), Color(0.93, 0.9, 0.8).lerp(Color(0.72, 0.84, 0.8), k / 11.0), true)
		var u := s.y
		# something on every piece: a sun, hills, rain and a border, so that no two pieces look the same
		draw_circle(Vector2(s.x * 0.88, u * 0.16), u * 0.11, Color(0.96, 0.72, 0.4))
		for k in 9:
			var a := k * TAU / 9.0
			draw_line(Vector2(s.x * 0.88, u * 0.16) + Vector2(cos(a), sin(a)) * u * 0.14, Vector2(s.x * 0.88, u * 0.16) + Vector2(cos(a), sin(a)) * u * 0.2, Color(0.96, 0.72, 0.4), 4.0, true)
		for hill in [[0.62, 0.06, 5.0, Color(0.55, 0.72, 0.74)], [0.76, 0.05, 8.0, Color(0.45, 0.64, 0.6)]]:
			var pts := PackedVector2Array([Vector2(0, u)])
			for k in 41:
				var t := k / 40.0
				pts.append(Vector2(s.x * t, u * (hill[0] + hill[1] * sin(t * hill[2]) - 0.1 * t)))
			pts.append(Vector2(s.x, u))
			draw_colored_polygon(pts, hill[3])
		for k in 7:
			var c := Vector2(s.x * (0.06 + 0.052 * k), u * (0.09 + 0.05 * (k % 3)))
			draw_arc(c, u * 0.022, PI, TAU, 10, Color(0.3, 0.36, 0.45), 3.0, true)
			draw_arc(c + Vector2(u * 0.044, 0), u * 0.022, PI, TAU, 10, Color(0.3, 0.36, 0.45), 3.0, true)
		draw_rect(Rect2(s.x * 0.012, u * 0.018, s.x * 0.976, u * 0.964), Color(0.55, 0.35, 0.3), false, 5.0)
		for k in 5:
			_petal(Vector2(s.x * 0.5, u * 0.98), -PI / 2 + (k - 2) * 0.55, u * (0.42 - absf(k - 2) * 0.03), u * 0.05, Color(0.3, 0.5, 0.32))
		var stem := PackedVector2Array()
		for k in 25:
			var t := k / 24.0
			stem.append(Vector2(s.x * (0.5 + 0.22 * sin(t * 2.2)), u * (0.96 - t * 0.78)))
		draw_polyline(stem, Color(0.33, 0.45, 0.25), 7.0, true)
		var fl := [[stem[22], 0.21, 0.2], [stem[15], 0.17, -0.5], [Vector2(s.x * 0.36, u * 0.36), 0.15, 0.9], [Vector2(s.x * 0.22, u * 0.62), 0.11, 0.3]]
		draw_line(stem[13], fl[2][0], Color(0.33, 0.45, 0.25), 5.0, true)
		draw_line(stem[8], fl[3][0], Color(0.33, 0.45, 0.25), 4.0, true)
		for f in fl:
			for k in 5:
				_petal(f[0], f[2] + k * TAU / 5.0, u * f[1], u * f[1] * 0.3, Color(0.93, 0.66, 0.8) if k % 2 == 0 else Color(0.97, 0.8, 0.88))
			draw_circle(f[0], u * f[1] * 0.2, Color(0.85, 0.3, 0.45))
			draw_circle(f[0], u * f[1] * 0.09, Color(1, 0.88, 0.4))
		draw_string(UiKit.FONT, Vector2(s.x * 0.8, u * 0.95), "B. G.", HORIZONTAL_ALIGNMENT_LEFT, -1, int(u * 0.06), Color(0.3, 0.3, 0.35))

	func _ledger(s: Vector2) -> void:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.93, 0.89, 0.77), true)
		var fs := int(s.y * 0.062)
		var rows := 11
		var rh := s.y / (rows + 1.6)
		var ink := Color(0.16, 0.2, 0.3)
		for k in 4:
			draw_line(Vector2(s.x * (0.1 + 0.28 * k), 0), Vector2(s.x * (0.1 + 0.28 * k), s.y), Color(0.8, 0.45, 0.4, 0.8), 2.0)
		var heads := ["Q", "+", "−", "="]
		for k in 4:
			draw_string(UiKit.MONO, Vector2(s.x * (0.03 if k == 0 else 0.1 + 0.28 * (k - 1) + 0.12), rh * 0.95), heads[k], HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs * 1.2), ink)
		for r in rows:
			var y := rh * (r + 2.0)
			draw_line(Vector2(0, y + rh * 0.22), Vector2(s.x, y + rh * 0.22), Color(0.4, 0.5, 0.65, 0.5), 1.5)
			var n := 10000 + (r * 7919 + 4243) % 89999
			draw_string(UiKit.MONO, Vector2(s.x * 0.03, y), str(r + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
			draw_string(UiKit.MONO, Vector2(s.x * 0.14, y), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
			draw_string(UiKit.MONO, Vector2(s.x * 0.42, y), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.15, 0.3, 0.65))
			draw_string(UiKit.MONO, Vector2(s.x * 0.8, y), "0", HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs * 1.15), Color(0.8, 0.12, 0.1))
		draw_arc(Vector2(s.x * 0.81, s.y * 0.5), s.y * 0.2, 0.2, TAU - 0.3, 40, Color(0.8, 0.12, 0.1, 0.7), 5.0, true)


# =============================================================================== Four names
class Match4 extends Minigame:
	var left := []            # night selves in the order shown
	var right := []
	var sel := ""
	var done_ids := {}
	var lb := {}
	var rb := {}

	func _build() -> void:
		title_lbl.text = Game.t("mt_title")
		var v := UiKit.column(body)
		v.add_child(UiKit.hint(Game.t("mt_hint")))
		var h := HBoxContainer.new()
		h.size_flags_vertical = Control.SIZE_EXPAND_FILL
		h.add_theme_constant_override("separation", 30)
		v.add_child(h)
		left = Game.INNIES.duplicate()
		right = Game.INNIES.duplicate()
		left.shuffle()
		while left == right or _same_rows() > 1:
			right.shuffle()
		for sidev in [left, right]:
			var c := VBoxContainer.new()
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.add_theme_constant_override("separation", 10)
			h.add_child(c)
			for id in sidev:
				var night: bool = sidev == left
				var b := UiKit.crt_button("%s\n%s" % [Game.char_name(("n_" if night else "") + id).to_upper(), Game.t(("mt_n_" if night else "mt_") + id)], 17,
					Color(0.6, 0.75, 1.0) if night else UiKit.C_TEAL)
				b.size_flags_vertical = Control.SIZE_EXPAND_FILL
				b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				b.pressed.connect((_pick_night if night else _pick_day).bind(id))
				c.add_child(b)
				(lb if night else rb)[id] = b

	func _same_rows() -> int:
		var n := 0
		for i in 4:
			if left[i] == right[i]:
				n += 1
		return n

	func _pick_night(id: String) -> void:
		if done_ids.has(id) or finished:
			return
		sel = id
		for k in lb:
			lb[k].modulate = Color(1, 0.9, 0.5) if k == id else (Color(1, 1, 1, 0.35) if done_ids.has(k) else Color.WHITE)

	func _pick_day(id: String) -> void:
		if done_ids.has(id) or finished:
			return
		if sel == "":
			shake(rb[id])
			return
		if sel != id:
			Sfx.play("wrong", 0.8)
			flash_info(Game.t("mt_wrong"))
			shake(rb[id])
			return
		done_ids[id] = true
		sel = ""
		Sfx.play("good", 0.9)
		lb[id].modulate = Color(1, 1, 1, 0.35)
		rb[id].modulate = Color(1, 1, 1, 0.35)
		if done_ids.size() == 4:
			finish(true)

	func autosolve() -> void:
		for id in left:
			if not done_ids.has(id):
				_pick_night(id)
				_pick_day(id)
				break
		if not finished:
			_auto_t = 0.3


# =============================================================================== A question
class Quiz extends Minigame:
	var ok := 0
	var q := ""
	var btns := []
	var say_lbl: Label

	func _init(a: Dictionary = {}) -> void:
		super(a)
		window_size = Vector2(760, 560)

	func _build() -> void:
		title_lbl.text = Game.t("qz_title")
		q = args.get("q", "mint")
		ok = args.get("ok", 0)
		var v := UiKit.column(body, 12)
		v.add_child(UiKit.hint(Game.t("q_" + q), 28))
		say_lbl = UiKit.hint(" ", 19)
		say_lbl.add_theme_color_override("font_color", UiKit.C_GOLD)
		say_lbl.custom_minimum_size = Vector2(0, 60)
		v.add_child(say_lbl)
		for i in args.get("n", 4):
			var b := UiKit.crt_button(Game.t("q_%s_%d" % [q, i]), 24)
			b.size_flags_vertical = Control.SIZE_EXPAND_FILL
			b.pressed.connect(_pick.bind(i))
			v.add_child(b)
			btns.append(b)

	func _pick(i: int) -> void:
		if finished:
			return
		if i == ok:
			finish(true)
			return
		Sfx.play("wrong", 0.8)
		btns[i].disabled = true
		btns[i].modulate = Color(1, 1, 1, 0.35)
		say_lbl.text = Game.t("q_%s_w%d" % [q, i])

	func autosolve() -> void:
		_pick(ok)
