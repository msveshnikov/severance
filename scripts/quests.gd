extends RefCounted
## The story: 36 directives in 6 acts (LIST) and the optional requests (SIDE). Pure data, run by story.gd.
##
## Step kinds:
##   talk    who=<actor>            tap the actor with the right innie -> dialogue `dlg` -> done
##   use     id=<interactable>      use it -> optional dialogue `dlg`, minigame `mg` (+mg_args), item `give`/`take`
##   collect ids=[...]              pick up every marked item; item=<text key of the item>, asset=<prop>
##   visit   ids=[...]              use every listed object once, any order -> dialogue "<dlg>_<id>" (or `dlg`)
##   level   id=<interactable> to=<level>   ride an elevator
##   otc                            both OTC switches held at once
##   posts   posts={innie: id}      every innie stands at their own breaker
##   dance                          the MDE party
## Any step may carry: by (innie for this step, overrides who), level (floor it happens on), label, dlg.
##
## Directive keys: id (text key prefix: <id>_title/_desc/_s<n>), who (required innie, "" = any), act, steps,
## level (default "severed"), shift ("day"/"night"), start (setup tag), stealth {level: [patrols]}, open [locks],
## quota (+% on completion, may be negative), unlock (innie), done (dialogue after completion), take (item removed at
## the end), after (toast), after_level (ride there at the end), intro (narration when the shift changes).

