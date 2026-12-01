# ============================================================
# pages/AudioPage.gd
# 音效小页（D25）：开始页「音效 ▸」→ 静音开关 / 两条推子 / 试听 → 完成。
#
# 为什么单独一页而不是塞进设置卡：设置卡（620×210）已经排到 y=170 的摘要行，
# P10 时加第 4 个开关就把「开始游戏」挤出卡外了；音效有 3 个控件 + 试听，
# 硬塞必然再踩一次。
# 为什么不动游戏页：状态栏 60px、工具行三按钮的几何被 5 套测试锁死，
# 音频的常驻入口只做「M 键 + 开始页小页」两种。
#
# 约定同 SuppRulesPage / ModePage：状态存在本模块（D25.1 起：静音 / 两条推子都在
# scripts/ui/Sfx.gd，本页只经 ui_sfx 的取值接口读），真正的总线操作也全在 Sfx.gd。
# 为什么小页节点 _page 也搬进来：root 只 connect 一下「音效 ▸」按钮，从不读它，
# 留在 GameUI 就是一条「声明了没处用」的变量（实机 review 反馈⑤）。
# ============================================================
extends RefCounted

var _ui = null
var _page: Control = null       # 开始页里的「音效 ▸」小页（_build_audio_page 建一次）
# 回写控件时的重入闸：给 toggle 赋 button_pressed、给 SpinBox 赋 value 都会
# 触发 toggled / value_changed，不挡住就会「sync → 回调 → sync」递归。
var _syncing: bool = false


func _init(ui) -> void:
	_ui = ui


# 小页节点（TouchMetrics 要遍历所有页面统一缩放，测试要直接查控件）
func page() -> Control:
	return _page if is_instance_valid(_page) else null


