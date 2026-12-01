# ============================================================
# scripts/ui/ToolRow.gd
# 游戏页工具行：「重排 ⇅ / 音效 / 显示提示 / 帮助 / 退出游戏」五颗按钮的
# 样式接管 + 几何归一 + 「音效」节点的创建。
# 几何常量（TOOL_BTN_* / REORDER_BTN_W / SFX_BTN_LEFT / TOOL_ROW_HL_*）留在 root ——
# 测试直读 scene.TOOL_BTN_TOP 等，且 TouchMetrics 也读同一份。
#
# 由 tools/move_funcs.gd 从 scripts/GameUI.gd 机械搬运（Slice 3，纯搬运）。
# 约定：状态与常量留在 root，模块只经 _ui 读写；不缓存判定结果、不复制字段。
# ============================================================
extends RefCounted

var _ui = null


func _init(ui) -> void:
	_ui = ui


# -------- 搬运自 scripts/GameUI.gd 第 4221-4315 行 --------
# M2：状态栏右端 5 格 —— 重排 ⇅ / 音效 / 显示提示 / 帮助 / 退出游戏。
# 为什么不是「三颗按钮 + 簇外一颗」：目标稿 v7 右上角是一整簇等高同间距的格子，
# 「重排 ⇅」原先单飞在簇左边（736..848，与簇之间空一格）看着像掉队的孤儿。
# 现在它并进簇第 1 格，右三颗的 x 一分未变（856 / 972 / 1052），只有簇左界从 856 推到 700。
#
# 跳过格子也要占位：`_reorder_btn` 由 SidePanels 建（可能还没建 / 被释放），
# 但它的格子必须留在 700..776 —— 否则后面四颗整体左移，与常量算出的 x 对不上。
func _style_game_tool_buttons() -> void:
	if _ui.hint_button == null or _ui.help_btn == null or _ui.quit_button == null:
		return
	_ensure_sfx_button()
	# 几何归一：等高、同基线、等间距，右边界固定 → 五颗按钮不会再「各自为政」
	# 触屏档：高 48、间距 12、顶边 6（_tool_btn_*() 取运行时值，const 仍是桌面基准）
	var row: Array = [
		[_ui._reorder_btn, _ui.TOOL_BTN_W_REORDER, false, false],
		[_ui.sfx_btn, _ui.TOOL_BTN_W_SFX, true, false],
		[_ui.hint_button, _ui.TOOL_BTN_W_HINT, true, false],
		[_ui.help_btn, _ui.TOOL_BTN_W_HELP, false, false],
		[_ui.quit_button, _ui.TOOL_BTN_W_QUIT, false, true],
	]
	var x: float = _ui._tool_row_left()
	var h: float = _ui._tool_btn_h()
	var top: float = _ui._tool_btn_top()
	var gap: float = _ui._tool_btn_gap()
	for entry in row:
		var b = entry[0]
		var w: int = entry[1]
		if is_instance_valid(b):
			# 先刷样式（含字号）再定几何：字号会改变按钮的最小尺寸，若先设 size，
			# 它会被 clamp 到「旧字号」的 min —— 触屏档 48 切回桌面档时高度就僵在 ~40 回不到 32。
			_style_tool_btn(b, entry[2], entry[3])
			b.custom_minimum_size = Vector2(w, h)
			b.size = Vector2(w, h)
			b.position = Vector2(x, top)
		x += float(w) + gap
	# T0：按钮簇搬进状态栏后必须**画在深色底条之上**。
	# 底条 `StatusBar` 建在 ContentLayer 里（与静态节点同 z，靠树序压在上面），
	# 按钮若留在 GamePage 的静态树里就会被整条盖住、还点不到（底条 mouse_filter 是 STOP）。
	# 搬到 ContentLayer 末尾：既是层容器既有的约定（桌面小卡同理），也不依赖「谁先建」。
	_ensure_tool_buttons_on_top(row)


# 「音效」开关：M2 新增的第 2 格。惰性创建（幂等），交给本文件统一样式与几何。
# 语义：按下 = 有声（与 Sfx 的 _muted 相反），开态走 _style_tool_btn 的 toggle 蓝实底，
# 与「显示提示」同一套视觉语言 —— 玩家一眼能看出这个开关现在是开是关。
func _ensure_sfx_button() -> void:
	if is_instance_valid(_ui.sfx_btn):
		return
	var layer: Control = _ui._layer(0)
	if layer == null:
		return
	var b := Button.new()
	b.name = "SfxBtn"
	b.text = "音效"
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "音效开 / 关（桌面快捷键 M）"
	b.toggled.connect(_on_sfx_toggled)
	layer.add_child(b)
	_ui.sfx_btn = b
	_sync_sfx_button()


func _on_sfx_toggled(on: bool) -> void:
	_ui.set_sfx_muted(not on)
	# 打开时给一声（玩家能确认「刚才确实开了」）；关掉时总线已静音，不会响
	if on:
		_ui.ui_sfx.play_click()


