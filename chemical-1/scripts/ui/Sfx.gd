# ============================================================
# ui/Sfx.gd
# 音频层（D25）：总线 / 播放器 / 音量与静音 / 事件 → 音效
#
# 为什么是「模块」而不是 autoload：
#   · 工程既有约定是 GameUI 在 _init 里 new 出各模块、状态留在 root
#     （见 UI_LAYER_REFACTOR.md §2）；autoload 会在 headless 测试里多一份
#     常驻节点、还要额外清理，收益为零；
#   · 音频是纯表现层，只有 Main.tscn 里的 GameUI 需要它。
#
# 三条不变量（改这里之前先看一眼）：
#   1) 引擎层（GameManager / NetSession / ActionRouter）一个音频符号都不许有。
#      规则层要能无渲染跑在联机主机上，音频只被 UI 层调用。
#   2) 音频不进 state_hash / to_snapshot()：那是局面，这是本机表现。
#      加任何字段进快照都会让 fingerprint 分叉（D23 刚收紧过）。
#   3) 音量已经烘进 WAV 峰值里（hover −9 / turn −8 / draw −7 / error −5 /
#      blast −1.5 dBFS，见 audio-sfx/SFX_DESIGN.md §2），播放器一律
#      volume_db = 0；别在代码里再乘一遍，否则族炸会没气势、悬停会盖过它。
# ============================================================
extends RefCounted

var _ui = null

# ------------------------------------------------------------
# 一、资源与总线
# ------------------------------------------------------------
const SFX_DIR := "res://audio/sfx/"

# 8 个事件 id（与 audio/sfx/ 下同名文件一一对应；顺序即声明顺序）
const SFX_IDS: Array = ["click", "hover", "play", "compound", "blast", "turn", "error", "draw"]

# 族炸的「抢占」需要一个空着的第二条道：同一个 AudioStreamPlayer 上
# 没法一边淡出旧声一边起新声（play() 会把旧声直接掐掉）。
const BLAST_ALT := "blast_b"

const BUS_MASTER := "Master"
const BUS_MUSIC := "Music"
const BUS_SFX := "SFX"
const BUS_UI := "UI"

# 事件 → 总线：UI 层（按钮 / 悬停 / 回合 / 错误）单独一条，
# 玩家嫌「滴滴」吵时一条推子就能压掉整层而不动卡牌手感。
const BUS_OF := {
	"click": BUS_UI,
	"hover": BUS_UI,
	"turn": BUS_UI,
	"error": BUS_UI,
	"play": BUS_SFX,
	"compound": BUS_SFX,
	"blast": BUS_SFX,
	"blast_b": BUS_SFX,
	"draw": BUS_SFX,
}

const UI_BUS_GAIN_DB := -3.0      # UI 总线相对 SFX 的固定偏移（设计文档 §3）
const MUSIC_BASE_DB := -8.0       # BGM 基线（本期无 BGM，只占位）
const LIMITER_CEILING_DB := -1.0  # 主总线限幅：族炸连击时不削波
const BLAST_DUCK_DB := -60.0      # 被抢占的旧族炸淡到听不见
const BLAST_DUCK_MS := 60         # 淡出时长（设计文档 §4.1）

const THROTTLE_MS := 60           # 悬停限流：手牌扫过 8 张不能连响 8 次
const PITCH_JITTER := 0.06        # 每次 ±6% 随机音高，避免机械重复感

const SETTINGS_PATH := "user://settings.cfg"
const DEFAULT_SFX_VOLUME := 0.8
const DEFAULT_MUSIC_VOLUME := 0.7

# ------------------------------------------------------------
# 二、运行时数据（装配结果 / 诊断计数 / 音频状态）
#   D25.1：静音 + 两条推子 + 回合音令牌原本声明在 GameUI，但 root 自己一个都不读写
#   （只有本文件经 _ui 取句柄），实机 review 就把它们当成了「未使用的变量」。
#   现在状态与唯一的写入口同在一处：root 只留 ui_sfx 句柄，AudioPage 走 is_muted()/
#   sfx_volume()/music_volume() 取值。
# ------------------------------------------------------------
var _streams: Dictionary = {}
var _players: Dictionary = {}
var _root: Node = null
var _built: bool = false
var _blast_flip: bool = false
var _throttle: Dictionary = {}     # 限流键 → 上次播放的 Time.get_ticks_msec()
var _stats: Dictionary = {"plays": 0, "throttled": 0, "muted": 0, "denied": 0}
var _history: Array = []           # 最近播放过的 id（测试断言用，环形，最多 HISTORY_CAP 条）

