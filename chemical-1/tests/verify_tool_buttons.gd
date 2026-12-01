# 验证游戏页工具按钮（重排 ⇅ / 音效 / 显示提示 / 帮助 / 退出游戏）的美术统一 —— 方案 A + B1：
#   1) 样式接管：不再画引擎默认主题（normal / hover / pressed / disabled / focus 全自定义）
#   2) 语义态：提示 toggle 的「开」= 主题蓝实底（原来开/关长得一模一样）；
#      音效 toggle 同理（按下 = 有声）；退出按钮只把 hover / pressed 转暖红，静止态仍与其它按钮同色
#   3) 几何归一：等高 36、同基线 y=12（状态栏内）、间距 8、右边界对齐 x=1136；
#      M2 起整簇 5 格（重排 ⇅ 76 / 音效 64 / 提示 108 / 帮助 72 / 退出 84），左界 700
#   4) 教程第零关「按钮区」高亮框完整包住五颗按钮，且与常量同源
#   5) 悬停缩放：pivot 居中 + 1.05（与 _mkb 共用 _attach_btn_motion）
#   6) 「音效」开关与 Sfx 的静音状态双向同源（按钮 / M 键 / 开始页设置卡三个入口）
extends SceneTree

const STATES := ["normal", "hover", "pressed", "disabled"]
const NORMAL_BG := Color(0.173, 0.243, 0.314, 1.0)   # #2C3E50，与出牌按钮同源

var fails: int = 0


func _init():
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


# headless 下不能用 create_timer（无帧推进），统一轮询 is_running()
func _wait_meta_tween(node: Node, key: String) -> void:
	var tw = node.get_meta(key, false)
	var guard: int = 0
	while tw is Tween and tw.is_valid() and tw.is_running() and guard < 600:
		await process_frame
		guard += 1


# M2：状态栏右端五格，顺序即视觉顺序（左 → 右）
func _entries(scene) -> Array:
	return [
		["重排 ⇅", scene._reorder_btn],
		["音效", scene.sfx_btn],
		["显示提示", scene.hint_button],
		["帮助", scene.help_btn],
		["退出游戏", scene.quit_button],
	]