const LIST := [
	# ---------------------------------------------------------------- ACT I · the severed floor
	{"id": "d0", "who": "mark", "act": 1, "steps": [{"k": "talk", "who": "helly", "dlg": "d0_helly"}], "unlock": "helly"},
	{"id": "d1", "who": "mark", "act": 1, "steps": [{"k": "use", "id": "term_mark", "mg": "mdr", "mg_args": {"file": 0}}],
		"quota": 6, "done": "d1_done"},
	{"id": "d2", "who": "helly", "act": 1, "start": "npcs", "steps": [
		{"k": "talk", "who": "milchick", "dlg": "d2_milchick"},
		{"k": "use", "id": "seat_break", "mg": "compunction"}], "quota": 3, "done": "d2_done"},
	{"id": "a1", "who": "helly", "act": 1, "start": "npcs", "open": ["mail"], "steps": [
		{"k": "talk", "who": "milchick", "dlg": "a1_milchick"},
		{"k": "use", "id": "mail_slots", "mg": "mail", "mg_args": {"n": 16}},
		{"k": "use", "id": "mail_desk", "dlg": "a1_envelope", "give": "envelope"}], "quota": 3, "done": "a1_done"},
	{"id": "d3", "who": "irving", "act": 1, "start": "npcs", "open": ["od"], "steps": [
		{"k": "talk", "who": "burt", "dlg": "d3_burt"},
		{"k": "use", "id": "burt_desk", "give": "gift", "label": "i_gift"},
		{"k": "use", "id": "term_irving", "label": "i_place_gift", "take": "gift"}], "quota": 3, "done": "d3_done",
		"after": "gift_placed"},
	{"id": "d4", "who": "dylan", "act": 1, "steps": [{"k": "use", "id": "term_dylan", "mg": "mdr", "mg_args": {"file": 1, "time": 120}}],
		"quota": 6, "done": "d4_done", "give": "trap"},
	# ---------------------------------------------------------------- ACT II · the book, the map
	{"id": "d5", "who": "mark", "act": 2, "steps": [{"k": "use", "id": "stall", "dlg": "d5_book", "give": "book"}], "quota": 1},
	{"id": "d6", "who": "helly", "act": 2, "start": "npcs", "stealth": {"severed": ["milchick", "graner"]},
		"steps": [{"k": "talk", "who": "burt", "dlg": ""}], "quota": 4, "done": "d6_done", "take": "book"},
	{"id": "d7", "who": "dylan", "act": 2, "start": "npcs", "steps": [
		{"k": "collect", "ids": ["map1", "map2", "map3", "map4"], "item": "item_map", "asset": "map_piece", "mk": "map_piece"},
		{"k": "use", "id": "mdr_cabinet", "label": "i_cabinet", "mg": "jigsaw", "mg_args": {"art": "map", "w": 4, "h": 3}}],
		"quota": 4, "done": "d7_done"},
	{"id": "d8", "who": "irving", "act": 2, "steps": [
		{"k": "talk", "who": "casey", "dlg": "d8_casey"},
		{"k": "use", "id": "seat_wellness", "mg": "wellness"}], "quota": 4, "done": "d8_done"},
	{"id": "d9", "who": "mark", "act": 2, "steps": [
		{"k": "use", "id": "kier_wax", "dlg": "d9_kier"},
		{"k": "use", "id": "display_case", "dlg": "d9_case"}], "quota": 3},
	{"id": "a2", "who": "dylan", "act": 2, "start": "outage", "steps": [
		{"k": "use", "id": "fuse_box", "mg": "circuit", "mg_args": {"w": 6, "h": 4}},
		{"k": "talk", "who": "graner", "dlg": "a2_graner"}], "quota": 3, "done": "a2_done"},
	# ---------------------------------------------------------------- ACT III · the other shift
	{"id": "n1", "who": "irving", "act": 3, "start": "gather", "steps": [
		{"k": "visit", "ids": ["term_irving", "term_mark", "term_dylan", "term_helly"], "dlg": "n1", "label": "i_look"}],
		"quota": 2, "done": "n1_done"},
	{"id": "n2", "who": "helly", "act": 3, "steps": [
		{"k": "use", "id": "stall", "dlg": "n2_letter", "label": "i_read"},
		{"k": "use", "id": "mail_desk", "dlg": "n2_reply", "label": "i_write"},
		{"k": "use", "id": "mail_slots", "label": "i_post", "take": "envelope"}], "quota": 2, "done": "n2_done"},
	{"id": "n3", "who": "mark", "act": 3, "start": "npcs", "steps": [
		{"k": "talk", "who": "graner", "by": "dylan", "dlg": "n3_graner", "send": ["graner", "vending_spot"]},
		{"k": "use", "id": "cctv", "mg": "cctv", "mg_args": {"rounds": 5}}], "quota": 2, "done": "n3_done"},
	{"id": "n4", "who": "irving", "act": 3, "start": "npcs", "open": ["records"], "steps": [
		{"k": "use", "id": "records_term", "mg": "records", "mg_args": {"set": "night"}}], "quota": 3, "done": "n4_done"},
	{"id": "n5", "who": "helly", "act": 3, "steps": [
		{"k": "use", "id": "mail_slots", "dlg": "n5_letter", "label": "i_check_mail"},
		{"k": "use", "id": "fountain", "mg": "tones", "mg_args": {"rounds": 5}, "label": "i_knock"}], "quota": 2, "done": "n5_done"},
	{"id": "n6", "who": "mark", "act": 3, "steps": [
		{"k": "use", "id": "mdr_board", "mg": "match", "label": "i_match"}], "quota": 2, "done": "n6_done"},
	# ---------------------------------------------------------------- ACT IV · down the red elevator
	{"id": "d10", "who": "dylan", "act": 4, "start": "graner_sleeps", "steps": [{"k": "use", "id": "keycard", "give": "keycard"}],
		"quota": 3, "done": "d10_done"},
	{"id": "d11", "who": "dylan", "act": 4, "steps": [{"k": "use", "id": "printer", "mg": "printer"}], "quota": 3, "done": "d11_done"},
	{"id": "d12", "who": "", "act": 4, "open": ["red"], "steps": [{"k": "level", "id": "red_elevator", "to": "testing"}],
		"quota": 2, "done": "d12_arrive"},
	{"id": "d13", "who": "helly", "act": 4, "level": "testing", "steps": [
		{"k": "talk", "who": "keeper", "dlg": "d13_keeper"},
		{"k": "use", "id": "milk", "give": "milk"},
		{"k": "use", "id": "trough", "mg": "goats", "label": "i_feed"}], "quota": 4, "done": "d13_done", "take": "milk"},
	{"id": "d14", "who": "irving", "act": 4, "level": "testing", "steps": [
		{"k": "use", "id": "cryo_keypad", "mg": "keypad"},
		{"k": "use", "id": "cryo_pod", "dlg": "d14_pod"}], "quota": 4},
	{"id": "d15", "who": "dylan", "act": 4, "level": "testing", "steps": [
		{"k": "use", "id": "otc_door", "label": "i_otc_door"},
		{"k": "otc"}], "quota": 4, "done": "d15_done", "after_level": "severed"},
	# ---------------------------------------------------------------- ACT V · the night shift (the same four bodies)
	{"id": "v1", "who": "irving", "act": 5, "shift": "night", "intro": "v1_intro", "start": "night_spread", "steps": [
		{"k": "talk", "who": "mark", "dlg": "v1_mark"},
		{"k": "talk", "who": "helly", "dlg": "v1_helly"},
		{"k": "talk", "who": "dylan", "dlg": "v1_dylan"}], "done": "v1_done"},
	{"id": "v2", "who": "mark", "act": 5, "shift": "night", "start": "npcs", "steps": [
		{"k": "use", "id": "term_mark", "mg": "mdr", "mg_args": {"file": 5, "night": true}}], "quota": -31, "done": "v2_done"},
	{"id": "v3", "who": "dylan", "act": 5, "shift": "night", "stealth": {"stacks": ["cam1", "cam2", "cam3"]}, "steps": [
		{"k": "level", "id": "red_elevator", "to": "stacks", "level": "severed"},
		{"k": "collect", "ids": ["ledger1", "ledger2", "ledger3", "ledger4"], "item": "item_ledger_page", "asset": "book",
			"mk": "ledger", "level": "stacks"}], "done": "v3_done"},
	{"id": "v4", "who": "dylan", "act": 5, "shift": "night", "level": "stacks", "stealth": {"stacks": ["cam1", "cam2", "cam3"]}, "steps": [
		{"k": "use", "id": "boiler", "mg": "circuit", "mg_args": {"w": 7, "h": 5}}], "done": "v4_done", "open_done": ["vault"]},
	{"id": "v5", "who": "irving", "act": 5, "shift": "night", "level": "stacks", "steps": [
		{"k": "use", "id": "vault_term", "mg": "records", "mg_args": {"set": "ledger"}, "give": "ledger"}],
		"done": "v5_done", "after_level": "severed"},
	{"id": "v6", "who": "helly", "act": 5, "shift": "night", "start": "npcs", "stealth": {"severed": ["night"]}, "steps": [
		{"k": "visit", "ids": ["fountain", "pl_lobby", "mail_slots", "chime"], "dlg": "", "label": "i_hide", "toast": "hid_page"}],
		"done": "v6_done", "take": "ledger"},
	{"id": "v7", "who": "mark", "act": 5, "shift": "night", "start": "npcs", "steps": [
		{"k": "use", "id": "clock", "mg": "tones", "mg_args": {"rounds": 6}, "label": "i_clock"}], "done": "v7_done"},
	# ---------------------------------------------------------------- ACT VI · nothing adds up
	{"id": "f1", "who": "mark", "act": 6, "intro": "f1_intro", "start": "npcs", "steps": [
		{"k": "visit", "ids": ["fountain", "pl_lobby", "mail_slots", "chime"], "dlg": "f1", "label": "i_search"}],
		"done": "f1_done", "give": "ledger"},
	{"id": "f2", "who": "irving", "act": 6, "steps": [
		{"k": "use", "id": "records_term", "mg": "jigsaw", "mg_args": {"art": "ledger", "w": 4, "h": 4}},
		{"k": "talk", "who": "burt", "dlg": "f2_burt"}], "done": "f2_done"},
	{"id": "f3", "who": "", "act": 6, "steps": [
		{"k": "posts", "posts": {"mark": "br_perp", "helly": "br_mail", "dylan": "br_kitchen", "irving": "br_lobby"}}],
		"done": "f3_done"},
	{"id": "d16", "who": "mark", "act": 6, "start": "npcs", "steps": [
		{"k": "use", "id": "term_mark", "mg": "mdr", "mg_args": {"file": 2, "final": true}}], "quota": 100, "done": "d16_done"},
	{"id": "d17", "who": "", "act": 6, "start": "mde", "steps": [
		{"k": "dance"},
		{"k": "use", "id": "waffle_table", "dlg": "d17_end"}], "done": "epilogue"},
]

