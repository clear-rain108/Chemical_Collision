# ============================================================
# verify_sfx_hooks.gd - 音效事件接线（D25 / B3）
#   S6 按钮：按下出声 / 松手不出声 / 悬停限流 / disabled 静默 / 真的接在按钮信号上
#   S7 手牌：悬停音（切牌才响）、选牌音（压 6 dB / 音高 0.92）
#   S8 牌局：出牌落桌音、抽牌 / 发牌纸声、弃牌（音高 0.9）、族炸、化合物、错误音
#   S9 页面切换：首个淡入不出声，之后每切一页一声（音高 0.94）
#   S10 持久化：user://settings.cfg 往返；脏值退默认；跑完还原玩家的原文件
#   S11 边界：引擎层零音频符号、音频不进 state_hash / to_snapshot()、没有 autoload
#
# 运行：Godot --headless --path . -s tests/verify_sfx_hooks.gd
# ============================================================
extends SceneTree

const SfxScript = preload("res://scripts/ui/Sfx.gd")
const CardPatternsScript = preload("res://scripts/CardPatterns.gd")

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


func _plays() -> int:
	return int(_sfx.stats()["plays"])


func _throttled() -> int:
	return int(_sfx.stats()["throttled"])


func _muted_hits() -> int:
	return int(_sfx.stats()["muted"])


func _reset_stats() -> void:
	_sfx.reset_stats()
	_sfx.clear_throttle()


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
	_sfx.set_muted(false, false)
	_sfx.set_sfx_volume(1.0, false)

	_test_buttons()

	_scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	_check(_scene.game_manager != null, "对局已开局（后面几组要真实手牌）")

	_test_hand()
	await _test_play_sounds()
	_test_page_switch()
	await _test_audio_page()
	_test_persist()
	_test_boundaries()

	_sfx.set_muted(false, false)
	# 收尾：逐颗 stop + 断开流引用，再释放场景。
	# 为什么还要断 stream：headless 下 AudioServer 对「播过很多次的播放器」可能仍持有
	# AudioStreamPlayback 引用，直接 quit 会报一堆 ObjectDB leaked（不影响断言，但看着脏）。
	_sfx.stop_all()
	for id in SfxScript.SFX_IDS + [SfxScript.BLAST_ALT]:
		var p: AudioStreamPlayer = _sfx.player_of(String(id))
		if p != null:
			p.stream = null
	await process_frame
	await process_frame
	_scene.queue_free()
	for _i in range(3):
		await process_frame
	if fails == 0:
		print("ALL SFX HOOK TESTS PASSED（%d 条）" % total)
	else:
		print("%d/%d SFX HOOK TESTS FAILED" % [fails, total])
	quit(1 if fails > 0 else 0)

# ---------------- S6：按钮（开始页与操作面板共用 root 方法） ----------------
func _test_buttons() -> void:
	# 1) 真的接在按钮信号上：开始页「开始游戏」的 button_down 必须连到缩放/点击入口。
	#    只测函数本身不够 —— 漏了一处 connect 就等于那颗按钮没声音。
	var start_btn = _scene.start_button
	_check(start_btn != null, "开始页有 StartButton")
	var wired := false
	if start_btn != null:
		for c in start_btn.button_down.get_connections():
			var cb = c.get("callable")
			if cb != null and String(cb.get_method()) == "_on_button_press_scale":
				wired = true
	_check(wired, "开始按钮的 button_down 接到了 _on_button_press_scale")

	var btn := Button.new()
	btn.name = "SfxProbeBtn"
	_scene.add_child(btn)

	_reset_stats()
	_scene.call("_on_button_press_scale", btn, true)
	_check(_plays() == 1, "按下滑块 → 点击音一声")
	_scene.call("_on_button_press_scale", btn, false)
	_check(_plays() == 1, "松手不再出声")

	_reset_stats()
	_scene.call("_on_button_hover_scale", btn, true)
	_check(_plays() == 1, "悬停进入 → 悬停音一声")
	_scene.call("_on_button_hover_scale", btn, false)
	_check(_plays() == 1, "移出不出声")

	# 限流：同一 60ms 窗口里再进一次只记账，不叠一声
	_scene.call("_on_button_hover_scale", btn, true)
	_check(_plays() == 1 and _throttled() == 1, "60ms 内二次悬停被限流（plays=%d / throttled=%d）"
		% [_plays(), _throttled()])

	# disabled 的按钮：按下不许出声（与缩放反馈同一套早退条件）
	btn.disabled = true
	_reset_stats()
	_scene.call("_on_button_press_scale", btn, true)
	_scene.call("_on_button_hover_scale", btn, true)
	_check(_plays() == 0, "disabled 按钮不出声")

	# 静音时按下去也不出声，但会计 muted 账（页面上的「试听」靠这个判断）
	btn.disabled = false
	_sfx.set_muted(true, false)
	_reset_stats()
	_scene.call("_on_button_press_scale", btn, true)
	_check(_plays() == 0 and _muted_hits() == 1, "静音时点击不进播放器（muted=%d）" % _muted_hits())
	_sfx.set_muted(false, false)

	btn.queue_free()