func _run():
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_bind(scene)
	_test_style_override(scene)
	_test_hover_glow(scene)
	_test_semantic_states(scene)
	_test_geometry(scene)
	_test_row_clearance(scene)
	_test_render_order(scene)
	_test_entry_chain(scene)
	_test_sfx_toggle(scene)
	_test_tutorial_rect(scene)
	await _test_motion(scene)

	if fails == 0:
		print("ALL TOOL BUTTON TESTS PASSED")
	else:
		print("%d TOOL BUTTON TESTS FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. 绑定 ----------------
func _test_bind(scene) -> void:
	_check(scene.hint_button is Button, "显示提示按钮已绑定")
	_check(scene.help_btn is Button, "帮助按钮已绑定")
	_check(scene.quit_button is Button, "退出游戏按钮已绑定")
	_check(scene.hint_button.name == "HintButton" and scene.help_btn.name == "HelpBtn"
			and scene.quit_button.name == "QuitButton",
		"仍是 Main.tscn 的原节点（样式接管没有重建控件，信号不受影响）")
	_check(scene.sfx_btn is Button and scene.sfx_btn.name == "SfxBtn",
		"「音效」按钮已创建（M2：代码生成，SfxBtn）")
	_check(scene._reorder_btn is Button and scene._reorder_btn.name == "HandReorderBtn",
		"「重排 ⇅」按钮已创建（原「按序 ⇅」，M2 并入状态栏簇第 1 格）")


# ---------------- 2. 样式接管 ----------------
func _test_style_override(scene) -> void:
	var base_bg: Color = scene._make_panel_style("button").bg_color
	_check(base_bg.is_equal_approx(NORMAL_BG), "基准底色 = 出牌按钮的深蓝灰 #2C3E50")
	for pair in _entries(scene):
		var nm: String = pair[0]
		var b: Button = pair[1]
		var n = b.get_theme_stylebox("normal")
		_check(n is StyleBoxFlat, "%s：normal 是自定义 StyleBoxFlat（不再是引擎默认主题）" % nm)
		if n is StyleBoxFlat:
			_check(n.bg_color.is_equal_approx(base_bg), "%s：底色与出牌按钮同源 %s" % [nm, str(n.bg_color)])
			_check(n.corner_radius_top_left == scene.BUTTON_RADIUS,
				"%s：圆角 = BUTTON_RADIUS(%d)（默认主题是 4）" % [nm, scene.BUTTON_RADIUS])
			_check(n.border_width_left == scene.BORDER_W, "%s：1px 描边（默认主题没有）" % nm)
			_check(n.shadow_size == scene.SHADOW_SIZE,
				"%s：软投影与卡片同参(%d)" % [nm, scene.SHADOW_SIZE])
		# 只改 normal 会让 hover / pressed 落回引擎默认主题 → 逐态检查
		for st in STATES:
			var sb = b.get_theme_stylebox(st)
			_check(sb is StyleBoxFlat, "%s：%s 已接管" % [nm, st])
			if sb is StyleBoxFlat:
				_check(sb.corner_radius_top_left == scene.BUTTON_RADIUS,
					"%s：%s 圆角与 normal 一致" % [nm, st])
		_check(b.get_theme_stylebox("focus") is StyleBoxEmpty, "%s：focus 置空（无默认焦点环）" % nm)
		_check(b.get_theme_font_size("font_size") == 14,
			"%s：字号 14（实际 %d）" % [nm, b.get_theme_font_size("font_size")])
		_check(b.get_theme_color("font_color").is_equal_approx(Color(1, 1, 1, 1)), "%s：字色白" % nm)
		var d = b.get_theme_stylebox("disabled")
		_check(d is StyleBoxFlat and d.bg_color.a < 0.5, "%s：禁用态半透明" % nm)


# ---------------- 3. 悬停光晕（提亮 + 蓝光） ----------------
func _test_hover_glow(scene) -> void:
	for pair in [["显示提示", scene.hint_button], ["帮助", scene.help_btn]]:
		var nm: String = pair[0]
		var b: Button = pair[1]
		var h = b.get_theme_stylebox("hover")
		_check(h is StyleBoxFlat, "%s：hover 是 StyleBoxFlat" % nm)
		if not (h is StyleBoxFlat):
			continue
		_check(h.bg_color.is_equal_approx(Color(0.27, 0.38, 0.5, 1.0)),
			"%s：hover 底色与出牌按钮完全一致" % nm)
		_check(h.border_color.is_equal_approx(Color(0.55, 0.75, 0.95, 1.0)), "%s：hover 边框提亮" % nm)
		_check(h.shadow_color.a >= 0.5 and h.shadow_size == 6, "%s：hover 有蓝色光晕（尺寸 6）" % nm)
		_check(not h.bg_color.is_equal_approx(b.get_theme_stylebox("normal").bg_color),
			"%s：hover 与 normal 有区分" % nm)


# ---------------- 4. 语义态（toggle 开 / 破坏性悬停） ----------------
func _test_semantic_states(scene) -> void:
	# —— 显示提示：toggle，pressed 就是「开」态 ——
	var hb = scene.hint_button
	_check(hb.toggle_mode, "显示提示仍是 toggle 按钮")
	var on_sb = hb.get_theme_stylebox("pressed")
	_check(on_sb is StyleBoxFlat, "提示：pressed（开启态）是 StyleBoxFlat")
	if on_sb is StyleBoxFlat:
		_check(on_sb.bg_color.is_equal_approx(scene.START_C_ACCENT),
			"提示：开启态 = 主题蓝实底 %s（原来开/关不可辨）" % str(on_sb.bg_color))
		_check(not on_sb.bg_color.is_equal_approx(hb.get_theme_stylebox("normal").bg_color),
			"提示：开 / 关两态可辨")
	var on_hover = hb.get_theme_stylebox("hover_pressed")
	_check(on_hover is StyleBoxFlat, "提示：hover_pressed（开着再悬停）已接管")
	if on_hover is StyleBoxFlat and on_sb is StyleBoxFlat:
		_check(on_hover.bg_color.v > on_sb.bg_color.v,
			"提示：开着再悬停只把蓝色提亮一档（不会闪回深蓝灰）")
	# 引擎默认主题的 Button 只列了 5 档，但「toggle 开着 + 悬停」确实走 DRAW_HOVER_PRESSED，
	# 用一颗探针按钮把这件事钉住 —— 否则上面那条 override 可能是永远不会被用到的死代码
	var probe := Button.new()
	probe.toggle_mode = true
	root.add_child(probe)
	probe.notification(Control.NOTIFICATION_MOUSE_ENTER)
	probe.set_pressed_no_signal(true)
	_check(probe.get_draw_mode() == 4,
		"引擎在「开着 + 悬停」时走 DRAW_HOVER_PRESSED(4)（实际 %d）" % probe.get_draw_mode())
	probe.queue_free()

	# —— 退出游戏：只有 hover / pressed 转暖红 ——
	var qb = scene.quit_button
	var qh = qb.get_theme_stylebox("hover")
	_check(qh is StyleBoxFlat and qh.border_color.is_equal_approx(scene.BORDER_WARN),
		"退出按钮：hover 边框 = 警告红")
	_check(qb.get_theme_color("font_hover_color").is_equal_approx(scene.BORDER_WARN),
		"退出按钮：hover 字色 = 警告红")
	var qp = qb.get_theme_stylebox("pressed")
	_check(qp is StyleBoxFlat and qp.border_color.is_equal_approx(scene.BORDER_WARN),
		"退出按钮：pressed 也是暖色（不会悬停红 → 按下又变蓝灰）")
	var qn = qb.get_theme_stylebox("normal")
	_check(qn is StyleBoxFlat and qn.bg_color.is_equal_approx(NORMAL_BG),
		"退出按钮：静止态仍与其它按钮同色（只有悬停才警示）")

	# —— 帮助按钮不误伤 ——
	_check(scene.help_btn.get_theme_color("font_hover_color").is_equal_approx(Color(1, 1, 1, 1)),
		"帮助按钮：hover 仍是白字（暖红只给退出）")


# ---------------- 5. 几何归一 ----------------
func _test_geometry(scene) -> void:
	var rb = scene._reorder_btn
	var sb = scene.sfx_btn
	var hb = scene.hint_button
	var hh = scene.help_btn
	var qb = scene.quit_button
	var h: int = scene.TOOL_BTN_H
	_check(rb.size.is_equal_approx(Vector2(scene.TOOL_BTN_W_REORDER, h)),
		"重排 ⇅ %d×%d（实际 %s）" % [scene.TOOL_BTN_W_REORDER, h, str(rb.size)])
	_check(sb.size.is_equal_approx(Vector2(scene.TOOL_BTN_W_SFX, h)),
		"音效 %d×%d（实际 %s）" % [scene.TOOL_BTN_W_SFX, h, str(sb.size)])
	_check(hb.size.is_equal_approx(Vector2(scene.TOOL_BTN_W_HINT, h)),
		"提示 %d×%d（实际 %s）" % [scene.TOOL_BTN_W_HINT, h, str(hb.size)])
	_check(hh.size.is_equal_approx(Vector2(scene.TOOL_BTN_W_HELP, h)),
		"帮助 %d×%d（实际 %s）" % [scene.TOOL_BTN_W_HELP, h, str(hh.size)])
	_check(qb.size.is_equal_approx(Vector2(scene.TOOL_BTN_W_QUIT, h)),
		"退出 %d×%d（实际 %s）" % [scene.TOOL_BTN_W_QUIT, h, str(qb.size)])
	_check(rb.position.y == scene.TOOL_BTN_TOP and sb.position.y == scene.TOOL_BTN_TOP
			and hb.position.y == scene.TOOL_BTN_TOP and hh.position.y == scene.TOOL_BTN_TOP
			and qb.position.y == scene.TOOL_BTN_TOP,
		"五颗按钮同一基线 y=%d（状态栏内垂直居中）" % scene.TOOL_BTN_TOP)
	# 逐个核对相邻间距：任一格宽变了、或谁插队了，都会在这里被抓到
	var chain := [
		["重排 ⇅", rb], ["音效", sb], ["显示提示", hb], ["帮助", hh], ["退出游戏", qb],
	]
	for i in range(chain.size() - 1):
		var a: Button = chain[i][1]
		var b: Button = chain[i + 1][1]
		_check(is_equal_approx(b.position.x, a.position.x + a.size.x + scene.TOOL_BTN_GAP),
			"%s→%s 间距 %d（实际 %.0f）"
				% [chain[i][0], chain[i + 1][0], scene.TOOL_BTN_GAP,
					b.position.x - a.position.x - a.size.x])
	_check(is_equal_approx(qb.position.x + qb.size.x, scene.TOOL_BTN_RIGHT),
		"右边界对齐 x=%d（画布 1152 留 16px）" % scene.TOOL_BTN_RIGHT)
	_check(is_equal_approx(rb.position.x, scene.TOOL_ROW_LEFT),
		"整簇左界 = TOOL_ROW_LEFT(%d)（实际 %.0f）" % [scene.TOOL_ROW_LEFT, rb.position.x])
	_check(hb.text == "显示提示" and hh.text == "帮助" and qb.text == "退出游戏"
			and rb.text == "重排 ⇅" and sb.text == "音效",
		"文本未被改写（只动样式和几何）")


# ---------------- 6. 与相邻区块不重叠 ----------------
# T0 起这条工具行在**顶部状态栏右端**（底部那一条 y 558..590 已让给手牌带）：
# 位置约束从「夹在信息栏与出牌区之间」改成「整簇落在 0..60 的状态栏内、不吃状态栏文字」。
# M2 起整簇 5 格（重排 ⇅ 打头）—— bbox 必须从第 1 格算起，否则「重排 / 音效」没人管。
func _test_row_clearance(scene) -> void:
	var rb = scene._reorder_btn
	var qb = scene.quit_button
	var row := Rect2(rb.position,
			Vector2(qb.position.x + qb.size.x - rb.position.x, rb.size.y))
	print("  工具按钮簇 bbox = %s" % str(row))
	var bar := Rect2(Vector2.ZERO, Vector2(1152, 60))
	_check(bar.encloses(row), "工具按钮簇完全落在状态栏内（%s ⊆ %s）" % [str(row), str(bar)])
	_check(row.position.y >= 4.0 and row.end.y <= 56.0,
		"簇上下各留 ≥4px 呼吸（%.0f .. %.0f）" % [row.position.y, row.end.y])

	var lbl: Label = scene.status_bar_label
	_check(lbl != null, "状态栏文字节点存在")
	if lbl != null:
		var lr := Rect2(lbl.position, lbl.size)
		_check(not row.intersects(lr), "按钮簇不压状态栏文字（%s vs %s）" % [str(row), str(lr)])
		_check(row.position.x >= lr.end.x,
			"按钮簇在文字右侧（gap %.0f）" % (row.position.x - lr.end.x))

	var info := Rect2(scene.card_info_label.position, scene.card_info_label.size)
	var actions := Rect2(scene.action_panel.position, scene.action_panel.size)
	var hand := Rect2(scene.hand_container.position, scene.hand_container.size)
	_check(not row.intersects(info), "工具按钮簇不压提示条")
	_check(not row.intersects(actions), "工具按钮簇不压操作面板列")
	_check(not row.intersects(hand), "工具按钮簇不压手牌带")
	_check(Rect2(Vector2.ZERO, scene.game_page.size).encloses(row), "工具按钮簇完全在 GamePage 内")


# ---------------- 6.5 叠放顺序（T0：搬进状态栏后必须画在底条之上） ----------------
# 状态栏底条是 ContentLayer 里的一整条 ColorRect（1152×60，mouse_filter 默认 STOP）。
# ContentLayer 与静态节点同 z、靠树序压在上面 —— 按钮若留在 GamePage 静态树里，
# 就会被底条整个盖住（看不见），点击也先落到底条上（点不到）。几何断言查不出这种事，
# 所以这里直接断言「同一层 + 树序在底条之后」。
func _test_render_order(scene) -> void:
	var layer: Control = scene.get_node_or_null("GamePage/ContentLayer")
	_check(layer != null, "ContentLayer 已建")
	if layer == null:
		return
	var bar: Node = layer.get_node_or_null("StatusBar")
	_check(bar != null, "状态栏底条命名为 StatusBar")
	if bar == null:
		return
	var bar_idx: int = bar.get_index()
	for pair in _entries(scene):
		var nm: String = pair[0]
		var b: Button = pair[1]
		_check(b.get_parent() == layer, "%s 挂在 ContentLayer（与底条同层，才会按树序叠）" % nm)
		if b.get_parent() == layer:
			_check(b.get_index() > bar_idx,
				"%s 的树序 %d 在底条 %d 之后（画得出来、点得到）"
					% [nm, b.get_index(), bar_idx])
		# 底条不吃按钮的点击：按钮自己必须是可点状态
		_check(b.mouse_filter == Control.MOUSE_FILTER_STOP, "%s 本体可收点击" % nm)


# ---------------- 7. 五格链：重排 ⇅ → 音效 → 提示 → 帮助 → 退出 ----------------
# M2 的验收点：五格整整齐齐排成一簇（等高 / 同基线 / 等间距 / 右界锁死），
# 且「重排 ⇅」默认置灰（自动排列模式下没有「恢复自动排序」可言），而不是时有时无。
func _test_entry_chain(scene) -> void:
	var rb = scene._reorder_btn
	_check(rb is Button, "「重排 ⇅」按钮已创建")
	if not (rb is Button):
		return
	_check(rb.size.is_equal_approx(Vector2(scene.TOOL_BTN_W_REORDER, scene.TOOL_BTN_H)),
		"重排 ⇅ 与其余四格等高 %d×%d（实际 %s）"
			% [scene.TOOL_BTN_W_REORDER, scene.TOOL_BTN_H, str(rb.size)])
	_check(rb.position.y == scene.TOOL_BTN_TOP,
		"重排 ⇅ 与工具行同一基线 y=%d" % scene.TOOL_BTN_TOP)
	_check(is_equal_approx(rb.position.x, scene.REORDER_BTN_LEFT),
		"重排 ⇅ 左界 = REORDER_BTN_LEFT(%d)（实际 %.0f）"
			% [scene.REORDER_BTN_LEFT, rb.position.x])
	_check(rb.visible, "重排 ⇅ 常驻可见（M2：五格不随模式增减，整簇不会左右跳）")
	_check(rb.disabled, "重排 ⇅ 默认置灰（自动排列模式下无处可「恢复」）")
	_check(rb.tooltip_text != "", "重排 ⇅ 有 tooltip 说明何时可用")
	_check(scene._reorder_btn.get_parent() == scene.get_node_or_null("GamePage/ContentLayer"),
		"重排 ⇅ 也在 ContentLayer（与底条同层，才画得出来、点得到）")


# ---------------- 7.5 「音效」开关与 Sfx 双向同源 ----------------
# 三个入口（游戏页按钮 / M 键 / 开始页设置卡）改完都只落到 _sync_audio_page()；
# 这里逐条走一遍，确保按钮的按下态不会停在旧值，也确保按下去真的改了 Sfx。
func _test_sfx_toggle(scene) -> void:
	var sb = scene.sfx_btn
	_check(sb is Button, "「音效」按钮已创建")
	if not (sb is Button):
		return
	_check(sb.toggle_mode, "音效是 toggle 按钮（开 / 关两态可辨）")
	# 语义：按下 = 有声（蓝实底 = 开），与「显示提示」蓝实底 = 正在提示同一套语言。
	# user://settings.cfg 跨运行持久，上一次跑留下的静音态会带进来 —— 先归一到「有声」再断言，
	# 且这一个回合的收尾也停在「有声」，不会把脏状态写给下一次。
	if scene.ui_sfx.is_muted():
		scene.ui_sfx.set_muted(false, false)
		scene._sync_sfx_button()
	_check(not scene.ui_sfx.is_muted() and sb.button_pressed,
		"归一到有声后按钮同步为蓝实底（pressed=%s muted=%s）"
			% [str(sb.button_pressed), str(scene.ui_sfx.is_muted())])
	_check(sb.get_theme_stylebox("pressed").bg_color.is_equal_approx(scene.START_C_ACCENT),
		"音效开态 = 主题蓝实底（与「显示提示」同一套语义）")

	# ① 点一下按钮（按下态翻成「关」）→ Sfx 静音
	sb.button_pressed = false
	_check(scene.ui_sfx.is_muted(), "点一下按钮 → Sfx 真的静音了")
	_check(sb.tooltip_text.find("静音") >= 0 or sb.tooltip_text.find("关闭") >= 0,
		"静音后 tooltip 提示怎么恢复（%s）" % sb.tooltip_text)

	# ② M 键那条链（_toggle_mute_with_hint → _sync_audio_page → 按钮回写）→ 按钮跟着回到「开」
	scene._toggle_mute_with_hint()
	_check(not scene.ui_sfx.is_muted(), "M 键恢复有声")
	_check(sb.button_pressed, "M 键恢复后按钮自动回到蓝实底（不再停在静音态）")

	# ③ 再拨一轮：开关可反复拨，按钮 / Sfx 不脱节
	sb.button_pressed = false
	_check(scene.ui_sfx.is_muted(), "再点一次又静音（开关可反复拨）")
	sb.button_pressed = true
	_check(not scene.ui_sfx.is_muted(), "按回开态 → Sfx 同步取消静音")
	_check(not scene.ui_sfx.is_muted() and sb.button_pressed,
		"按钮与 Sfx 状态一致（pressed=%s muted=%s）"
			% [str(sb.button_pressed), str(scene.ui_sfx.is_muted())])


# ---------------- 8. 教程高亮框跟着走 ----------------
func _test_tutorial_rect(scene) -> void:
	var steps: Array = scene._level0_ui_steps()
	_check(steps.size() == 6, "教程第零关仍是 6 步（实际 %d）" % steps.size())
	var box := Rect2()
	var found := false
	for s in steps:
		if s.get("target", "") == "quit_button":
			box = Rect2(s["pos"], s["size"])
			found = true
			break
	_check(found, "教程第零关有「按钮区」步骤")
	if not found:
		return
	print("  教程高亮框 = %s" % str(box))
	for pair in _entries(scene):
		var nm: String = pair[0]
		var b: Button = pair[1]
		var r := Rect2(b.position, b.size)
		_check(box.encloses(r), "高亮框完整包住 %s %s" % [nm, str(r)])
	var row := Rect2(Vector2(scene.TOOL_ROW_LEFT, scene.TOOL_BTN_TOP),
			Vector2(scene.TOOL_BTN_RIGHT - scene.TOOL_ROW_LEFT, scene.TOOL_BTN_H))
	_check(box.encloses(row), "高亮框包住整条工具行（左右各留 6px 余量）")
	_check(is_equal_approx(box.position.x, scene.TOOL_ROW_LEFT - scene.TOOL_ROW_HL_PAD)
			and is_equal_approx(box.position.y, scene.TOOL_BTN_TOP - scene.TOOL_ROW_HL_PAD)
			and is_equal_approx(box.size.x, scene.TOOL_ROW_HL_SIZE.x)
			and is_equal_approx(box.size.y, scene.TOOL_ROW_HL_SIZE.y),
		"高亮框与 TOOL_ROW_HL_* 常量同源（改几何不会漏改教程）")


# ---------------- 9. 悬停缩放 ----------------
func _test_motion(scene) -> void:
	var b = scene.help_btn
	_check(b.pivot_offset.is_equal_approx(b.size * 0.5),
		"工具按钮 pivot 居中（pivot=%s size=%s）" % [str(b.pivot_offset), str(b.size)])
	_check(b.mouse_entered.get_connections().size() > 0, "工具按钮已接入悬停缩放")
	_check(b.button_down.get_connections().size() > 0, "工具按钮已接入按下缩放")

	scene._on_button_hover_scale(b, true)
	await _wait_meta_tween(b, "btn_scale_tween")
	_check(abs(b.scale.x - scene.BUTTON_HOVER_SCALE) < 0.01,
		"悬停放大到 %.2f（实际 %.2f）" % [scene.BUTTON_HOVER_SCALE, b.scale.x])
	_check(abs(b.scale.y - b.scale.x) < 0.001, "缩放等比（x = y）")

	scene._on_button_hover_scale(b, false)
	await _wait_meta_tween(b, "btn_scale_tween")
	_check(abs(b.scale.x - 1.0) < 0.01, "移出后回落到 1.0（实际 %.2f）" % b.scale.x)

