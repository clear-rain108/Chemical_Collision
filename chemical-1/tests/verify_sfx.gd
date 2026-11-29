# ============================================================
# verify_sfx.gd - 音频层（D25）
#   S0 8 个 wav 真的导入了：存在 / 16-bit PCM / 48 kHz / 单声道 / 时长对表
#   S1 总线与播放器装配：Master+Limiter、SFX/UI/Music 三条、幂等、音量映射、播放器归属
#   S2 播放入口：play() 记账、未知 id 拒绝、播放器真的在播
#   S3 悬停限流 + 音高抖动（60ms 一档）
#   S4 族炸 A/B 抢占（第二次换道，旧道 60ms 淡出）
#   S5 静音与推子（三条总线一起静音；线性 0~1 → dB）
#
# 本套只验证「音频层本身」；事件钩子在 verify_sfx_hooks.gd（B3）里验。
# 运行：Godot --headless --path . -s tests/verify_sfx.gd
# ============================================================
extends SceneTree

const SfxScript = preload("res://scripts/ui/Sfx.gd")

# 时长对 audio-sfx/SFX_DESIGN.md §2 的表（秒）
const EXPECT_LEN := {
	"click": 0.10,
	"hover": 0.08,
	"play": 0.15,
	"compound": 0.20,
	"blast": 0.80,
	"turn": 0.10,
	"error": 0.20,
	"draw": 0.10,
}

const EXPECT_BUS := {
	"click": "UI", "hover": "UI", "turn": "UI", "error": "UI",
	"play": "SFX", "compound": "SFX", "blast": "SFX", "blast_b": "SFX", "draw": "SFX",
}

var fails: int = 0
var total: int = 0
var _scene = null
var _sfx = null


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	total += 1
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


# 限流 / 淡出都是按 Time.get_ticks_msec() 计的真实时间，
# 所以等待也按真实毫秒轮询（headless 下帧不等帧时长，用帧数等会等不到）。
func _wait_ms(ms: int) -> void:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame


