extends Node
## Autoload "Game": persistent state, save/load, settings, texts, command-line flags.

signal event(kind: String, id: String)
signal state_changed
signal lang_changed

const Quests := preload("res://scripts/quests.gd")
const TextsMore := preload("res://scripts/texts_more.gd")
const TextsStory := preload("res://scripts/texts_story.gd")
const SAVE_VERSION := 2
const SIDE_DONE := 99
const INNIES := ["mark", "helly", "dylan", "irving"]
const NAMES := {
	"mark": "Mark S.", "helly": "Helly R.", "dylan": "Dylan G.", "irving": "Irving B.",
	"milchick": "Mr. Milchick", "cobel": "Ms. Cobel", "burt": "Burt G.", "casey": "Ms. Casey",
	"graner": "Mr. Graner", "keeper": "Goat Keeper", "kier": "Kier Eagan", "goat": "Goat",
	"n_mark": "Tobias S.", "n_helly": "Odile R.", "n_dylan": "Rufus G.", "n_irving": "Casimir B.",
}
const NAMES_RU := {
	"mark": "Марк С.", "helly": "Хелли Р.", "dylan": "Дилан Дж.", "irving": "Ирвинг Б.",
	"milchick": "Мистер Милчик", "cobel": "Миссис Кобел", "burt": "Бёрт Г.", "casey": "Мисс Кейси",
	"graner": "Мистер Грейнер", "keeper": "Смотрительница", "kier": "Кир Иган", "goat": "Козлёнок",
	"n_mark": "Тобиас С.", "n_helly": "Одиль Р.", "n_dylan": "Руфус Дж.", "n_irving": "Казимир Б.",
}

var Texts = preload("res://scripts/texts.gd")
var _txt := {}                # "en"/"ru" -> merged UI texts
var _dlg := {}                # "en"/"ru" -> merged dialogues
var save_path := "user://save.json"

# --- state (saved)
var directive := 0            # index into Quests.LIST
var step := 0                 # step inside the directive
var quota := 0.0              # 0..100
var flags := {}               # misc booleans / values
var items := {}               # inventory id -> true
var unlocked := ["mark", "dylan", "irving"]
var active := "mark"
var level := "severed"
var finished := false
var code := ""                # the four digits engraved on Kier's spectacles
var play_time := 0.0
var shift := "day"            # day | night (the same four innies answer to other names at night)
var side := {}                # request id -> current step, SIDE_DONE when finished
var perks := {}               # perk id -> true
var pages := {}               # handbook page id -> true

# --- settings (saved)
var lang := "en"
var music_vol := 0.7
var sfx_vol := 0.8
var quality := "auto"         # auto | low | high

# --- runtime
var args := {}
var autotest := false
var clock := 0.0             # game time: unlike the system clock it keeps pace with --fixed-fps test runs
var is_mobile := false
var is_web := false
var playing := false          # the clock runs only while the floor is on screen


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	is_web = OS.has_feature("web")
	is_mobile = OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	_parse_args()
	_merge_texts()
	if args.has("savefile"):
		save_path = "user://%s.json" % str(args["savefile"])
	if args.has("mobile"):
		is_mobile = true
	var os_lang := OS.get_locale_language()
	lang = "ru" if os_lang in ["ru", "uk", "be", "kk"] else "en"
	if not args.has("fresh"):
		load_game()
	if args.has("lang"):
		lang = args["lang"]
	autotest = args.has("autotest")
	if code == "":
		_new_code()


func _process(delta: float) -> void:
	clock += delta
	if playing and not get_tree().paused:
		play_time += delta


func _parse_args() -> void:
	var a := OS.get_cmdline_user_args()
	if FileAccess.file_exists("user://cmdline.txt"):
		a = PackedStringArray(FileAccess.get_file_as_string("user://cmdline.txt").strip_edges().split(" ", false))
	var i := 0
	while i < a.size():
		var s: String = a[i]
		if s.begins_with("--"):
			var k := s.substr(2)
			if i + 1 < a.size() and not String(a[i + 1]).begins_with("--"):
				args[k] = a[i + 1]
				i += 1
			else:
				args[k] = true
		i += 1