# ---------------- S7：手牌 ----------------
func _test_hand() -> void:
	var n: int = _scene.hand_buttons.size()
	_check(n >= 1, "开局后有手牌可悬停（%d 张）" % n)
	if n < 1:
		return

	_reset_stats()
	_scene.call("_set_hover_index", 0)
	_check(_plays() == 1, "切到第 1 张牌 → 悬停音一声")
	_scene.call("_set_hover_index", -1)
	_check(_plays() == 1, "离开手牌不出声")

	# 同一张牌重复 set 不应再响（内部 idx == 当前 → 早退）
	_scene.call("_set_hover_index", 0)
	var plays_after_first: int = _plays()
	_scene.call("_set_hover_index", 0)
	_check(_plays() == plays_after_first, "同一张牌重复悬停不重复响")
	_scene.call("_set_hover_index", -1)

	# 选牌：压 6 dB + 音高 0.92 的点击声
	_scene.selected_indices.clear()
	_reset_stats()
	_scene.call("_apply_card_selection", 0)
	_check(_plays() == 1, "选牌 → 一声")
	var p: AudioStreamPlayer = _sfx.player_of("click")
	_check(p != null and absf(p.pitch_scale - 0.92) < 0.001 and absf(p.volume_db + 6.0) < 0.01,
		"选牌音 = 点击声压 6 dB / 音高 0.92（实测 %.1f dB / %.2f）" % [p.volume_db, p.pitch_scale])
	# 取消选中同样一声
	_reset_stats()
	_scene.call("_apply_card_selection", 0)
	_check(_plays() == 1 and _scene.selected_indices.is_empty(), "取消选中 → 一声且选中态已清空")


# ---------------- S8：牌局音效 ----------------
func _test_play_sounds() -> void:
	var gm = _scene.game_manager
	if gm == null or _scene.hand_buttons.is_empty():
		_check(false, "S8 需要已开局且有手牌")
		return

	# 1) 出牌：_capture_play_fly_in 是「幽灵牌起飞」的时刻，落桌音跟它同拍
	_scene.selected_indices.clear()
	_scene.selected_indices.append(0)
	var card_btn = _scene.hand_buttons[0]
	_reset_stats()
	var snaps: Array = _scene.call("_capture_play_fly_in")
	_check(not snaps.is_empty(), "捕获到飞牌（%d 张）" % snaps.size())
	_check(_plays() == 1, "出牌 → 落桌音一声")
	# 还原：这次不真的出牌，幽灵牌与按钮可见性都要收回
	for s in snaps:
		var g = s.get("ghost", null)
		if is_instance_valid(g):
			g.queue_free()
	if is_instance_valid(card_btn):
		card_btn.visible = true
	_scene.selected_indices.clear()

	# 2) 抽牌 / 发牌：整批新牌只响一声纸声（音高 1.0）
	_scene._hand_seen_cards.clear()
	_reset_stats()
	_scene.call("_animate_new_hand_cards")
	_check(_plays() == 1, "整批新牌 → 纸声一声（不是每张一声）")
	var draw_p: AudioStreamPlayer = _sfx.player_of("draw")
	_check(draw_p != null and absf(draw_p.pitch_scale - 1.0) < 0.001, "抽牌音高 1.0")

	# 3) 弃牌：同一条纸声压到 0.9（往回缩）
	_scene.selected_indices.clear()
	_scene.selected_indices.append(0)
	_reset_stats()
	_scene.call("_fly_discarded_card")
	_check(_plays() == 1, "弃牌 → 纸声一声")
	_check(draw_p != null and absf(draw_p.pitch_scale - 0.9) < 0.001,
		"弃牌音高 0.9（实测 %.2f）" % (draw_p.pitch_scale if draw_p != null else -1.0))
	if is_instance_valid(_scene.hand_buttons[0]):
		_scene.hand_buttons[0].visible = true
	_scene.selected_indices.clear()

	# 4) 族炸 / 化合物：桌面牌型决定补哪一条（此处直接给出牌型，
	#    因为「真的打出一手族炸」需要凑同族牌，不可控；表为空时渲染层不会走桌面分支）
	var blast_p: AudioStreamPlayer = _sfx.player_of("blast")
	var blast_alt: AudioStreamPlayer = _sfx.player_of(SfxScript.BLAST_ALT)
	var comp_p: AudioStreamPlayer = _sfx.player_of("compound")
	_sfx.clear_throttle()

	gm.table_pattern = CardPatternsScript.CardPattern.CLAN_BOMB
	_reset_stats()
	_scene.call("_handle_result", 0)
	_check(blast_p != null and (blast_p.playing or blast_alt.playing), "族炸 → 炸响")
	_check(comp_p == null or not comp_p.playing, "族炸不会同时响化合物")

	gm.table_pattern = CardPatternsScript.CardPattern.COMPOUND
	_reset_stats()
	_scene.call("_handle_result", 0)
	_check(comp_p != null and comp_p.playing, "化合物 → 玻璃钟")
	gm.table_pattern = -1

	# 5) 错误音：所有负码共用一条（这里取最常见的 -1）
	_reset_stats()
	_scene.call("_handle_result", -1)
	_check(_plays() == 1, "非法出牌 → 错误音一声")
	_check(_sfx.player_of("error").playing, "错误播放器在播")
	await process_frame