func _run() -> void:
	_scene = load("res://Main.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_sfx = _scene.ui_sfx
	_check(_sfx != null, "GameUI 上装配了 ui_sfx 模块")
	if _sfx == null:
		quit(1)
		return

	# 上一次真实运行可能在 user://settings.cfg 里留了静音 / 低音量，
	# 这里只改内存不落盘（persist=false），保证每条断言都从干净状态出发。
	_sfx.set_muted(false, false)
	_sfx.set_sfx_volume(1.0, false)

	_test_assets()
	_test_buses()
	_test_play()
	await _test_throttle()
	await _test_blast()
	_test_mute()

	_sfx.set_muted(false, false)
	# 收尾：先停播再释放场景 —— 还在播的 AudioStreamPlayback 会被 AudioServer 持有，
	# 直接 quit 会报「10 ObjectDB instances leaked」。
	_sfx.stop_all()
	await process_frame
	await process_frame
	_scene.queue_free()
	await process_frame
	if fails == 0:
		print("ALL SFX TESTS PASSED（%d 条）" % total)
	else:
		print("%d/%d SFX TESTS FAILED" % [fails, total])
	quit(1 if fails > 0 else 0)


# ---------------- S0：素材 ----------------
func _test_assets() -> void:
	for id in SfxScript.SFX_IDS:
		var st = _sfx.stream_of(String(id))
		_check(st != null, "素材 %s.wav 已导入" % id)
		if st == null:
			continue
		var wav := st as AudioStreamWAV
		_check(wav != null, "%s 是 AudioStreamWAV" % id)
		if wav == null:
			continue
		_check(wav.format == AudioStreamWAV.FORMAT_16_BITS,
			"%s 是 16-bit PCM（不用 QOA：峰值要逐字节可控）" % id)
		_check(wav.mix_rate == 48000, "%s 采样率 48 kHz" % id)
		_check(not wav.stereo, "%s 单声道" % id)
		var want: float = float(EXPECT_LEN[id])
		var got: float = wav.get_length()
		_check(absf(got - want) < 0.005, "%s 时长 %.2fs（期望 %.2fs）" % [id, got, want])


func _count_players() -> int:
	var root_node: Node = _scene.get_node_or_null("SfxRoot")
	if root_node == null:
		return 0
	var n := 0
	for c in root_node.get_children():
		if c is AudioStreamPlayer:
			n += 1
	return n

# ---------------- S1：总线 + 播放器 ----------------
func _test_buses() -> void:
	var sfx_i: int = _sfx.bus_index("SFX")
	var ui_i: int = _sfx.bus_index("UI")
	var music_i: int = _sfx.bus_index("Music")
	_check(sfx_i > 0 and ui_i > 0 and music_i > 0,
		"三条总线已建（SFX=%d / UI=%d / Music=%d）" % [sfx_i, ui_i, music_i])
	_check(AudioServer.get_bus_send(sfx_i) == "Master", "SFX 汇入 Master")
	_check(AudioServer.get_bus_send(ui_i) == "Master", "UI 汇入 Master")
	_check(AudioServer.get_bus_send(music_i) == "Master", "Music 汇入 Master")

	var has_limiter := false
	var lim_ceiling := 0.0
	for i in range(AudioServer.get_bus_effect_count(0)):
		var eff = AudioServer.get_bus_effect(0, i)
		if eff is AudioEffectLimiter:
			has_limiter = true
			lim_ceiling = (eff as AudioEffectLimiter).ceiling_db
	_check(has_limiter, "Master 上挂了 Limiter（防族炸连击削波）")
	if has_limiter:
		_check(absf(lim_ceiling - SfxScript.LIMITER_CEILING_DB) < 0.01,
			"Limiter 上限 = %.1f dB" % lim_ceiling)

	# 幂等：setup() 再跑一遍不许多出总线 / 播放器
	var buses_before: int = AudioServer.bus_count
	var players_before: int = _count_players()
	_sfx.setup()
	_check(AudioServer.bus_count == buses_before,
		"重复 setup() 不新增总线（%d 条）" % AudioServer.bus_count)
	_check(_count_players() == players_before,
		"重复 setup() 不重复建播放器（%d 个）" % players_before)

	# setup() 会从磁盘重读音量 / 静音 → 这里重新压成「未静音 + 满推子」再验映射
	# （否则上一次真实运行留下的 muted=true 会让 S2 的 play_click() 直接短路失败）
	_sfx.set_muted(false, false)
	_sfx.set_sfx_volume(1.0, false)
	_sfx.set_music_volume(1.0, false)
	_check(absf(AudioServer.get_bus_volume_db(sfx_i)) < 0.01, "推子 1.0 → SFX 0 dB")
	_check(absf(AudioServer.get_bus_volume_db(ui_i) + 3.0) < 0.01, "UI 固定比 SFX 低 3 dB")
	_check(absf(AudioServer.get_bus_volume_db(music_i) + 8.0) < 0.01, "Music 1.0 → −8 dB 基线")

	# 播放器池：8 个事件 + 族炸备用道
	_check(_scene.get_node_or_null("SfxRoot") != null, "播放器挂在 SfxRoot 下")
	_check(_count_players() == SfxScript.SFX_IDS.size() + 1,
		"播放器 %d 个（8 事件 + 族炸备用道）" % _count_players())
	for id in SfxScript.SFX_IDS:
		var p: AudioStreamPlayer = _sfx.player_of(String(id))
		_check(p != null, "存在 %s 播放器" % id)
		if p == null:
			continue
		_check(p.bus == String(EXPECT_BUS[id]),
			"%s 走 %s 总线（实际 %s）" % [id, EXPECT_BUS[id], p.bus])
		_check(p.stream != null, "%s 播放器已挂素材" % id)
		_check(absf(p.volume_db) < 0.01, "%s 播放器 0 dB（音量已在素材峰值里）" % id)
	var alt: AudioStreamPlayer = _sfx.player_of(SfxScript.BLAST_ALT)
	_check(alt != null and alt.stream == _sfx.stream_of("blast"),
		"族炸备用道复用 blast 素材")

# ---------------- S2：播放入口 ----------------
func _test_play() -> void:
	_sfx.reset_stats()
	_check(_sfx.play_click(), "play_click() 返回 true")
	_check(int(_sfx.stats()["plays"]) == 1, "plays 记账 = 1")
	var p: AudioStreamPlayer = _sfx.player_of("click")
	_check(p != null and p.playing, "点击播放器真的在播")
	_check(not _sfx.play("no_such_sfx"), "未知 id 返回 false（不会拿池外的 id 播放）")
	_check(int(_sfx.stats()["denied"]) == 1, "denied 记账 = 1")
	_check(_sfx.play_compound(), "play_compound() 返回 true")
	_check(int(_sfx.stats()["plays"]) == 2, "plays 记账 = 2")


# ---------------- S3：悬停限流 + 抖动 ----------------
func _test_throttle() -> void:
	_sfx.reset_stats()
	_sfx.clear_throttle()
	_check(_sfx.play_hover(), "第一次悬停出声")
	var p: AudioStreamPlayer = _sfx.player_of("hover")
	_check(p != null and absf(p.pitch_scale - 1.0) <= SfxScript.PITCH_JITTER + 0.0001,
		"抖动落在 ±%.0f%% 内（pitch=%.3f）" % [SfxScript.PITCH_JITTER * 100.0, p.pitch_scale])

	_check(not _sfx.play_hover(), "60ms 内第二次悬停被限流")
	_check(int(_sfx.stats()["throttled"]) == 1, "throttled 记账 = 1")

	await _wait_ms(SfxScript.THROTTLE_MS + 40)
	_check(_sfx.play_hover(), "过了 %dms 又能响（限流不是一次性关死）" % SfxScript.THROTTLE_MS)
	_check(int(_sfx.stats()["plays"]) == 2, "两次真正出声，plays = 2")


# ---------------- S4：族炸 A/B 抢占 ----------------
func _test_blast() -> void:
	_sfx.reset_stats()
	var a: AudioStreamPlayer = _sfx.player_of("blast")
	var b: AudioStreamPlayer = _sfx.player_of(SfxScript.BLAST_ALT)
	_check(a != null and b != null and a != b, "族炸有两条独立声道")
	if a == null or b == null:
		return
	_check(_sfx.play_blast(), "第一次族炸返回 true")
	var first: AudioStreamPlayer = b if b.playing else a
	_check(first.playing, "第一次族炸在 %s 上播放" % first.name)

	_check(_sfx.play_blast(), "连击第二次族炸返回 true")
	var second: AudioStreamPlayer = a if first == b else b
	_check(second.playing, "第二次换到 %s（不会掐断上一声）" % second.name)
	# 淡出是 60ms 补间：等约一半时长，旧道必须已经压在 0 dB 以下
	# （等满 60ms 就停播并复位了，所以只看 30ms 这个中点；
	#   万一机器很慢直接播完，playing=false 同样算「旧声被压掉」）
	await _wait_ms(30)
	_check(first.volume_db < -0.5 or not first.playing,
		"被抢占的旧族炸已淡出（volume_db=%.1f / playing=%s）" % [first.volume_db, str(first.playing)])
	_check(int(_sfx.stats()["plays"]) == 2, "两次族炸都记账（plays = 2）")


# ---------------- S5：静音 + 推子 ----------------
func _test_mute() -> void:
	_sfx.reset_stats()
	_sfx.set_muted(true, false)
	_check(_sfx.is_muted(), "静音状态已落到 root")
	for bn in ["SFX", "UI", "Music"]:
		_check(AudioServer.is_bus_mute(_sfx.bus_index(bn)), "%s 总线已静音" % bn)
	_check(not _sfx.play_click(), "静音时 play_click() 短路返回 false")
	_check(int(_sfx.stats()["muted"]) == 1, "muted 记账 = 1")
	_check(not _sfx.play_blast(), "静音时族炸也只记账（不会偷偷响一声）")
	_check(int(_sfx.stats()["plays"]) == 0, "静音期间 plays 计数不动")

	_sfx.set_muted(false, false)
	_check(not _sfx.is_muted(), "取消静音")
	_check(not AudioServer.is_bus_mute(_sfx.bus_index("SFX")), "SFX 总线恢复")
	_check(_sfx.play_click(), "恢复后立刻能响")

	# 线性推子 → dB：0.5 应为 −6.02 dB，UI 再低 3 dB
	_sfx.set_sfx_volume(0.5, false)
	var want_db: float = linear_to_db(0.5)
	_check(absf(AudioServer.get_bus_volume_db(_sfx.bus_index("SFX")) - want_db) < 0.05,
		"推子 0.5 → SFX %.2f dB" % want_db)
	_check(absf(AudioServer.get_bus_volume_db(_sfx.bus_index("UI")) - (want_db - 3.0)) < 0.05,
		"UI 跟着低 3 dB")
	# 越界值必须被夹住（页面 SpinBox / 脏配置都不能把总线推飞）
	_sfx.set_sfx_volume(9.0, false)
	_check(absf(_sfx.sfx_volume() - 1.0) < 0.001, "推子上限夹到 1.0")
	_sfx.set_sfx_volume(-3.0, false)
	_check(absf(_sfx.sfx_volume()) < 0.001, "推子下限夹到 0.0")
	_sfx.set_sfx_volume(1.0, false)