## Optional requests. giver = an actor or an interactable; after = directive id that must be finished first;
## offer/done = dialogues; perk = reward (see PERKS). They can be done in any order, by any innie.
const SIDE := [
	{"id": "s_audit", "giver": "milchick", "after": "d3", "steps": [
		{"k": "visit", "ids": ["p_young", "p_massacre", "p_barbarity", "p_landscape", "p_tempers"], "dlg": "s_audit", "label": "i_enjoy"},
		{"k": "talk", "who": "milchick", "dlg": "s_audit_end"}], "perk": "badge"},
	{"id": "s_orchid", "giver": "burt", "after": "d4", "steps": [
		{"k": "visit", "ids": ["pl_mdr", "pl_cobel", "pl_lobby", "pl_hall"], "dlg": "s_orchid", "label": "i_water"},
		{"k": "talk", "who": "burt", "dlg": "s_orchid_end"}], "perk": "slippers"},
	{"id": "s_mint", "giver": "cobel", "after": "d5", "steps": [
		{"k": "talk", "who": "casey", "dlg": "s_mint_casey"},
		{"k": "talk", "who": "graner", "dlg": "s_mint_graner"},
		{"k": "talk", "who": "burt", "dlg": "s_mint_burt"},
		{"k": "talk", "who": "cobel", "dlg": "s_mint_cobel", "mg": "quiz", "mg_args": {"q": "mint", "ok": 1, "n": 4}}], "perk": "mints"},
	{"id": "s_chime", "giver": "casey", "after": "d8", "steps": [
		{"k": "use", "id": "chime", "mg": "tones", "mg_args": {"rounds": 4}, "label": "i_tune"},
		{"k": "talk", "who": "casey", "dlg": "s_chime_end"}], "perk": "calm"},
	{"id": "s_vend", "giver": "vending", "after": "a2", "steps": [
		{"k": "use", "id": "vending", "mg": "circuit", "mg_args": {"w": 5, "h": 4}, "label": "i_repair"}],
		"perk": "snack"},
	{"id": "s_frame", "giver": "burt", "after": "a2", "steps": [
		{"k": "use", "id": "burt_table", "mg": "jigsaw", "mg_args": {"art": "orchid", "w": 4, "h": 4}, "label": "i_restore"},
		{"k": "talk", "who": "burt", "dlg": "s_frame_end"}], "perk": "lens"},
	{"id": "s_fridge", "giver": "fridge", "after": "n1", "steps": [
		{"k": "use", "id": "fridge", "mg": "records", "mg_args": {"set": "fridge"}, "label": "i_fridge"}], "perk": "yoghurt"},
	{"id": "s_lost", "giver": "graner", "after": "n3", "steps": [
		{"k": "collect", "ids": ["lost1", "lost2", "lost3", "lost4", "lost5"], "item": "item_lost", "asset": "keycard_box", "mk": "lost"},
		{"k": "use", "id": "lockers", "label": "i_lockers"},
		{"k": "talk", "who": "graner", "dlg": "s_lost_end"}], "perk": "blind_eye"},
	{"id": "s_kids", "giver": "keeper", "after": "d13", "level": "testing", "steps": [
		{"k": "collect", "ids": ["kid1", "kid2", "kid3"], "item": "item_kid", "asset": "goat", "mk": "kid"},
		{"k": "talk", "who": "keeper", "dlg": "s_kids_end"}], "perk": "bell"},
	{"id": "s_birds", "giver": "mail_desk", "after": "v1", "shift": "night", "steps": [
		{"k": "collect", "ids": ["bird1", "bird2", "bird3", "bird4", "bird5", "bird6"], "item": "item_bird", "asset": "map_piece", "mk": "bird"},
		{"k": "use", "id": "mail_desk", "label": "i_birds"}], "perk": "bird"},
	{"id": "s_stars", "giver": "cobel_shelf", "after": "v1", "shift": "night", "steps": [
		{"k": "use", "id": "coffee", "dlg": "s_stars_tin", "label": "i_tin"},
		{"k": "use", "id": "burt_table", "dlg": "s_stars_holes", "label": "i_pierce"},
		{"k": "use", "id": "lobby_bench", "label": "i_stargaze"}], "perk": "stars"},
	{"id": "s_encore", "giver": "milchick", "after": "d17", "steps": [
		{"k": "use", "id": "term_dylan", "by": "dylan", "mg": "mdr", "mg_args": {"file": 7, "time": 100}},
		{"k": "talk", "who": "milchick", "dlg": "s_encore_end"}], "perk": "gold"},
]