func _build_audio_page() -> void:
	var page := Control.new()
	page.name = "AudioPage"
	page.visible = false
	page.mouse_filter = Control.MOUSE_FILTER_STOP
	_ui.start_page.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page = page
	_ui._page_bg_into(page, "AudioBg", "AudioBand")

	var back = _ui._page_ghost_btn("‹ 返回", _close_audio_page, Vector2(140, 34), "AudioBackBtn", 15)
	back.position = Vector2(46, 34)
	page.add_child(back)

	var title = _ui._start_label("音效", 34, _ui.START_C_TITLE, HORIZONTAL_ALIGNMENT_CENTER)
	title.name = "AudioTitle"
	title.position = Vector2(0, 62)
	title.size = Vector2(1152, 46)
	page.add_child(title)

	var sub = _ui._start_label("设置会自动保存到本机；桌面按 M 键可随时静音（游戏页同样有效）",
		_ui.START_FS_META, _ui.START_C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	sub.name = "AudioSubtitle"
	sub.position = Vector2(0, 110)
	sub.size = Vector2(1152, 20)
	page.add_child(sub)

	var card := Panel.new()
	card.name = "AudioCard"
	card.position = Vector2(266, 160)
	card.size = Vector2(620, 200)
	var cs = _ui._make_panel_style("card")
	cs.bg_color = Color(1, 1, 1, 0.96)
	card.add_theme_stylebox_override("panel", cs)
	page.add_child(card)

	# 静音开关：整层关（SFX / UI / Music 三条总线一起），一行说明随状态改写
	var tg = _ui._start_make_toggle("AudioMuteToggle", "音效 · 开", Vector2(32, 22))
	tg.custom_minimum_size = Vector2(300, 34)
	tg.size = Vector2(300, 34)
	tg.add_theme_font_size_override("font_size", 16)
	tg.tooltip_text = "关闭后所有音效静音（含按钮 / 悬停 / 族炸）；桌面可按 M 键快速切换"
	tg.toggled.connect(_on_mute_toggled)
	card.add_child(tg)

	var hint = _ui._start_label("", 13, _ui.START_C_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	hint.name = "AudioMuteHint"
	hint.position = Vector2(32, 66)
	hint.size = Vector2(556, 18)
	card.add_child(hint)

	# 音效推子（0~100）：线性 → dB 的换算在 Sfx._apply_volumes()
	card.add_child(_ui._start_setting_label("SfxVolumeLabel", "音效音量", Vector2(32, 100)))
	var sfx_spin: SpinBox = _ui._start_make_spin(0, 100, 80, "SfxVolumeSpin")
	sfx_spin.position = Vector2(300, 94)
	sfx_spin.size = Vector2(150, 38)
	sfx_spin.step = 5
	sfx_spin.value_changed.connect(_on_sfx_volume_changed)
	card.add_child(sfx_spin)

	# 音乐推子：BGM 还没接入，但总线已经在跑，先把推子摆出来（禁用）
	card.add_child(_ui._start_setting_label("MusicVolumeLabel", "音乐音量", Vector2(32, 148)))
	var music_spin: SpinBox = _ui._start_make_spin(0, 100, 70, "MusicVolumeSpin")
	music_spin.position = Vector2(300, 142)
	music_spin.size = Vector2(150, 38)
	music_spin.step = 5
	music_spin.editable = false
	music_spin.tooltip_text = "BGM 尚未接入：这条推子控制预留的 Music 总线"
	music_spin.value_changed.connect(_on_music_volume_changed)
	card.add_child(music_spin)

	var test = _ui._page_ghost_btn("试听", _on_audio_test_pressed, Vector2(120, 34), "AudioTestBtn", 15)
	test.position = Vector2(466, 94)
	card.add_child(test)

	var music_tip = _ui._start_label("BGM 未接入\n总线已预留", 12,
		_ui.START_C_MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	music_tip.name = "MusicVolumeTip"
	music_tip.position = Vector2(466, 142)
	music_tip.size = Vector2(122, 40)
	card.add_child(music_tip)

	var tip = _ui._start_label("", _ui.START_FS_META, _ui.START_C_ACCENT, HORIZONTAL_ALIGNMENT_LEFT)
	tip.name = "AudioTip"
	tip.position = Vector2(46, 372)
	tip.size = Vector2(1060, 44)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(tip)

	var done = _ui._page_primary_btn("完成", _close_audio_page, Vector2(260, 44), "AudioDoneBtn", 20)
	done.position = Vector2(846, 566)
	page.add_child(done)

	_sync_audio_page()

# 唯一同步点：Sfx 里的值 → 页面控件 / 入口文案 / 提示行。任何一处改音量或静音后都只调这一个函数，
# 避免「开关开了但页面还写着关」。
func _sync_audio_page() -> void:
	# M2：游戏页状态栏的「音效」开关也挂在同一条链上 —— M 键 / 开始页设置卡 /
	# 游戏页按钮三个入口改完都只落到这里，游戏页那颗按钮因此不会停在旧状态。
	# 放在 page() 判空之前：没进过音频设置页时 page() 是 null，但游戏页按钮照样要同步。
	_ui._sync_sfx_button()
	if page() == null:
		return
	_syncing = true
	var muted: bool = _ui.ui_sfx.is_muted()

	var tg = _page.get_node_or_null("AudioCard/AudioMuteToggle")
	if tg:
		tg.button_pressed = muted
		tg.text = "音效 · 关" if muted else "音效 · 开"

	var hint = _page.get_node_or_null("AudioCard/AudioMuteHint")
	if hint:
		hint.text = "已静音：所有音效都不播放（再按一次开关或 M 键恢复）" if muted \
			else "关闭后所有音效静音；音量与开关都会自动保存"
		hint.add_theme_color_override("font_color",
			_ui.START_C_ACCENT if muted else _ui.START_C_MUTED)

	var sfx_spin = _page.get_node_or_null("AudioCard/SfxVolumeSpin")
	if sfx_spin:
		sfx_spin.value = round(_ui.ui_sfx.sfx_volume() * 100.0)
	var music_spin = _page.get_node_or_null("AudioCard/MusicVolumeSpin")
	if music_spin:
		music_spin.value = round(_ui.ui_sfx.music_volume() * 100.0)

	# 开始页入口文案跟着静音走：玩家在开始页就能看出「现在是静音的」
	var entry = _ui._start_child("AudioEntryBtn")
	if entry:
		entry.text = "音效 · 静音 ▸" if muted else "音效 ▸"

	var tip = _page.get_node_or_null("AudioTip")
	if tip:
		tip.text = "音效总线 %d%%　｜　音乐总线 %d%%　｜　存档 user://settings.cfg" % [
			int(round(_ui.ui_sfx.sfx_volume() * 100.0)),
			int(round(_ui.ui_sfx.music_volume() * 100.0))]
	_syncing = false


# -------- 交互回调 --------
func _on_mute_toggled(on: bool) -> void:
	if _syncing:
		return
	_ui.ui_sfx.set_muted(on)          # 这个立刻落盘：静音是最需要「记住」的一项
	# 打开时给一声（玩家能确认「刚才确实开了」）；关掉时总线已静音，不会响
	_ui.ui_sfx.play_click()
	_sync_audio_page()


# 推子拖动不落盘（一拖几十次写盘没必要），关闭页面时统一 save_settings()
func _on_sfx_volume_changed(v: float) -> void:
	if _syncing:
		return
	_ui.ui_sfx.set_sfx_volume(float(v) / 100.0, false)
	_ui.ui_sfx.play("click", {"gain_db": -12.0})   # 轻反馈：按一下就知道音量变了
	_sync_audio_page()


func _on_music_volume_changed(v: float) -> void:
	if _syncing:
		return
	_ui.ui_sfx.set_music_volume(float(v) / 100.0, false)
	_sync_audio_page()


func _on_audio_test_pressed() -> void:
	if _ui.ui_sfx.is_muted():
		_ui._start_flash_rule_hint("音效已静音：先打开上方的「音效」开关再试听")
		return
	_ui.ui_sfx.play_click()
	_ui.ui_sfx.play_compound()


# -------- 进出 --------
func _open_audio_page() -> void:
	if page() == null:
		return
	_sync_audio_page()     # 以 Sfx 的当前值为准重放一次（M 键可能在页面外改过静音）
	_page.visible = true


func _close_audio_page() -> void:
	if page() == null:
		return
	if not _page.visible:
		return                     # 本来就没开：别写盘（开机 _show_start_page 会调到这里）
	_page.visible = false
	_ui.ui_sfx.save_settings()     # 推子在这里统一落盘