# ------------------------------------------------------------------ texts
func _merge_texts() -> void:
	## texts.gd first, then the 3.0 files: a later file overrides the same key
	_txt = {"en": Texts.EN.duplicate(), "ru": Texts.RU.duplicate()}
	_dlg = {"en": Texts.DIALOG_EN.duplicate(), "ru": Texts.DIALOG_RU.duplicate()}
	_txt["en"].merge(TextsMore.EN, true)
	_txt["ru"].merge(TextsMore.RU, true)
	_dlg["en"].merge(TextsStory.EN, true)
	_dlg["ru"].merge(TextsStory.RU, true)


func t(key: String, vars: Dictionary = {}) -> String:
	var s: String = _txt["ru" if lang == "ru" else "en"].get(key, _txt["en"].get(key, key))
	for k in vars:
		s = s.replace("{" + str(k) + "}", str(vars[k]))
	return s


func has_text(key: String) -> bool:
	return _txt["en"].has(key)


func has_lines(key: String) -> bool:
	return _dlg["en"].has(key)


func lines(key: String) -> Array:
	## Dialogue -> [[speaker, text], ...]; a third element "flag=value" is checked by the dialogue box
	return _dlg["ru" if lang == "ru" else "en"].get(key, _dlg["en"].get(key, []))


func char_name(id: String) -> String:
	return (NAMES_RU if lang == "ru" else NAMES).get(id, id)


func self_id(innie: String) -> String:
	## the speaker id of an innie on the current shift: "mark" by day, "n_mark" at night
	return "n_" + innie if shift == "night" and innie in INNIES else innie


func actor_name(id: String) -> String:
	return char_name(self_id(id))


func set_lang(l: String) -> void:
	lang = l
	save_game()
	lang_changed.emit()


# ------------------------------------------------------------------ state helpers
func emit_event(kind: String, id: String = "") -> void:
	event.emit(kind, id)


func give(item: String) -> void:
	items[item] = true
	state_changed.emit()


func take(item: String) -> void:
	items.erase(item)
	state_changed.emit()


func has(item: String) -> bool:
	return items.get(item, false)


func flag(k: String, default = false):
	return flags.get(k, default)


func set_flag(k: String, v = true) -> void:
	flags[k] = v
	state_changed.emit()


func perk(k: String) -> bool:
	return perks.get(k, false)


func requests_done() -> int:
	var n := 0
	for k in side:
		if side[k] == SIDE_DONE:
			n += 1
	return n


func time_text() -> String:
	var m := int(play_time / 60.0)
	return "%d:%02d" % [m / 60, m % 60]


func add_quota(v: float) -> void:
	quota = clampf(quota + v, 0.0, 100.0)
	state_changed.emit()


func unlock(innie: String) -> void:
	if innie not in unlocked:
		unlocked.append(innie)
		state_changed.emit()


func _new_code() -> void:
	var r := RandomNumberGenerator.new()
	r.randomize()
	code = "%d%d%d%d" % [r.randi_range(1, 9), r.randi_range(0, 9), r.randi_range(0, 9), r.randi_range(0, 9)]


func _reset_story() -> void:
	directive = 0
	step = 0
	quota = 0.0
	flags = {}
	items = {}
	unlocked = ["mark", "dylan", "irving"]
	active = "mark"
	level = "severed"
	shift = "day"
	side = {}
	finished = false


func new_game() -> void:
	_reset_story()
	perks = {}
	pages = {}
	_new_code()
	play_time = 0.0
	save_game()