# 音频状态：唯一写入口是 set_muted() / set_*_volume() / note_turn()
var _muted: bool = false
var _sfx_pct: float = DEFAULT_SFX_VOLUME      # 0~1 线性推子（不是 dB）
var _music_pct: float = DEFAULT_MUSIC_VOLUME
var _turn_gm = null                           # 回合音令牌：GameManager 实例
var _turn_seat: int = -1
var _turn_count: int = -1

const HISTORY_CAP := 32            # 只留最近 32 条：诊断够用，又不至于把内存撑起来

func _init(ui) -> void:
	_ui = ui
	# preload 在编译期完成：headless 测试里加载 Main.tscn 不会因为读文件而卡顿。
	# 若某个 wav 没导入（缺 .import），这里会直接报错 —— 这是有意的：
	# 宁可启动就炸，也不要静默无声（B1 的 --headless --import 就是防这一条）。
	_streams = {
		"click": preload("res://audio/sfx/sfx_click.wav"),
		"hover": preload("res://audio/sfx/sfx_hover.wav"),
		"play": preload("res://audio/sfx/sfx_play.wav"),
		"compound": preload("res://audio/sfx/sfx_compound.wav"),
		"blast": preload("res://audio/sfx/sfx_blast.wav"),
		"turn": preload("res://audio/sfx/sfx_turn.wav"),
		"error": preload("res://audio/sfx/sfx_error.wav"),
		"draw": preload("res://audio/sfx/sfx_draw.wav"),
	}


# ------------------------------------------------------------
# 三、装配（GameUI._ready 里、_show_start_page 之前调用一次）
# ------------------------------------------------------------
func setup() -> void:
	if _ui == null:
		return
	_ensure_limiter()
	_ensure_bus(BUS_SFX)
	_ensure_bus(BUS_UI)
	_ensure_bus(BUS_MUSIC)
	_build_players()
	var st: Dictionary = load_settings()
	_muted = bool(st["muted"])
	_sfx_pct = float(st["sfx_volume"])
	_music_pct = float(st["music_volume"])
	_apply_volumes()
	_apply_mute()


# 总线按名字建，重复调用不新增（幂等）：测试会连续 setup() 两次验证这一点
func _ensure_bus(bus_name: String) -> int:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		return idx
	idx = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, BUS_MASTER)
	return idx


func _ensure_limiter() -> void:
	for i in range(AudioServer.get_bus_effect_count(0)):
		if AudioServer.get_bus_effect(0, i) is AudioEffectLimiter:
			return
	var lim := AudioEffectLimiter.new()
	lim.ceiling_db = LIMITER_CEILING_DB
	AudioServer.add_bus_effect(0, lim)


func _build_players() -> void:
	if _built:
		return
	_root = Node.new()
	_root.name = "SfxRoot"
	_ui.add_child(_root)
	for id in SFX_IDS:
		_players[String(id)] = _make_player(String(id), String(id), 2)
	# 族炸第二条道：只给抢占用，所以 polyphony = 1
	_players[BLAST_ALT] = _make_player(BLAST_ALT, "blast", 1)
	_built = true


func _make_player(node_id: String, stream_id: String, polyphony: int) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = "Sfx_" + node_id
	p.stream = _streams.get(stream_id, null)
	p.bus = String(BUS_OF.get(node_id, BUS_SFX))
	p.volume_db = 0.0      # 峰值已在素材里（见文件头不变量 3）
	p.max_polyphony = polyphony
	_root.add_child(p)
	return p

# ------------------------------------------------------------
# 四、播放入口（唯一入口 play()，其余都是薄壳）
# ------------------------------------------------------------
# opts:
#   pitch     : float  固定音高（默认 1.0）
#   jitter    : bool   ±PITCH_JITTER 随机（悬停用）
#   gain_db   : float  本次额外增益（默认 0）
#   throttle  : String 限流键；同一键 THROTTLE_MS 内只响一次
func play(id: String, opts: Dictionary = {}) -> bool:
	if not _players.has(id):
		_stats["denied"] = int(_stats["denied"]) + 1
		return false
	# 静音短路：总线已静音，这里连 play() 都不发（省解码 + 统计口径统一）
	if _muted:
		_stats["muted"] = int(_stats["muted"]) + 1
		return false
	var key: String = String(opts.get("throttle", ""))
	if key != "":
		var now: int = Time.get_ticks_msec()
		var last: int = int(_throttle.get(key, -100000))
		if now - last < THROTTLE_MS:
			_stats["throttled"] = int(_stats["throttled"]) + 1
			return false
		_throttle[key] = now
	var p: AudioStreamPlayer = _players[id]
	if p == null or not is_instance_valid(p) or p.stream == null:
		_stats["denied"] = int(_stats["denied"]) + 1
		return false
	if bool(opts.get("jitter", false)):
		p.pitch_scale = 1.0 + randf_range(-PITCH_JITTER, PITCH_JITTER)
	else:
		p.pitch_scale = float(opts.get("pitch", 1.0))
	p.volume_db = float(opts.get("gain_db", 0.0))
	p.play()
	_stats["plays"] = int(_stats["plays"]) + 1
	_history.append(id)
	if _history.size() > HISTORY_CAP:
		_history.pop_front()
	return true