# ---------------- S9：页面切换 ----------------
func _test_page_switch() -> void:
	# 开机那一次淡入已经在 _ready 里消耗掉，所以再切一次就该有声
	_reset_stats()
	_scene.call("_show_start_page")
	_check(_plays() == 1, "切页 → 提示音一声")
	var p: AudioStreamPlayer = _sfx.player_of("turn")
	_check(p != null and absf(p.pitch_scale - 0.94) < 0.001 and absf(p.volume_db + 6.0) < 0.01,
		"切页音 = 回合声压 6 dB / 音高 0.94（实测 %.1f dB / %.2f）" % [p.volume_db, p.pitch_scale])
	_check(_scene._page_fade_done, "首个淡入标记已置位（开机不响）")

# ---------------- S10：持久化 ----------------
# 只在内存里改值不落盘的路径（persist=false）上面已经用过；这里专门验落盘。
# 跑完必须把玩家原有的 settings.cfg 原样放回 —— 测试不许改玩家的音量。
func _test_persist() -> void:
	var path: String = SfxScript.SETTINGS_PATH
	var had: bool = FileAccess.file_exists(path)
	var backup: String = ""
	if had:
		backup = FileAccess.get_file_as_string(path)

	_sfx.set_muted(true)
	_sfx.set_sfx_volume(0.42)
	_sfx.set_music_volume(0.13)
	_check(FileAccess.file_exists(path), "设置已落盘到 user://settings.cfg")
	var st: Dictionary = _sfx.load_settings()
	_check(bool(st["muted"]), "读回：静音 = true")
	_check(absf(float(st["sfx_volume"]) - 0.42) < 0.001, "读回：音效 = 0.42")
	_check(absf(float(st["music_volume"]) - 0.13) < 0.001, "读回：音乐 = 0.13")

	# 脏配置：越界 / 字符串 / 非 bool 一律退默认，不能把总线推成 -inf 或 +∞ dB
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value("audio", "sfx_volume", 5.0)
	cfg.set_value("audio", "music_volume", "很响")
	cfg.set_value("audio", "muted", 7)
	cfg.save(path)
	st = _sfx.load_settings()
	_check(absf(float(st["sfx_volume"]) - SfxScript.DEFAULT_SFX_VOLUME) < 0.001,
		"越界音量退默认 5.0 → %.1f" % SfxScript.DEFAULT_SFX_VOLUME)
	_check(absf(float(st["music_volume"]) - SfxScript.DEFAULT_MUSIC_VOLUME) < 0.001,
		"非数字音量退默认 \"很响\" → %.1f" % SfxScript.DEFAULT_MUSIC_VOLUME)
	_check(not bool(st["muted"]), "非 bool 静音退默认 7 → false")

	# 无 audio 段的配置（比如别的模块以后写的设置）→ 三项全默认，不报错
	var cfg_nosec := ConfigFile.new()
	cfg_nosec.set_value("other", "x", 1)
	cfg_nosec.save(path)
	st = _sfx.load_settings()
	_check(not bool(st["muted"])
		and absf(float(st["sfx_volume"]) - SfxScript.DEFAULT_SFX_VOLUME) < 0.001
		and absf(float(st["music_volume"]) - SfxScript.DEFAULT_MUSIC_VOLUME) < 0.001,
		"没有 audio 段的配置 → 三项全默认")

	# 还原玩家原文件（或删掉测试造出来的那一份）
	if had:
		var w := FileAccess.open(path, FileAccess.WRITE)
		if w != null:
			w.store_string(backup)
			w.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(had == FileAccess.file_exists(path), "测试收尾：settings.cfg 已还原（原本%s）"
		% ("有" if had else "没有"))

	_sfx.set_muted(false, false)
	_sfx.set_sfx_volume(1.0, false)
	_sfx.set_music_volume(SfxScript.DEFAULT_MUSIC_VOLUME, false)