func simulate_to(idx: int, at_step: int = 0) -> void:
	## the state right before LIST[idx] step at_step, as if everything earlier had been played
	## (old saves are converted with it, and tests jump with it)
	_reset_story()
	for i in mini(idx + 1, Quests.LIST.size()):
		var d: Dictionary = Quests.LIST[i]
		var last: bool = i == idx
		if last and at_step == 0:
			break
		shift = d.get("shift", "day")
		for lock in d.get("open", []):
			flags["open_" + lock] = true
		var n: int = at_step if last else d["steps"].size()
		for k in n:
			var s: Dictionary = d["steps"][k]
			if s.has("give"):
				items[s["give"]] = true
			if s.has("take"):
				items.erase(s["take"])
			if s["k"] == "level":
				level = s["to"]
			if s.get("mg", "") == "keypad":
				flags["open_cryo"] = true
			if s.get("id", "") == "otc_door":
				flags["open_otc"] = true
			if s["k"] == "dance":
				flags["open_waffle"] = true
			for m in s.get("ids", []):
				flags[("got_" + m) if s["k"] == "collect" else ("v_%s_%s" % [d["id"], m])] = true
		if last:
			break
		if d.has("give"):
			items[d["give"]] = true
		if d.has("take"):
			items.erase(d["take"])
		if d.has("unlock") and d["unlock"] not in unlocked:
			unlocked.append(d["unlock"])
		for lock in d.get("open_done", []):
			flags["open_" + lock] = true
		var q: float = d.get("quota", 0)
		quota = 100.0 if q >= 100 else clampf(quota + q, 0.0, 100.0)
		level = d.get("after_level", level)
	directive = idx
	step = at_step
	if idx < Quests.LIST.size() and Quests.LIST[idx]["who"] in unlocked:
		active = Quests.LIST[idx]["who"]


func has_save() -> bool:
	return FileAccess.file_exists(save_path) and (directive > 0 or step > 0 or quota > 0.0)


func save_game() -> void:
	if (autotest or args.has("playtest")) and not args.has("savefile"):
		return
	var d := {
		"v": SAVE_VERSION, "directive": Quests.LIST[directive]["id"] if directive < Quests.LIST.size() else "end",
		"step": step, "quota": quota, "flags": flags, "items": items,
		"unlocked": unlocked, "active": active, "level": level, "finished": finished, "code": code,
		"play_time": play_time, "lang": lang, "music_vol": music_vol, "sfx_vol": sfx_vol, "quality": quality,
		"shift": shift, "side": side, "perks": perks, "pages": pages,
	}
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))


func load_game() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	music_vol = float(d.get("music_vol", music_vol))
	sfx_vol = float(d.get("sfx_vol", sfx_vol))
	quality = d.get("quality", quality)
	if d.has("lang"):
		lang = d["lang"]
	code = str(d.get("code", ""))
	play_time = float(d.get("play_time", 0.0))
	if int(d.get("v", 1)) < 2:
		_load_v1(d)
		return
	var di: String = str(d.get("directive", "d0"))
	directive = Quests.LIST.size() if di == "end" else maxi(Quests.index_of(di), 0)
	step = int(d.get("step", 0))
	quota = float(d.get("quota", 0.0))
	flags = d.get("flags", {})
	items = d.get("items", {})
	unlocked = Array(d.get("unlocked", unlocked))
	active = d.get("active", "mark")
	level = d.get("level", "severed")
	finished = d.get("finished", false)
	shift = d.get("shift", "day")
	perks = d.get("perks", {})
	pages = d.get("pages", {})
	side = {}
	for k in d.get("side", {}):
		if not Quests.side(k).is_empty():
			side[k] = int(d["side"][k])


func _load_v1(d: Dictionary) -> void:
	## 2.x saves counted 18 directives by number; their ids are still d0..d17
	if d.get("finished", false):
		simulate_to(Quests.LIST.size())
		flags["open_waffle"] = true
		finished = true
		return
	var i := Quests.index_of("d%d" % int(d.get("directive", 0)))
	if i < 0:
		return
	simulate_to(i, 0)
	if quota > 0.0 and d.get("active", "") in unlocked:
		active = d["active"]


func low_quality() -> bool:
	if quality == "low":
		return true
	if quality == "high":
		return false
	return is_web or is_mobile or RenderingServer.get_current_rendering_method() != "forward_plus"