# 唯一同步点：Sfx 的 _muted → 按钮的按下态。用 no_signal 回写，避免再次触发 toggled
func _sync_sfx_button() -> void:
	if not is_instance_valid(_ui.sfx_btn) or _ui.ui_sfx == null:
		return
	_ui.sfx_btn.set_pressed_no_signal(not _ui.ui_sfx.is_muted())
	_ui.sfx_btn.tooltip_text = "音效已关闭（点一下或按 M 恢复）" if _ui.ui_sfx.is_muted() \
		else "音效开 / 关（桌面快捷键 M）"


# 把五颗工具按钮挪到内容层末尾（幂等：已在该层就只做一次 move_child）。
# 位置是相对坐标，ContentLayer 是满屏零偏移的 Control，所以搬完几何不变。
func _ensure_tool_buttons_on_top(row: Array) -> void:
	var layer: Control = _ui._layer(0)
	if layer == null:
		return
	for entry in row:
		var b = entry[0]
		if not is_instance_valid(b):
			continue
		if b.get_parent() != layer:
			b.reparent(layer, false)
		layer.move_child(b, -1)


# 单颗工具按钮的四态样式（normal / hover / pressed / disabled / focus）
# is_toggle: toggle 按钮的 pressed 同时就是「ON」态 → 换成主题蓝实底
# danger:    半破坏性动作 → hover / pressed 走暖红
func _style_tool_btn(b: Button, is_toggle: bool, danger: bool) -> void:
	var normal = _ui._make_panel_style("button")
	b.add_theme_stylebox_override("normal", normal)

	# 悬停：提亮 + 主题蓝发光（参数与 _mkb 完全一致，见 P3「悬停时亮色发光」）
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.27, 0.38, 0.5, 1.0)
	hover.border_color = Color(0.55, 0.75, 0.95, 1.0)
	hover.shadow_color = Color(0.35, 0.55, 0.85, 0.55)
	hover.shadow_size = 6
	hover.shadow_offset = Vector2.ZERO
	b.add_theme_stylebox_override("hover", hover)

	# 按下：略暗（与 _mkb 同色）
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.12, 0.17, 0.23, 1.0)
	b.add_theme_stylebox_override("pressed", pressed)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.173, 0.243, 0.314, 0.35)
	b.add_theme_stylebox_override("disabled", disabled)

	# 焦点框置空：否则键盘/点击后会出现默认主题的蓝框，跳出「白卡 + 深蓝灰按钮」的画风
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	# 触屏只 +2（16 号）：按钮簇右界锁死 1136、单元格宽 108/72/84 是设计值，
	# 18 号的「退出游戏」最小宽 ≈ 92 会顶出右界（实测把整簇撑到 1144）。
	b.add_theme_font_size_override("font_size", _ui._touch_fs(14, 2))
	b.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))

	if is_toggle:
		# 开启态（toggle ON）：主题蓝实底 + 深蓝边 + 蓝光晕
		var on_style = _ui._make_panel_style("button")
		on_style.bg_color = _ui.START_C_ACCENT
		on_style.border_color = _ui.START_C_ACCENT_DARK
		on_style.shadow_color = Color(0.176, 0.478, 0.702, 0.45)
		on_style.shadow_size = 6
		on_style.shadow_offset = Vector2.ZERO
		b.add_theme_stylebox_override("pressed", on_style)
		# 开启态 + 悬停：只把蓝色提亮一档，别退回深蓝灰，否则「按着 + 移入」会闪一下
		var on_hover := on_style.duplicate() as StyleBoxFlat
		on_hover.bg_color = _ui.START_C_ACCENT.lightened(0.12)
		on_hover.border_color = _ui.START_C_ACCENT
		on_hover.shadow_color = Color(0.176, 0.478, 0.702, 0.6)
		on_hover.shadow_size = 8
		b.add_theme_stylebox_override("hover_pressed", on_hover)

	if danger:
		# 「退出游戏」= 结束本局进结算页：悬停转暖红（BORDER_WARN 与警告 toast 同色）
		var danger_hover := normal.duplicate() as StyleBoxFlat
		danger_hover.bg_color = Color(1.0, 0.953, 0.925, 1.0)
		danger_hover.border_color = _ui.BORDER_WARN
		danger_hover.shadow_color = Color(0.906, 0.298, 0.235, 0.45)
		danger_hover.shadow_size = 6
		danger_hover.shadow_offset = Vector2.ZERO
		b.add_theme_stylebox_override("hover", danger_hover)
		b.add_theme_color_override("font_hover_color", _ui.BORDER_WARN)
		# 按下也走暖色：否则「悬停红 → 按下又变蓝灰」会割裂
		var danger_pressed := danger_hover.duplicate() as StyleBoxFlat
		danger_pressed.bg_color = Color(0.996, 0.902, 0.882, 1.0)
		b.add_theme_stylebox_override("pressed", danger_pressed)
		b.add_theme_color_override("font_pressed_color", _ui.BORDER_WARN)

	_ui._attach_btn_motion(b)