# ---------------- S12：音效小页（开始页入口 + 页面交互） ----------------
func _test_audio_page() -> void:
	var path: String = SfxScript.SETTINGS_PATH
	var had: bool = FileAccess.file_exists(path)
	var backup: String = ""
	if had:
		backup = FileAccess.get_file_as_string(path)

	# 1) 入口几何：与「退出程序」同一行右侧，不许压住别人、不许出屏
	var entry = _scene._start_child("AudioEntryBtn")
	var exit_btn = _scene._start_child("ExitButton")
	_check(entry != null and exit_btn != null, "开始页有「音效 ▸」入口与「退出程序」")
	if entry == null or exit_btn == null:
		return
	# 开始页入场动画会把每个子节点的 y 先 +14 再落回（_animate_start_page），
	# 而 S9 刚重放过一次 _show_start_page —— 量几何前必须等它收尾。
	var deadline: int = Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		if absf(entry.position.y - 598.0) < 0.5 and absf(exit_btn.position.y - 598.0) < 0.5 \
				and float(entry.modulate.a) > 0.999:
			break
		await process_frame
	var er: Rect2 = Rect2(entry.position, entry.size)
	var xr: Rect2 = Rect2(exit_btn.position, exit_btn.size)
	_check(absf(er.position.y - xr.position.y) < 0.5, "与「退出程序」同一行（y=%.0f）" % er.position.y)
	_check(er.position.x >= xr.end.x, "在「退出程序」右侧且不重叠（%.0f >= %.0f）"
		% [er.position.x, xr.end.x])
	_check(er.end.x <= 1152.0 and er.end.y <= 648.0, "入口在 1152×648 画面内（右下 %.0f,%.0f）"
		% [er.end.x, er.end.y])
	_check(not er.intersects(Rect2(Vector2(266, 246), Vector2(620, 210))),
		"不压设置卡（266,246~886,456）")

	# 2) 打开小页：以 root 为准回放一次
	_check(_scene._audio_page == null or not _scene._audio_page.visible, "小页默认隐藏")
	_scene.call("_open_audio_page")
	_check(_scene._audio_page != null and _scene._audio_page.visible, "_open_audio_page() 打开小页")
	var tg = _scene._audio_page.get_node_or_null("AudioCard/AudioMuteToggle")
	var spin = _scene._audio_page.get_node_or_null("AudioCard/SfxVolumeSpin")
	_check(tg != null and spin != null, "小页有静音开关与音效推子")
	if tg == null or spin == null:
		_scene.call("_close_audio_page")
		return

	_sfx.set_muted(false, false)
	_scene.call("_sync_audio_page")
	_check(not tg.button_pressed and String(tg.text).find("开") >= 0,
		"同步后开关为「开」（%s）" % String(tg.text))
	_check(int(round(spin.value)) == int(round(_sfx.sfx_volume() * 100.0)),
		"推子跟随 root 音量（%.0f）" % spin.value)

	# 3) 点开关：root 状态 / 总线 / 控件文案三处一起变
	tg.button_pressed = true          # 等价于点一下（toggled 会触发回调）
	_check(_sfx.is_muted(), "页面开关 → root 静音 = true")
	_check(AudioServer.is_bus_mute(_sfx.bus_index("SFX")), "页面开关 → SFX 总线静音")
	_check(String(tg.text).find("关") >= 0, "开关文案变「关」（%s）" % String(tg.text))
	_check(String(entry.text).find("静音") >= 0, "开始页入口文案变「静音」（%s）" % String(entry.text))

	# 4) 静音时「试听」只给提示，不出声
	_reset_stats()
	_scene.call("_on_audio_test_pressed")
	_check(_plays() == 0, "静音时试听不出声")

	# 5) 取消静音 + 推子：总线 dB 跟着变
	tg.button_pressed = false
	_check(not _sfx.is_muted(), "再点一次 → 取消静音")
	_reset_stats()
	_scene.call("_on_audio_test_pressed")
	_check(_plays() == 2, "试听连响两声（点击 + 化合物）")

	spin.value = 50
	_check(absf(_sfx.sfx_volume() - 0.5) < 0.001, "推动子 → root 音量 0.5")
	_check(absf(AudioServer.get_bus_volume_db(_sfx.bus_index("SFX")) - linear_to_db(0.5)) < 0.05,
		"推动子 → SFX 总线 %.2f dB" % AudioServer.get_bus_volume_db(_sfx.bus_index("SFX")))
	_check(String(_scene._audio_page.get_node("AudioTip").text).find("50%") >= 0,
		"提示行跟着写 50%%（%s）" % String(_scene._audio_page.get_node("AudioTip").text))

	# 6) 关闭：隐藏 + 落盘（推子是 persist=false，关闭时才写）
	FileAccess.open(path, FileAccess.WRITE).close()   # 先清空，确认关闭真的写了
	_scene.call("_close_audio_page")
	_check(not _scene._audio_page.visible, "关闭后小页隐藏")
	var st: Dictionary = _sfx.load_settings()
	_check(absf(float(st["sfx_volume"]) - 0.5) < 0.001, "关闭时把推子落盘（读回 0.5）")

	# 收尾：还原玩家设置 + 内存状态
	if had:
		var w := FileAccess.open(path, FileAccess.WRITE)
		if w != null:
			w.store_string(backup)
			w.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_sfx.set_sfx_volume(1.0, false)
	_sfx.set_muted(false, false)
	_scene.call("_sync_audio_page")