func play_click() -> bool:
	return play("click")


# 悬停：限流 + 抖动。按钮悬停与手牌悬停共用同一个限流键 ——
# 鼠标从左扫到右时两者是连着的，分成两个键就会连响两下。
func play_hover() -> bool:
	return play("hover", {"throttle": "hover", "jitter": true})


func play_play() -> bool:
	return play("play")


func play_compound() -> bool:
	return play("compound")


func play_error() -> bool:
	return play("error")


func play_turn() -> bool:
	return play("turn")


# 抽牌 / 发牌 / 弃牌共用一条纸声，靠音高区分（弃牌压低一点 = 往回缩）
func play_draw(pitch: float = 1.0) -> bool:
	return play("draw", {"pitch": pitch})


# 族炸 0.8s 太长：连击时让「上一条道」60ms 淡出，新炸走另一条道，
# 听起来是「叠着炸开」而不是「前一声被掐断」。
func play_blast() -> bool:
	if _muted:
		return play("blast")           # 只记账（口径与其它音效一致）
	_blast_flip = not _blast_flip
	var id: String = BLAST_ALT if _blast_flip else "blast"
	var other: String = "blast" if _blast_flip else BLAST_ALT
	_duck(other)
	return play(id)


func _duck(id: String) -> void:
	var p: AudioStreamPlayer = _players.get(id, null)
	if p == null or not is_instance_valid(p) or not p.playing:
		return
	var old = null
	if p.has_meta("duck_tween"):
		old = p.get_meta("duck_tween")
	if old is Tween and old.is_valid():
		old.kill()
	var tw: Tween = _ui.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "volume_db", BLAST_DUCK_DB, BLAST_DUCK_MS / 1000.0)
	tw.tween_callback(func() -> void:
		if is_instance_valid(p):
			p.stop()
			p.volume_db = 0.0
	)
	p.set_meta("duck_tween", tw)

# ------------------------------------------------------------
# 五、回合切换（唯一调用点 GameUI._refresh_ui）
# ------------------------------------------------------------
# 为什么不放 GameFlow._step_reset：那个函数每一手都会调（出牌 / 跳过 / 弃牌 /
# 弹窗关闭），放那儿会变成「每次点按钮都叮一下」。这里以
# (GM 实例, 行动者, turn_count) 为令牌：
#   · 换了一局（GM 实例变了）→ 只记令牌不出声（开局的发牌声已经够了）；
#   · 同一回合被反复刷新（_refresh_ui 是热点，AI 连打时每手都调）→ 不重复响；
#   · 行动者或换手数变了 → 响一次。
# 联机下客人侧唯一的回合音来源就是这条路（_online_on_state_applied → _refresh_ui），
# 所以绝不能再在 NetSession 里播一次，否则远端动作会双响。
func note_turn(gm) -> void:
	if gm == null:
		return
	var seat: int = int(gm.current_player_index)
	var turn: int = int(gm.turn_count)
	if _turn_gm != gm:
		_turn_gm = gm
		_turn_seat = seat
		_turn_count = turn
		return
	if seat == _turn_seat and turn == _turn_count:
		return
	_turn_seat = seat
	_turn_count = turn
	if gm.is_game_over():
		return
	play_turn()


# ------------------------------------------------------------
# 六、音量 / 静音（状态就在本文件：_muted / _sfx_pct / _music_pct，D25.1）
# ------------------------------------------------------------
func set_muted(on: bool, persist: bool = true) -> void:
	_muted = on
	_apply_mute()
	if persist:
		save_settings()


func toggle_mute() -> bool:
	set_muted(not _muted)
	return _muted


func is_muted() -> bool:
	return _muted


func set_sfx_volume(pct: float, persist: bool = true) -> void:
	_sfx_pct = clampf(pct, 0.0, 1.0)
	_apply_volumes()
	if persist:
		save_settings()


func set_music_volume(pct: float, persist: bool = true) -> void:
	_music_pct = clampf(pct, 0.0, 1.0)
	_apply_volumes()
	if persist:
		save_settings()