## Perks that change the rules (the others are souvenirs): slippers = faster walk, lens = refinement hints come
## sooner, blind_eye = shorter patrol cones, calm = a wider sincere zone in tone and timing games.
const PERKS := ["badge", "slippers", "mints", "calm", "snack", "lens", "yoghurt", "blind_eye", "bell", "bird", "stars", "gold"]
const PAGES := 12

## interactable id -> label key (for props that are interactable at all; quest steps may override)
const LABELS := {
	"term_mark": "i_term", "term_helly": "i_term", "term_dylan": "i_term", "term_irving": "i_term",
	"stall": "i_stall", "kier_wax": "i_kier", "display_case": "i_case", "keycard": "i_keycard", "printer": "i_printer",
	"red_elevator": "i_red_elevator", "red_elevator_up": "i_red_up", "stacks_up": "i_red_up", "milk": "i_milk", "trough": "i_goat",
	"cryo_keypad": "i_keypad", "cryo_pod": "i_pod", "otc_a": "i_switch", "otc_b": "i_switch", "seat_break": "i_sit",
	"seat_wellness": "i_sit", "mdr_cabinet": "i_cabinet", "burt_desk": "i_gift", "waffle_table": "i_waffles",
	"mdr_board": "i_board", "elevator_main": "i_elevator", "coffee": "i_coffee", "vending": "i_vending",
	"fireplace": "i_fireplace", "tent": "i_tent", "cctv": "i_cctv", "cobel_desk": "i_cobel_desk", "otc_door": "i_otc_door",
	"mail_slots": "i_mail_slots", "mail_desk": "i_mail_desk", "records_term": "i_records", "fuse_box": "i_fuse",
	"fountain": "i_fountain", "clock": "i_clock", "fridge": "i_fridge", "lockers": "i_lockers", "chime": "i_tune",
	"cobel_shelf": "i_shelf", "burt_table": "i_restore", "lobby_bench": "i_sit", "boiler": "i_boiler", "vault_term": "i_ledgers",
	"br_lobby": "i_breaker", "br_kitchen": "i_breaker", "br_mail": "i_breaker", "br_perp": "i_breaker",
}

## always-usable flavour interactables -> dialogue key ("<key>_night" is used on the night shift when it exists)
const FLAVOUR := {
	"coffee": "coffee", "vending": "vending", "fireplace": "fireplace", "cctv": "cctv", "tent": "tent",
	"cobel_desk": "cobel_desk", "mdr_board": "board", "elevator_main": "elevator", "fountain": "fountain", "clock": "clock",
	"fridge": "fridge", "lockers": "lockers", "mail_slots": "mail_slots", "records_term": "records", "fuse_box": "fuse_box",
	"cobel_shelf": "cobel_shelf", "boiler": "boiler", "vault_term": "vault",
}

const FILES := ["Cold Harbor", "Allentown", "Siena", "Tumwater", "Dranesville", "Quiet Orchard", "Jesup", "Moonbeam"]


static func index_of(id: String) -> int:
	for i in LIST.size():
		if LIST[i]["id"] == id:
			return i
	return -1


static func side(id: String) -> Dictionary:
	for s in SIDE:
		if s["id"] == id:
			return s
	return {}