# ---------------- S11：边界（引擎零污染 / 不进指纹 / 无 autoload） ----------------
func _test_boundaries() -> void:
	# 1) 引擎层不许出现任何音频符号：规则层要能无渲染跑在联机主机上。
	#    这条最重要的作用是防「顺手在 GameManager 里 play() 一下」——
	#    那会让 headless 主机也去解码音频，还会把音频带进局面语义。
	var banned: Array = ["AudioStream", "AudioServer", "ui_sfx", "Sfx"]
	for rel in ["res://scripts/GameManager.gd", "res://scripts/net/NetSession.gd",
			"res://scripts/net/NetProtocol.gd", "res://scripts/net/ActionRouter.gd"]:
		var txt: String = FileAccess.get_file_as_string(rel)
		_check(txt.length() > 0, "%s 可读（%d 字节）" % [rel, txt.length()])
		var hits: Array = []
		for b in banned:
			if txt.find(String(b)) >= 0:
				hits.append(b)
		_check(hits.is_empty(), "%s 不含音频符号%s" % [rel, "" if hits.is_empty() else "：" + str(hits)])

	# 2) 音频不进局面：播几种音之后 state_hash 必须一字不变，快照里也不许有音频字段
	var gm = _scene.game_manager
	if gm != null:
		var h0: int = gm.state_hash()
		_sfx.play_click()
		_sfx.play_play()
		_sfx.play_blast()
		_sfx.play_error()
		_sfx.play_draw()
		_check(gm.state_hash() == h0, "播 5 种音效后 state_hash 不变（音频不进指纹）")
		var snap: Dictionary = gm.to_snapshot()
		var leak: Array = []
		for k in snap.keys():
			var key := String(k).to_lower()
			if key.find("sfx") >= 0 or key.find("audio") >= 0 or key.find("sound") >= 0:
				leak.append(k)
		_check(leak.is_empty(), "to_snapshot() 无音频字段%s" % ("" if leak.is_empty() else "：" + str(leak)))

	# 3) 音频没走 autoload（工程约定：模块在 GameUI._init 里 new，headless 无需额外清理）
	for n in ["Sfx", "Audio", "AudioManager", "SfxManager"]:
		_check(not ProjectSettings.has_setting("autoload/" + n),
			"autoload 里没有 %s（模块装配，不是单例）" % n)