func sfx_volume() -> float:
	return _sfx_pct


func music_volume() -> float:
	return _music_pct


func _apply_volumes() -> void:
	var db: float = linear_to_db(maxf(_sfx_pct, 0.0001))
	AudioServer.set_bus_volume_db(_ensure_bus(BUS_SFX), db)
	AudioServer.set_bus_volume_db(_ensure_bus(BUS_UI), db + UI_BUS_GAIN_DB)
	AudioServer.set_bus_volume_db(_ensure_bus(BUS_MUSIC),
		linear_to_db(maxf(_music_pct, 0.0001)) + MUSIC_BASE_DB)


# 静音 = 三条总线一起静音。玩家按「静音」不会去分辨「这条是 UI 还是 SFX」，
# 留一条还能响只会让人觉得开关坏了。
func _apply_mute() -> void:
	for bus_name in [BUS_SFX, BUS_UI, BUS_MUSIC]:
		AudioServer.set_bus_mute(_ensure_bus(bus_name), _muted)


# ------------------------------------------------------------
# 七、持久化（user://settings.cfg；工程里第一个落盘的用户设置）
# ------------------------------------------------------------
# 只存音频三项。触控开关 / 补充规则 / 对局模式仍然是「活到退出为止」——
# 那些是开局参数，跟着 user:// 走反而会出现「上次开了元素限制，这次以为没开」。
func save_settings() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "muted", _muted)
	cfg.set_value("audio", "sfx_volume", _sfx_pct)
	cfg.set_value("audio", "music_volume", _music_pct)
	return cfg.save(SETTINGS_PATH) == OK


# 缺键 / 文件损坏 / 值越界一律退默认（与 GameManager.set_game_mode_safe 同口径）：
# 脏配置文件不能把总线推成 -inf 或 +∞ dB。
func load_settings() -> Dictionary:
	var out := {
		"muted": false,
		"sfx_volume": DEFAULT_SFX_VOLUME,
		"music_volume": DEFAULT_MUSIC_VOLUME,
	}
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return out
	if not cfg.has_section("audio"):
		return out
	var m = cfg.get_value("audio", "muted", false)
	if m is bool:
		out["muted"] = bool(m)
	out["sfx_volume"] = _safe_unit(cfg.get_value("audio", "sfx_volume", DEFAULT_SFX_VOLUME),
		DEFAULT_SFX_VOLUME)
	out["music_volume"] = _safe_unit(cfg.get_value("audio", "music_volume", DEFAULT_MUSIC_VOLUME),
		DEFAULT_MUSIC_VOLUME)
	return out


func _safe_unit(v, fallback: float) -> float:
	if v is bool or not (v is float or v is int):
		return fallback
	var f: float = float(v)
	if is_nan(f) or f < 0.0 or f > 1.0:
		return fallback
	return f


# ------------------------------------------------------------
# 八、诊断 / 测试支撑
# ------------------------------------------------------------
func bus_index(bus_name: String) -> int:
	return AudioServer.get_bus_index(bus_name)


func player_of(id: String) -> AudioStreamPlayer:
	var p = _players.get(id, null)
	return p if is_instance_valid(p) else null


func stream_of(id: String):
	return _streams.get(id, null)


func stats() -> Dictionary:
	return _stats.duplicate()


# 最近真的响过的 id（最旧 → 最新）：断言「AI 出牌补了落桌音」这类跨模块路径时，
# 比数 plays 更直接 —— plays 只告诉你响了几下，history 告诉你响的是哪几个。
func history() -> Array:
	return _history.duplicate()


func reset_stats() -> void:
	for k in _stats.keys():
		_stats[k] = 0
	_history.clear()


# 测试里要连打两个悬停、验证「限流开了」与「限流没挡」，先清掉时间戳
func clear_throttle() -> void:
	_throttle.clear()


func is_built() -> bool:
	return _built


# 停掉所有正在播的声音（测试收尾 / 切场景用；不改音量与静音状态）。
# 为什么需要：退出时还在播的 AudioStreamPlayback 会被 AudioServer 持有，
# Godot 会报「ObjectDB instances leaked」—— 收尾先 stop() 就干净了。
func stop_all() -> void:
	for id in _players.keys():
		var p: AudioStreamPlayer = _players[id]
		if not is_instance_valid(p):
			continue
		if p.has_meta("duck_tween"):
			var tw = p.get_meta("duck_tween")
			if tw is Tween and tw.is_valid():
				tw.kill()
		p.stop()
		p.volume_db = 0.0



