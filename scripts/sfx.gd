extends Node
## Autoload "Sfx": one-shot sounds (pooled players) and cross-faded music / ambience loops.

const DIR := "res://assets/audio/"
var _cache := {}
var _pool: Array[AudioStreamPlayer] = []
var _music: Array[AudioStreamPlayer] = []
var _cur := 0
var _music_name := ""
var _amb: AudioStreamPlayer
var _amb_name := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 14:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_pool.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.finished.connect(_on_track_end.bind(m))
		add_child(m)
		_music.append(m)
	_amb = AudioStreamPlayer.new()
	add_child(_amb)


func _stream(n: String) -> AudioStream:
	if _cache.has(n):
		return _cache[n]
	var s: AudioStream = null
	for ext in [".wav", ".ogg", ".mp3"]:
		if ResourceLoader.exists(DIR + n + ext):
			s = load(DIR + n + ext)
			break
	_cache[n] = s
	return s


func play(n: String, vol: float = 1.0, pitch: float = 1.0) -> void:
	var s := _stream(n)
	if s == null or Game.sfx_vol <= 0.001:
		return
	for p in _pool:
		if not p.playing:
			p.stream = s
			p.volume_db = linear_to_db(maxf(vol * Game.sfx_vol, 0.0001))
			p.pitch_scale = pitch
			p.play()
			return


## tracks that take turns; files that are missing are skipped, with none of them the old single loop plays
const LISTS := {"office": ["office_day1", "office_day2"], "night": ["office_day1", "office_day2"]}
## the night shift hears the same tunes, slower, lower and quieter: [pitch, volume]
const TWIST := {"night": [0.86, 0.75]}
const FALLBACK := {"night": "testing"}
var _queue := []
var _qi := 0
var _vol := 1.0               # of the current track, on top of the settings


func music(n: String, fade: float = 1.5) -> void:
	if n == _music_name:
		return
	_music_name = n
	_vol = TWIST[n][1] if TWIST.has(n) else 1.0
	_queue = []
	for f in LISTS.get(n, []):
		if _stream(f) != null:
			_queue.append(f)
	if _queue.is_empty():
		_start(n if _stream(n) != null else FALLBACK.get(n, n), fade, true)
	else:
		_qi = (_qi + 1) % _queue.size()
		_start(_queue[_qi], fade, _queue.size() == 1)


func _on_track_end(p: AudioStreamPlayer) -> void:
	if p == _music[_cur] and _queue.size() > 1:
		_qi = (_qi + 1) % _queue.size()
		_start(_queue[_qi], 1.0, false)


func _start(n: String, fade: float, loop: bool) -> void:
	var old := _music[_cur]
	_cur = 1 - _cur
	var nw := _music[_cur]
	var s := _stream(n) if n != "" else null
	if old.playing:
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -60.0, fade)
		tw.tween_callback(old.stop)
	if s:
		_set_loop(s, loop)
		nw.stream = s
		nw.pitch_scale = TWIST[_music_name][0] if TWIST.has(_music_name) else 1.0
		nw.volume_db = -60.0
		nw.play()
		var tw2 := create_tween()
		tw2.tween_property(nw, "volume_db", linear_to_db(maxf(Game.music_vol * 0.8 * _vol, 0.0001)), fade)


func ambience(n: String) -> void:
	if n == _amb_name:
		return
	_amb_name = n
	var s := _stream(n) if n != "" else null
	if s == null:
		_amb.stop()
		return
	_set_loop(s)
	_amb.stream = s
	_amb.volume_db = linear_to_db(maxf(Game.sfx_vol * 0.35, 0.0001))
	_amb.play()


func music_pos() -> float:
	var m := _music[_cur]
	return m.get_playback_position() if m.playing else 0.0


func refresh_volumes() -> void:
	_music[_cur].volume_db = linear_to_db(maxf(Game.music_vol * 0.8 * _vol, 0.0001))
	_amb.volume_db = linear_to_db(maxf(Game.sfx_vol * 0.35, 0.0001))


func _set_loop(s: AudioStream, on: bool = true) -> void:
	if s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
	elif s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = on
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = on
