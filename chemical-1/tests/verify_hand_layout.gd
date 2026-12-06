# 验证手牌重叠布局：尺寸、居中、重叠步长、悬停上浮
extends SceneTree

const CardDatabaseScript = preload("res://scripts/CardDatabase.gd")
const CardDataScript = preload("res://scripts/CardData.gd")
# 牌桌框 / 出牌槽几何的唯一真源（M1 起小卡不再写死 20..600）
const LayoutScript = preload("res://scripts/ui/Layout.gd")

var fails: int = 0

func _init():
	call_deferred("_run")

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)

func _run():
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	var hc = scene.get_node_or_null("GamePage/HandContainer")
	_check(hc != null, "HandContainer 节点存在")
	if hc == null:
		print("ABORT: 找不到 HandContainer")
		quit(1)
		return

	_check(not (hc is Container), "HandContainer 已改为 Control（非自动布局容器）")
	var sz: Vector2 = hc.size
	_check(abs(sz.x - 804.0) < 0.5 and abs(sz.y - 158.0) < 0.5,
		"手牌区尺寸应为 804x158，实际 %s" % str(sz))

	# 防抖验证必须在开赛之前：开赛后 AI 回合会刷新重建手牌，
	# 导致测试持有的按钮引用脱离 hand_buttons，观测不到状态机
	await _test_hover_debounce(scene, hc)
	# 流畅化验证复用上面这 8 张合成牌（开赛后引用会失效）
	await _test_hover_smoothness(scene)

	# 开始对局，生成真实手牌后再检查信息栏 / tooltip 行为
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	_test_info_and_tooltip(scene)
	_test_selected_style(scene)
	_test_layers(scene)
	_test_tutorial_layout(scene)
	_test_warning_toast(scene)
	_test_info_label_budget(scene)
	_test_style_factory(scene)
	_test_valence_fit(scene)
	_test_valence_chip(scene)
	_test_log_panel(scene)

	await _test_case(scene, hc, 16, true)
	await _test_case(scene, hc, 8, true)
	await _test_case(scene, hc, 7, false)
	await _test_case(scene, hc, 3, false)
	_test_arc(scene, hc)
	await _test_fan(scene, hc)
	_test_fan_hit(scene, hc)

	if fails == 0:
		print("ALL HAND LAYOUT TESTS PASSED")
	else:
		print("%d TEST(S) FAILED" % fails)
	quit(0 if fails == 0 else 1)


# 悬停详情改由下方信息栏显示（不再用原生 tooltip 遮挡手牌）
func _test_info_and_tooltip(scene) -> void:
	if scene.hand_buttons.is_empty() and scene.game_manager != null:
		scene.call("_update_hand_buttons")
	var reals: Array = scene.hand_buttons
	_check(reals.size() > 0, "真实手牌已生成 (n=%d)" % reals.size())
	if reals.is_empty(): return
	var rb = reals[0]
	_check(rb.tooltip_text == "", "手牌不使用原生 tooltip（tooltip_text 为空）")

	var info: Label = scene.card_info_label
	_check(info != null, "CardInfoLabel 存在")
	if info == null: return
	# T0 起提示条在牌桌底部居中（320..848）：左边让给日志抽屉，右边让给操作面板列
	_check(abs(info.size.x - 528.0) < 0.5 and abs(info.position.x - 320.0) < 0.5,
		"提示条居中于牌桌底部 (x=%.1f w=%.1f)" % [info.position.x, info.size.x])
	_check(info.position.y + info.size.y <= scene.hand_container.position.y,
		"提示条底 %.1f 不压手牌带顶 %.1f" % [info.position.y + info.size.y, scene.hand_container.position.y])

	var before: String = info.text
	# 悬停样式由状态机切换 normal；但引擎的 hover/pressed/focus 主题项必须显式接管，
	# 否则鼠标真的停在牌上时，引擎会回退到默认（深色）主题画一块半透明深灰
	# —— 那就是"选中后发黑"的根因。
	_check(rb.get_meta("sb_hover", null) != null and rb.get_meta("sb_normal", null) != null,
		"真实按钮保存了 normal/hover 两套样式")
	_check(rb.has_theme_stylebox_override("hover"),
		"已接管引擎 hover 主题项（避免回退默认深灰）")
	_check(rb.get_theme_stylebox("hover") == rb.get_theme_stylebox("normal"),
		"hover 与 normal 同源（引擎 hover 判定切换不可见）")
	_check(rb.get_theme_stylebox("pressed") == rb.get_theme_stylebox("normal"),
		"pressed 与 normal 同源（点击瞬间不变色）")
	_check(rb.get_theme_stylebox("focus") is StyleBoxEmpty,
		"focus 使用 StyleBoxEmpty（无焦点框）")
	scene.call("_on_hand_card_hover", rb, true)
	_check(rb.get_theme_stylebox("normal") == rb.get_meta("sb_hover"),
		"悬停时 normal 切换为悬停样式")
	_check(info.text.contains("原子序数") and info.text.contains("相对原子质量"),
		"悬停时信息栏显示卡牌详情：%s" % info.text)
	_check(not info.text.contains("\n"), "详情为单行文本")
	scene.call("_on_hand_card_hover", rb, false)
	_check(rb.get_theme_stylebox("normal") == rb.get_meta("sb_normal"),
		"移出后 normal 还原为基础样式")
	_check(info.text == before, "移出后信息栏还原为原提示文本")


# 选中态：浅黄底 + 橙金边；三个引擎状态同源，绝不会被默认深灰盖掉
# ---- 层级容器：浮层必须盖住手牌（z_index 优先于树顺序）----
# 历史 bug：手牌悬停 z=100 / 选中 z=50 会穿透「顺序指定」弹窗与警告提示框
func _test_layers(scene) -> void:
	var gp = scene.get_node_or_null("GamePage")
	_check(gp != null, "GamePage 节点存在")
	if gp == null:
		return
	var content = gp.get_node_or_null("ContentLayer")
	var overlay = gp.get_node_or_null("OverlayLayer")
	var toast = gp.get_node_or_null("ToastLayer")
	_check(content != null and overlay != null and toast != null,
		"层容器齐全 (ContentLayer / OverlayLayer / ToastLayer)")
	if content == null or overlay == null or toast == null:
		return
	_check(content.z_index == 0, "ContentLayer z=0 (实际 %d)" % content.z_index)
	_check(overlay.z_index == 100, "OverlayLayer z=100 (实际 %d)" % overlay.z_index)
	_check(toast.z_index == 110, "ToastLayer z=110 (实际 %d)" % toast.z_index)
	# 手牌最高 z（悬停 20）必须低于模态层，否则弹窗会被手牌打洞
	_check(20 < overlay.z_index and overlay.z_index < toast.z_index,
		"手牌最高 z < 模态层 < 提示层 (overlay=%d toast=%d)" % [overlay.z_index, toast.z_index])
	_check(content.anchor_right == 1.0 and content.anchor_bottom == 1.0,
		"层容器铺满全屏")
	_check(overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"层容器自身不拦截鼠标（事件仍落到子节点）")

	# 顺序指定弹窗必须落在 OverlayLayer（手牌穿透弹窗的回归点）
	var ov_before: int = overlay.get_child_count()
	scene.call("_show_sequence_constraint_dialog")
	_check(overlay.get_child_count() == ov_before + 1, "顺序指定弹窗挂入 OverlayLayer")
	for ch in overlay.get_children():
		overlay.remove_child(ch)
		ch.queue_free()

	# 警告提示必须落在 ToastLayer（警告框被手牌盖住的回归点）
	var ts_before: int = toast.get_child_count()
	scene.call("_show_center_warning", "层级回归测试")
	_check(toast.get_child_count() == ts_before + 1, "警告提示挂入 ToastLayer")


# ---- 教程引导文本：必须与桌面小卡槽 / 日志区错开 ----
# 历史 bug：TutorialLabel 原 (225,185)-(1125,225) 与桌面小卡槽 (20,186)-(600,276)
# 完全重叠，桌面打出牌后小卡直接压掉引导文本第一行；40px 高也装不下
# 「引导 2 行 + 成功提示 1 行」折行后的 4 行。
func _test_tutorial_layout(scene) -> void:
	var gp = scene.get_node_or_null("GamePage")
	if gp == null:
		_check(false, "教程文本布局：找不到 GamePage")
		return
	var tl = gp.get_node_or_null("TutorialLabel")
	_check(tl != null, "TutorialLabel 节点存在")
	if tl == null:
		return
	var tr := Rect2(tl.position, tl.size)

	# 桌面小卡槽：牌桌框内的出牌槽可用区（M1 起由 Layout.table_slot_area() 给出，
	# 原来是写死的 (20, 「桌面: …」下沿 + 4) 580 宽，和日志抽屉的展开区重叠）。
	# §3.7 删掉 18 号大字后，出牌槽顶就是中央内容顶 287，仍远在教程文本底 284 之下。
	var slot: Rect2 = LayoutScript.table_slot_area()
	_check(not slot.intersects(tr),
		"教程文本不与出牌槽重叠 (tutorial=%s slot=%s)" % [str(tr), str(slot)])

	# 右侧日志区：曾经与教程文本同处一段时间，导致文字互相压盖
	var lg = gp.get_node_or_null("LogLabel")
	if lg:
		var lr := Rect2(lg.position, lg.size)
		_check(not lr.intersects(tr),
			"教程文本不与日志区重叠 (tutorial=%s log=%s)" % [str(tr), str(lr)])

	for n in ["InfoLabel", "HandLabel", "HandContainer", "CardInfoLabel"]:
		var c = gp.get_node_or_null(n)
		if c:
			_check(not Rect2(c.position, c.size).intersects(tr), "教程文本不与 %s 重叠" % n)

	# 容量：字号 14 / 行高 20，最长引导折行后约 4 行 → 至少 96px 高、480px 宽
	_check(tr.size.y >= 96.0, "教程文本高度≥96 可容纳 4 行（实际 %.1f）" % tr.size.y)
	_check(tr.size.x >= 480.0, "教程文本宽度≥480 长句不被切碎（实际 %.1f）" % tr.size.x)


func _test_selected_style(scene) -> void:
	if scene.hand_buttons.is_empty():
		scene.call("_update_hand_buttons")
	if scene.hand_buttons.is_empty():
		_check(false, "选中态测试：手牌为空")
		return
	scene.selected_indices = [0]
	scene.call("_update_hand_buttons")
	if scene.hand_buttons.is_empty():
		_check(false, "选中态测试：重建后手牌为空")
		scene.selected_indices = []
		return
	var b = scene.hand_buttons[0]
	var sb = b.get_theme_stylebox("normal")
	_check(sb is StyleBoxFlat, "选中牌使用 StyleBoxFlat")
	if sb is StyleBoxFlat:
		_check(sb.bg_color.is_equal_approx(Color(1.0, 1.0, 0.82, 1.0)),
			"选中牌底色为浅黄 (%s)" % str(sb.bg_color))
		_check(sb.border_color.is_equal_approx(Color(0.9, 0.65, 0.1, 1.0)),
			"选中牌边框为橙金 (%s)" % str(sb.border_color))
	_check(b.z_index == 10, "选中牌置于相邻牌之上 (z_index=%d)" % b.z_index)
	_check(b.get_theme_stylebox("hover") == sb, "选中牌 hover 与 normal 同源")
	_check(b.get_theme_stylebox("pressed") == sb, "选中牌 pressed 与 normal 同源")
	_check(b.get_theme_stylebox("focus") is StyleBoxEmpty, "选中牌无焦点框")
	# 选中牌悬停时必须保持黄色系：否则悬停样式（浅蓝）会把"已选中"整个盖掉
	scene.call("_on_hand_card_hover", b, true)
	var hov = b.get_theme_stylebox("normal")
	if hov is StyleBoxFlat:
		_check(hov.bg_color.r > 0.9 and hov.bg_color.b < 0.9,
			"选中牌悬停时仍为黄色系 (%s)" % str(hov.bg_color))
		_check(hov.border_color.b < 0.5,
			"选中牌悬停时边框仍为暖色 (%s)" % str(hov.border_color))
	scene.call("_on_hand_card_hover", b, false)
	# 取消选中后应恢复基础白底
	scene.selected_indices = []
	scene.call("_update_hand_buttons")
	if not scene.hand_buttons.is_empty():
		var sb2 = scene.hand_buttons[0].get_theme_stylebox("normal")
		if sb2 is StyleBoxFlat:
			_check(sb2.bg_color.is_equal_approx(Color(0.973, 0.976, 0.988, 1.0)),
				"取消选中后恢复白底 (%s)" % str(sb2.bg_color))


func _test_case(scene, hc: Control, n: int, expect_overlap: bool) -> void:
	for c in hc.get_children():
		hc.remove_child(c)
		c.queue_free()
	scene.selected_indices = []
	var arr: Array = []
	for i in range(n):
		var b := Button.new()
		b.size = Vector2(95, 118)
		for nm in ["CardSymbol", "CardName", "CardValence"]:
			var lbl := Label.new()
			lbl.name = nm
			b.add_child(lbl)
		hc.add_child(b)
		arr.append(b)
	scene.hand_buttons = arr
	scene.call("_layout_hand_cards")

	var first: Button = arr[0]
	var last: Button = arr[n - 1]
	var step: float = 0.0
	if n > 1:
		step = (last.position.x - first.position.x) / float(n - 1)

	_check(first.position.x >= -0.01, "n=%d 首牌 x>=0 (%.2f)" % [n, first.position.x])
	_check(last.position.x + 95.0 <= hc.size.x + 0.01,
		"n=%d 末牌右边界在容器内 (%.2f <= %.2f)" % [n, last.position.x + 95.0, hc.size.x])
	# 弧形（M3）：正中那张仍停在基准行（高度 − 牌高 − 悬停余量），两侧按下沉量往下走 ——
	# 所以「基准 y」这条断言改成看整排的**最高**那一张，再逐张核对弧线本身。
	var base_row: float = hc.size.y - 118.0 - 20.0
	var y_min: float = base_row
	for b in arr:
		y_min = minf(y_min, b.get_meta("base_pos", Vector2.ZERO).y)
	_check(abs(y_min - base_row) < 0.01,
		"n=%d 弧形最高一张仍在基准行 %.2f（实际 %.2f，悬停余量在容器内）"
			% [n, base_row, y_min])
	_check(abs(first.position.y - (base_row + float(scene.call("_hand_arc_offset", 0, n)))) < 0.01,
		"n=%d 首牌纵坐标 = 基准行 + 弧形下沉量 (%.2f)" % [n, first.position.y])
	_check(abs(first.size.x - 95.0) < 0.01 and abs(first.size.y - 118.0) < 0.01,
		"n=%d 卡牌尺寸 95x118" % n)

	if n > 1 and expect_overlap:
		_check(step < 95.0, "n=%d 确实产生重叠 step=%.2f < 95" % [n, step])
		_check(95.0 - step >= 20.0, "n=%d 重叠量 %.2fpx >= 20px（叠卡效果明显）" % [n, 95.0 - step])
	if n > 1 and not expect_overlap:
		_check(step <= 103.01, "n=%d 间距不超过 卡宽+间隙 (%.2f)" % [n, step])
	if n == 8:
		_check(abs(step - 60.0) < 0.01, "n=8 步长命中叠卡上限 60（实际 %.2f）" % step)
	if n == 7:
		_check(abs(step - 103.0) < 0.01, "n=7 未达叠卡阈值，步长仍为 103（实际 %.2f）" % step)

	# 紧凑牌面：重叠时内容左对齐，否则居中
	var sym: Label = first.get_node("CardSymbol")
	var expect_compact: bool = step < 95.0 * 0.72
	if n > 1:
		var want = HORIZONTAL_ALIGNMENT_LEFT if expect_compact else HORIZONTAL_ALIGNMENT_CENTER
		_check(sym.horizontal_alignment == want,
			"n=%d 紧凑模式=%s（符号对齐正确）" % [n, str(expect_compact)])

	# 选中牌置顶（z_index=10，仅在手牌内部置顶；模态层 z=100 在其之上）
	scene.selected_indices = [1]
	scene.call("_layout_hand_cards")
	if n > 1:
		var b1: Button = arr[1]
		_check(b1.z_index == 10, "n=%d 被选中的牌 z_index=10（浮于未选中牌之上）" % n)
		_check(arr[0].z_index == 0, "n=%d 未选中的牌 z_index=0" % n)
	scene.selected_indices = []

	# 悬停上浮 / 复位（位置由 80ms 补间推进，z_index 立即切换）
	var b0: Button = arr[0]
	var base: Vector2 = b0.get_meta("base_pos", Vector2.ZERO)
	scene.call("_on_hand_card_hover", b0, true)
	_check(b0.z_index == 20, "n=%d 悬停：z_index=20 立即生效" % n)
	_check(abs(b0.position.y - base.y) < 0.01,
		"n=%d 悬停：位置由补间推进而非瞬移 (y=%.2f)" % [n, b0.position.y])
	await _wait_hover_anim(scene)
	_check(abs(b0.position.y - (base.y - 20.0)) < 0.01,
		"n=%d 悬停：补间结束上浮 20 (y=%.2f)" % [n, b0.position.y])
	_check(b0.position.y >= -0.01, "n=%d 悬停后未越出容器顶部 (y=%.2f)" % [n, b0.position.y])
	scene.call("_on_hand_card_hover", b0, false)
	_check(b0.z_index == 0, "n=%d 移出：z_index 立即归 0" % n)
	await _wait_hover_anim(scene)
	_check(abs(b0.position.y - base.y) < 0.01,
		"n=%d 移出：补间结束复位 (y=%.2f)" % [n, b0.position.y])

	# ---- 防抖：命中判定必须基于静止坐标，且覆盖上浮后的区域 ----
	# 若命中区随“抬起”变化，鼠标停在牌下沿时会出现 抬起→离开→落回→进入 的死循环
	var hr: Rect2 = scene.call("_card_hover_rect", b0)
	_check(hr.has_point(base + Vector2(47.0, -10.0)),
		"n=%d 命中区包含上浮后的 20px 区域（防抖动前提）" % n)
	_check(not hr.has_point(base + Vector2(47.0, 118.0 + 6.0)),
		"n=%d 命中区不含牌下沿之外" % n)
	if n > 1:
		var core0: Rect2 = scene.call("_card_core_rect", 0)
		var core1: Rect2 = scene.call("_card_core_rect", 1)
		_check(core0.end.x <= core1.position.x + 0.01,
			"n=%d 相邻牌核心区不重叠（滞回前提）" % n)
		if expect_overlap:
			var probe: Vector2 = base + Vector2(step + 1.0, 40.0)
			var hit: int = scene.call("_hover_hit_index", probe)
			_check(hit == 1, "n=%d 重叠区判定归属后一张牌 (hit=%d)" % [n, hit])
			_check(not core0.has_point(probe),
				"n=%d 重叠区不在前一张核心区（可自然切换，不会锁死）" % n)


# ============================================================
# ---------------- M3：手牌弧形 ----------------
# ============================================================
# 只做 y 向弧，所以「弧成立」和「没出带」必须一起断言：弧再好看，
# 只要最外侧那张的牌底越过画布、或任一 mid 牌悬停时顶出带顶，就是错的。
func _test_arc(scene, hc: Control) -> void:
	_check(bool(scene.HAND_ARC_ENABLED), "手牌弧形已启用（HAND_ARC_ENABLED）")
	var lift: float = float(scene.HAND_ARC_LIFT)
	# 1) 下沉量上限 = 带底原有空档（带高 − 牌高 − 悬停余量），超过就一定出画布
	var slack: float = hc.size.y - float(scene.CARD_H) - float(scene.HOVER_LIFT)
	_check(lift > 0.0 and lift <= slack + 0.01,
		"下沉量 %.0f 落在 0..%.0f（带底空档）" % [lift, slack])

	# 2) 纯函数性质：两端最大 / 正中最小 / 左右对称 / 单调 / 牌太少不起弧
	var end_ok := true
	var sym_ok := true
	var mono_ok := true
	var bottom_ok := true
	for n in [3, 4, 5, 7, 8, 12, 16]:
		var ys: Array = []
		for i in range(n):
			ys.append(float(scene.call("_hand_arc_offset", i, n)))
		if absf(float(ys.max()) - lift) > 0.01 or float(ys.min()) < -0.01:
			end_ok = false
			print("  · n=%d 端点 %.2f / 最低点 %.2f" % [n, ys.max(), ys.min()])
		for i in range(n):
			if absf(float(ys[i]) - float(ys[n - 1 - i])) > 0.01:
				sym_ok = false
		var mid: float = (n - 1) * 0.5
		for i in range(n - 1):
			if i < mid and float(ys[i]) < float(ys[i + 1]) - 0.01:
				mono_ok = false
			if i >= mid and float(ys[i]) > float(ys[i + 1]) + 0.01:
				mono_ok = false
		# 偶数张时正中落在两牌之间：最小下沉 = LIFT·(1/(n−1))²（两侧对称）
		var inv: float = 1.0 / float(n - 1)
		var expect_low: float = 0.0 if n % 2 == 1 else lift * inv * inv
		if absf(float(ys.min()) - expect_low) > 0.01:
			bottom_ok = false
			print("  · n=%d 最低点 %.2f 期望 %.2f" % [n, ys.min(), expect_low])
	_check(end_ok, "弧形：两端下沉满 %.0f、中间最低、没有负值" % lift)
	_check(sym_ok, "弧形：左右对称（offset(i) == offset(n−1−i)）")
	_check(mono_ok, "弧形：从正中到两侧单调下沉（是一道弧，不是锯齿）")
	_check(bottom_ok, "弧形：奇数张正中为 0，偶数张最小点是两侧对称的最小值")
	var flat_ok := true
	for n in [0, 1, 2]:
		for i in range(n):
			if absf(float(scene.call("_hand_arc_offset", i, n))) > 0.001:
				flat_ok = false
	_check(flat_ok, "弧形：n ≤ 2 不起弧（两张牌硬弯只会像错位）")
	# 索引越界不得炸（布局在拖动 / 增删牌的中间态会读到这里）
	_check(absf(float(scene.call("_hand_arc_offset", -3, 8)) - lift) < 0.01
		and absf(float(scene.call("_hand_arc_offset", 99, 8)) - lift) < 0.01,
		"弧形：越界下标被夹到两端（不抛错）")

	# 3) 真实布局：8 张逐张核对 base_pos / 牌面在手牌带内 / 悬停仍在带内 / x 不受影响
	for c in hc.get_children():
		hc.remove_child(c)
		c.queue_free()
	scene.selected_indices = []
	var arr: Array = []
	for _i in range(8):
		var btn := Button.new()
		btn.size = Vector2(95, 118)
		hc.add_child(btn)
		arr.append(btn)
	scene.hand_buttons = arr
	scene.call("_layout_hand_cards")

	var base_row: float = hc.size.y - float(scene.CARD_H) - float(scene.HOVER_LIFT)
	var place_ok := true
	var band_ok := true
	var hover_ok := true
	var x_ok := true
	var step: float = arr[1].position.x - arr[0].position.x
	for i in range(8):
		var p: Vector2 = arr[i].get_meta("base_pos", Vector2.ZERO)
		var want_y: float = base_row + float(scene.call("_hand_arc_offset", i, 8))
		if absf(p.y - want_y) > 0.01:
			place_ok = false
			print("  · #%d base.y=%.2f 期望 %.2f" % [i, p.y, want_y])
		if p.y < -0.01 or p.y + float(scene.CARD_H) > hc.size.y + 0.01:
			band_ok = false
			print("  · #%d 牌面 %.2f..%.2f 出带 0..%.0f"
				% [i, p.y, p.y + float(scene.CARD_H), hc.size.y])
		if p.y - float(scene.HOVER_LIFT) < -0.01:
			hover_ok = false
		if absf(arr[i].position.x - p.x) > 0.01:
			x_ok = false
		if i > 0 and absf((arr[i].position.x - arr[i - 1].position.x) - step) > 0.01:
			x_ok = false
	_check(place_ok, "8 张：每张 base_pos 都落在弧线上（正中基准行 + 下沉量）")
	_check(band_ok, "8 张：所有牌面都在手牌带内（0..%.0f）" % hc.size.y)
	_check(hover_ok, "8 张：任意一张悬停上浮 %.0f 后仍不出带顶" % float(scene.HOVER_LIFT))
	_check(x_ok, "弧形只动 y：x 步长与静止位置不受影响")
	var y0: float = arr[0].get_meta("base_pos").y
	var y1: float = arr[1].get_meta("base_pos").y
	var y7: float = arr[7].get_meta("base_pos").y
	var y6: float = arr[6].get_meta("base_pos").y
	_check(absf(y0 - y7) < 0.01 and absf(y1 - y6) < 0.01, "8 张：布局左右对称")
	_check(y0 > arr[3].get_meta("base_pos").y + 1.0, "8 张：最外侧比正中低（肉眼可见的弧）")

	# 4) 拖拽指示线要罩住整排：顶端 = 最高牌顶（正中），高度 = 牌高 + 下沉量 + 扇形转出来的那一点
	var line: ColorRect = scene.call("_make_drag_line")
	var ov8: Vector2 = scene.call("_hand_fan_overhang", 8)
	var want_h: float = float(scene.CARD_H) + float(scene.call("_hand_arc_lift", 8)) + ov8.y
	_check(line != null and absf(line.size.y - want_h) < 0.01,
		"拖拽指示线高度 = 牌高 + 弧形下沉量 + 旋转外扩（%.1f）" % (line.size.y if line else -1.0))
	_check(line != null and absf(line.position.y - float(scene.call("_hand_base_y"))) < 0.01,
		"拖拽指示线从最高那张的牌顶起画")
	var row_bottom: float = float(scene.call("_hand_base_y")) + want_h
	_check(row_bottom <= hc.size.y + 0.01,
		"指示线底 %.0f 不越过手牌带底 %.0f" % [row_bottom, hc.size.y])
	if line != null:
		line.queue_free()
	scene.hand_buttons = arr


# ============================================================
# ---------------- §3.9：手牌扇形（旋转） ----------------
# ============================================================
# 扇形的硬约束：
#   ①角度左负右正、每张 DEG_PER_CARD、两端封顶 MAX_DEG、n ≤ 2 不转；
#   ②旋转外包框必须仍在手牌带内（真机上越界就是「牌被裁掉一角」）；
#   ③布局真值：rotation_degrees / pivot_offset / meta("fan_deg") 三者一致；
#   ④悬停那张转正到 0°，落下再转回静止角度。
func _test_fan(scene, hc: Control) -> void:
	_check(bool(scene.HAND_FAN_ENABLED), "扇形已启用（HAND_FAN_ENABLED）")
	var max_deg: float = float(scene.HAND_FAN_MAX_DEG)
	var per: float = float(scene.HAND_FAN_DEG_PER_CARD)
	_check(max_deg > 0.0 and per > 0.0 and per <= max_deg,
		"每张 %.1f° ≤ 封顶 %.1f°（牌多时才压到封顶）" % [per, max_deg])

	# 1) 纯函数：对称 / 单调 / 端点 = min(每张×半跨, 封顶) / 正中 0 / n ≤ 2 不转 / 越界夹取
	var sym_ok := true
	var mono_ok := true
	var cap_ok := true
	for n in [3, 4, 5, 7, 8, 12, 16]:
		var degs: Array = []
		for i in range(n):
			degs.append(float(scene.call("_hand_fan_deg", i, n)))
		var want_end: float = minf(max_deg, per * float(n - 1) * 0.5)
		if absf(float(degs[0]) + want_end) > 0.01 or absf(float(degs[n - 1]) - want_end) > 0.01:
			cap_ok = false
			print("  · n=%d 端点 %.2f / %.2f 期望 ±%.2f" % [n, degs[0], degs[n - 1], want_end])
		for i in range(n):
			if absf(float(degs[i]) + float(degs[n - 1 - i])) > 0.01:
				sym_ok = false
			if i < n - 1 and float(degs[i]) > float(degs[i + 1]) + 0.01:
				mono_ok = false
	_check(sym_ok, "扇形：左右对称（deg(i) == −deg(n−1−i)）")
	_check(mono_ok, "扇形：从左到右角度单调递增（是一把扇，不是各自乱转）")
	_check(cap_ok, "扇形：端点 = ±min(每张×半跨, 封顶)（9 张起压到 %.0f°）" % max_deg)
	var mid_ok := true
	for n in [3, 5, 7]:
		if absf(float(scene.call("_hand_fan_deg", (n - 1) / 2, n))) > 0.01:
			mid_ok = false
	_check(mid_ok, "扇形：奇数张正中那张不转（0°）")
	var flat_ok := true
	for n in [0, 1, 2]:
		for i in range(n):
			if absf(float(scene.call("_hand_fan_deg", i, n))) > 0.001:
				flat_ok = false
	_check(flat_ok, "扇形：n ≤ 2 不转（两张牌硬转只会像歪了）")
	_check(absf(float(scene.call("_hand_fan_deg", -5, 9)) + max_deg) < 0.01
		and absf(float(scene.call("_hand_fan_deg", 99, 9)) - max_deg) < 0.01,
		"扇形：越界下标被夹到两端（不抛错）")

	# 2) 外包框外扩量与角度自洽：95×118 转 8° → x 7.75 / y 6.04，且一起装进带底那 20px
	var ov9: Vector2 = scene.call("_hand_fan_overhang", 9)
	_check(absf(ov9.x - 7.75) < 0.1 and absf(ov9.y - 6.04) < 0.1,
		"外包框外扩量 %.2f×%.2f ≈ 95×118 转 %.0f° 的解析值" % [ov9.x, ov9.y, max_deg])
	var ov2: Vector2 = scene.call("_hand_fan_overhang", 2)
	_check(ov2.length() < 0.001, "外包框外扩量：n ≤ 2 为 0（没有旋转就没有外扩）")
	var slack: float = hc.size.y - float(scene.CARD_H) - float(scene.HOVER_LIFT)
	var arc9: float = float(scene.call("_hand_arc_lift", 9))
	_check(arc9 + ov9.y <= slack + 0.01,
		"下沉 %.0f + 旋转外扩 %.1f ≤ 带底空档 %.0f（HAND_ARC_LIFT 收到 12 就是为了这条）"
			% [arc9, ov9.y, slack])

	# 3) 真实布局（9 张）：逐张核对角度 / pivot / meta，外包框不出带
	for c in hc.get_children():
		hc.remove_child(c)
		c.queue_free()
	scene.selected_indices = []
	var arr: Array = []
	for _i in range(9):
		var btn := Button.new()
		btn.size = Vector2(95, 118)
		hc.add_child(btn)
		arr.append(btn)
	scene.hand_buttons = arr
	scene.set("_hover_idx", -1)
	scene.call("_layout_hand_cards")
	var rot_ok := true
	var pivot_ok := true
	var meta_ok := true
	var box_ok := true
	for i in range(9):
		var b: Button = arr[i]
		var want: float = float(scene.call("_hand_fan_deg", i, 9))
		if absf(b.rotation_degrees - want) > 0.01:
			rot_ok = false
			print("  · #%d rotation=%.2f 期望 %.2f" % [i, b.rotation_degrees, want])
		if (b.pivot_offset - b.size * 0.5).length() > 0.01:
			pivot_ok = false
		if absf(float(b.get_meta("fan_deg", 999.0)) - want) > 0.01:
			meta_ok = false
		var p: Vector2 = b.get_meta("base_pos", Vector2.ZERO)
		var r: float = deg_to_rad(absf(want))
		var hw: float = (float(scene.CARD_W) * cos(r) + float(scene.CARD_H) * sin(r)) * 0.5
		var hh: float = (float(scene.CARD_W) * sin(r) + float(scene.CARD_H) * cos(r)) * 0.5
		var cx: float = p.x + float(scene.CARD_W) * 0.5
		var cy: float = p.y + float(scene.CARD_H) * 0.5
		if cy - hh < -0.01 or cy + hh > hc.size.y + 0.01:
			box_ok = false
			print("  · #%d 旋转外包框 y %.2f..%.2f 出带 0..%.0f" % [i, cy - hh, cy + hh, hc.size.y])
		if cx - hw < -0.01 or cx + hw > hc.size.x + 0.01:
			box_ok = false
			print("  · #%d 旋转外包框 x %.2f..%.2f 出容器 0..%.0f" % [i, cx - hw, cx + hw, hc.size.x])
	_check(rot_ok, "9 张：每张 rotation_degrees == _hand_fan_deg（正中 0、两端 ±%.0f°）" % max_deg)
	_check(pivot_ok, "9 张：pivot_offset = 牌心（绕左上角转会甩出去）")
	_check(meta_ok, "9 张：meta(\"fan_deg\") 与静止角度一致（落下时靠它转回去）")
	_check(box_ok, "9 张：旋转外包框仍在手牌带 / 容器内（两端的角不会被裁掉）")

	# 4) 重排时悬停中的那张保持「立正」：否则换牌 / 拆牌重建后它会突然歪回去
	scene.set("_hover_idx", 0)
	scene.call("_layout_hand_cards")
	_check(absf(arr[0].rotation_degrees) < 0.01
		and absf(arr[8].rotation_degrees - max_deg) < 0.01,
		"重排：悬停那张仍 0°、其余保持扇形角度（实际 %.1f° / %.1f°）"
			% [arr[0].rotation_degrees, arr[8].rotation_degrees])
	scene.set("_hover_idx", -1)
	scene.call("_layout_hand_cards")

	# 5) 悬停：那张「立正」到 0°，落下再转回静止角度
	var b0: Button = arr[0]
	var want0: float = float(b0.get_meta("fan_deg", 0.0))
	scene.call("_apply_hover", b0, true)
	await create_timer(0.2).timeout
	_check(absf(b0.rotation_degrees) < 0.5,
		"悬停：最外侧那张转正到 0°（实际 %.2f°）" % b0.rotation_degrees)
	scene.call("_apply_hover", b0, false)
	await create_timer(0.2).timeout
	_check(absf(b0.rotation_degrees - want0) < 0.5,
		"落下：转回扇形角度 %.1f°（实际 %.2f°）" % [want0, b0.rotation_degrees])
	scene.set("_hover_idx", -1)
	scene.hand_buttons = arr

# ============================================================
# ---------------- §3.9-F2：旋转后的命中判定 ----------------
# ============================================================
# 为什么需要它：Control 的命中区永远是轴对齐矩形，牌转 8° 后「看到的牌」与「判到的牌」
# 两端各差 7.7px，相邻两张还会在窄缝里互相抢。做法是把点逆旋回该牌的未旋转坐标系，
# 再交给原来那套 Rect2（见 HandView._card_local_point）—— 这里验证它和绘制真的对齐：
#   ①牌心是不动点；②0° 恒等；③画到的角判得到、空白判不到；④5×5 采样正/逆互逆；
#   ⑤命中链（_hover_hit_index）给的是同一张；⑥拖出来的幽灵牌摆正；⑦入场收尾把角度钉回真值。
func _test_fan_hit(scene, hc: Control) -> void:
	var arr: Array = scene.hand_buttons
	if arr.size() != 9:
		_check(false, "F2 前置：手上有 9 张已布局的牌（实际 %d）" % arr.size())
		return
	var cw: float = float(scene.CARD_W)
	var ch: float = float(scene.CARD_H)
	var max_deg: float = float(scene.HAND_FAN_MAX_DEG)

	# 1) 牌心是不动点：绕中心转，中心逆旋后当然还是中心
	var center_ok := true
	for i in range(9):
		var b: Button = arr[i]
		var c: Vector2 = b.get_meta("base_pos") + Vector2(cw, ch) * 0.5
		var pc: Vector2 = scene.call("_card_local_point", c, b)
		if (pc - c).length() > 0.01:
			center_ok = false
	_check(center_ok, "逆旋：牌心是不动点（9 张逐张，含 0° 的正中那张）")

	# 2) 0° 恒等：正中那张不做任何三角函数（abs(deg) < 0.01 的短路分支）
	var mid: Button = arr[4]
	_check(absf(mid.rotation_degrees) < 0.01, "9 张正中那张确实 0°（下面几条才有意义）")
	var id_ok := true
	for d in [Vector2(6, 6), Vector2(cw - 6, 6), Vector2(6, ch - 6), Vector2(cw - 6, ch - 6)]:
		var q: Vector2 = mid.get_meta("base_pos") + d
		var pq: Vector2 = scene.call("_card_local_point", q, mid)
		if (pq - q).length() > 0.0001:
			id_ok = false
	_check(id_ok, "逆旋：0° 的牌恒等（不白算三角函数）")

	# 3) 左端那张（−8°）：真正画到的角归自己，轴对齐矩形却判不到
	var b0: Button = arr[0]
	var base0: Vector2 = b0.get_meta("base_pos")
	var pivot0: Vector2 = base0 + Vector2(cw, ch) * 0.5
	var body: Rect2 = Rect2(base0, Vector2(cw, ch))
	_check(absf(b0.rotation_degrees + max_deg) < 0.01,
		"左端那张 = −%.0f°（拿最外侧做极端用例）" % max_deg)
	# 未旋转坐标系的左上角 → 按这张牌的角度正向旋到容器坐标系 = 它真正画到的那个角
	var corner: Vector2 = pivot0 + (body.position - pivot0).rotated(deg_to_rad(b0.rotation_degrees))
	_check(bool(scene.call("_card_rect_has", b0, corner, body)),
		"逆旋命中：牌真正画到的角（%.1f, %.1f）判给自己" % [corner.x, corner.y])
	var hover0: Rect2 = scene.call("_card_hover_rect", b0)
	_check(not hover0.has_point(corner),
		"轴对齐矩形判不到那个角（横差 %.1fpx —— F1 遗留的那 7.7px）"
			% (hover0.position.x - corner.x))
	# 反例：旋转外包框里那块「其实没画牌」的空白，不该再抢命中
	var rr: float = deg_to_rad(absf(b0.rotation_degrees))
	var hw: float = (cw * cos(rr) + ch * sin(rr)) * 0.5
	var hh: float = (cw * sin(rr) + ch * cos(rr)) * 0.5
	var aabb := Rect2(pivot0 - Vector2(hw, hh), Vector2(hw, hh) * 2.0)
	var blank: Vector2 = pivot0 + Vector2(53.0, 0.0)
	_check(aabb.has_point(blank) and not bool(scene.call("_card_rect_has", b0, blank, body)),
		"逆旋命中：旋转外包框里那块没画牌的空白不归它（否则悬停会飘到牌外）")
	_check(not bool(scene.call("_card_rect_has", b0, pivot0, Rect2())),
		"空矩形永不命中（无效按钮的哨兵值）")

	# 4) 正/逆互逆：牌内 5×5 采样点正向旋出去，必须仍判给自己
	var inv_ok := true
	for i in range(9):
		var b: Button = arr[i]
		var base: Vector2 = b.get_meta("base_pos")
		var c: Vector2 = base + Vector2(cw, ch) * 0.5
		for sx in range(5):
			for sy in range(5):
				var local: Vector2 = base + Vector2(cw * (0.1 + 0.2 * float(sx)), ch * (0.1 + 0.2 * float(sy)))
				var p: Vector2 = c + (local - c).rotated(deg_to_rad(b.rotation_degrees))
				if not bool(scene.call("_card_rect_has", b, p, Rect2(base, Vector2(cw, ch)))):
					inv_ok = false
					print("  · #%d 采样 (%d,%d) 判丢" % [i, sx, sy])
	_check(inv_ok, "逆旋：牌内 5×5 采样正向旋出后仍判给自己（正/逆互逆，225 点）")

	# 5) 命中链一致：核心区条带（左边 10px）旋出去后，_hover_hit_index 给的还是这一张
	var chain_ok := true
	for i in range(9):
		var b: Button = arr[i]
		var base: Vector2 = b.get_meta("base_pos")
		var c: Vector2 = base + Vector2(cw, ch) * 0.5
		var local: Vector2 = base + Vector2(10.0, ch * 0.5)
		var p: Vector2 = c + (local - c).rotated(deg_to_rad(b.rotation_degrees))
		var hit: int = scene.call("_hover_hit_index", p)
		if hit != i:
			chain_ok = false
			print("  · #%d 核心区条带被判给 %d" % [i, hit])
	_check(chain_ok, "命中链：每张牌的核心条带仍判给它自己（旋转后不串位）")

	# 6) 拖动幽灵牌：复制会把 ±8° 一起带过来，跟手的牌必须摆正
	var ghost = scene.call("_make_drag_ghost", b0, 0.7)
	_check(ghost != null and absf(ghost.rotation_degrees) < 0.01,
		"拖拽幽灵牌摆正 0°（源牌 %.0f°，否则跟手时像卡在牌缝里）" % b0.rotation_degrees)
	if ghost != null:
		ghost.queue_free()

	# 7) 入场收尾：把角度钉回布局真值（补间被重排掐断时不会停在 0°~8° 中间）
	var b1: Button = arr[1]
	var want1: float = float(b1.get_meta("fan_deg", 0.0))
	b1.rotation_degrees = 0.0
	scene.call("_snap_card_position", b1, b1.get_meta("base_pos"))
	_check(absf(b1.rotation_degrees - want1) < 0.01,
		"入场收尾：rotation 钉回静止角度 %.1f°（实际 %.2f°）" % [want1, b1.rotation_degrees])





# 让 pending 计时"瞬间到期"再判定：不依赖真实时间/定时器（headless 下 timer 按帧推进）
func _hover_settle(scene, mp: Vector2) -> void:
	scene.call("_update_hover_at", mp)   # 置 pending 目标
	scene.set("_hover_pending_at", int(scene.get("_hover_pending_at")) - 1000)
	scene.call("_update_hover_at", mp)   # 已稳定超过阈值 → 执行切换


# 防抖运行时验证
func _test_hover_debounce(scene, hc: Control) -> void:
	for c in hc.get_children():
		hc.remove_child(c)
		c.queue_free()
	scene.selected_indices = []
	var arr: Array = []
	for i in range(8):
		var b := Button.new()
		b.size = Vector2(95, 118)
		hc.add_child(b)
		arr.append(b)
	scene.hand_buttons = arr
	scene.call("_layout_hand_cards")

	var base: Vector2 = arr[0].get_meta("base_pos", Vector2.ZERO)
	var step: float = arr[1].position.x - arr[0].position.x
	var probe: Vector2 = base + Vector2(step + 1.0, 30.0)   # 两张牌的重叠窄条

	# 1) 鼠标停在重叠区：命中结果必须恒定，不得在两张牌之间来回翻转
	var stable := true
	var first_hit: int = int(scene.call("_hover_hit_index", probe))
	for _i in range(40):
		if int(scene.call("_hover_hit_index", probe)) != first_hit:
			stable = false
	_check(stable, "鼠标停在重叠区连续 40 次判定结果恒定 (hit=%d)" % first_hit)
	_check(first_hit == 1, "重叠区归属后一张牌 (hit=%d)" % first_hit)

	# 2) 目标首次命中不得立即抬起（这是"过于灵敏"的根因）
	scene.set("_hover_idx", -1)
	scene.set("_hover_pending_idx", -1)
	var core: Vector2 = base + Vector2(20.0, 40.0)
	scene.call("_update_hover_at", core)
	_check(int(scene.get("_hover_idx")) == -1 and abs(arr[0].position.y - base.y) < 0.01,
		"命中首帧不立即抬起（需稳定 %d ms）" % int(scene.HOVER_SWITCH_DELAY_MS))

	# 3) 目标稳定后抬起（位置由补间推进，等动画结束再断言）
	_hover_settle(scene, core)
	_check(int(scene.get("_hover_idx")) == 0, "目标稳定后抬起该牌 (idx=0)")
	await _wait_hover_anim(scene)
	_check(abs(arr[0].position.y - (base.y - 20.0)) < 0.01,
		"抬起补间结束到达上浮位 (y=%.1f)" % arr[0].position.y)

	# 4a) 指针仍在抬起牌画出来的矩形里（重叠窄条）→ 视觉与判定一致，保持不跳
	_hover_settle(scene, probe)
	_check(int(scene.get("_hover_idx")) == 0,
		"抬起牌覆盖的重叠区不再判给后一张（视觉一致，idx=%d）" % int(scene.get("_hover_idx")))

	# 4b) 越过抬起牌右边缘 → 才自然切到后一张
	var beyond: Vector2 = base + Vector2(95.0 + 4.0, 30.0)
	_hover_settle(scene, beyond)
	_check(int(scene.get("_hover_idx")) == 1,
		"越过抬起牌右边缘后切换到后一张 (idx=%d)" % int(scene.get("_hover_idx")))
	await _wait_hover_anim(scene)
	_check(abs(arr[0].position.y - base.y) < 0.01, "切换后前一张已落下（无残留抬起）")

	# 5) 回到牌0核心区：任意时刻不得"两牌同时抬起"
	_hover_settle(scene, core)
	var lifted := 0
	for b in arr:
		if b.z_index == 20: lifted += 1
	_check(lifted <= 1, "任意时刻最多一张牌处于抬起态 (lifted=%d)" % lifted)


# 等升降补间跑完。
# Tween 以帧步进（delta 累加），headless 下单帧可能极慢也可能极快，
# 固定 create_timer 会在"一帧就超过 140ms"时提前返回、补间却一步都没走。
# 这里直接轮询 hand_buttons 上的升降补间，直到都不再运行为止（带帧数兜底）。
func _wait_hover_anim(scene) -> void:
	for _i in range(300):
		var busy := false
		for b in scene.hand_buttons:
			if not is_instance_valid(b):
				continue
			var tw = b.get_meta("hover_tween", false)
			if tw is Tween and tw.is_valid() and tw.is_running():
				busy = true
				break
		if not busy:
			return
		await scene.get_tree().process_frame


# ---- 悬停流畅化：R1 视觉一致 / R2 分级延迟 / R3 补间 / R4 顶边容错 ----
# 复用 _test_hover_debounce 造出的 8 张合成牌（开赛后引用会失效）
func _test_hover_smoothness(scene) -> void:
	var arr: Array = scene.hand_buttons
	if arr.size() < 3:
		_check(false, "流畅化测试：手牌不足 3 张")
		return
	var b0: Button = arr[0]
	var base: Vector2 = b0.get_meta("base_pos", Vector2.ZERO)

	# 复位上个用例可能留下的抬起态
	scene.set("_hover_idx", -1)
	scene.set("_hover_pending_idx", -1)
	for i in range(arr.size()):
		var b: Button = arr[i]
		scene.call("_kill_hover_tween", b)
		b.position.y = b.get_meta("base_pos", b.position).y
		b.z_index = 0

	# R1：抬起牌"画出来的矩形"内必须归它自己（视觉与判定一致）
	scene.call("_on_hand_card_hover", b0, true)
	var raised_probe: Vector2 = base + Vector2(80.0, -8.0)   # 静止规则会判给后一张
	_check(int(scene.call("_hover_hit_index", raised_probe)) == 1,
		"R1 前提：静止命中规则在该点判给后一张")
	scene.call("_update_hover_at", raised_probe)
	_check(int(scene.get("_hover_idx")) == 0, "R1 抬起牌覆盖区域内保持自身（不跳到后一张）")
	var stable_r1 := true
	for _i in range(40):
		scene.call("_update_hover_at", raised_probe)
		if int(scene.get("_hover_idx")) != 0:
			stable_r1 = false
	_check(stable_r1, "R1 连续 40 次判定恒定（无自激抖动）")

	# R1b：越过抬起牌右边缘 → 才切到后一张，且前一张落回
	var leave_probe: Vector2 = base + Vector2(95.0 + 4.0, 30.0)
	_hover_settle(scene, leave_probe)
	_check(int(scene.get("_hover_idx")) == 1,
		"R1b 离开抬起牌绘制区后切换到后一张 (idx=%d)" % int(scene.get("_hover_idx")))
	await _wait_hover_anim(scene)
	_check(abs(b0.position.y - base.y) < 0.01, "R1b 切换后前一张已落回")

	# R2：命中某张牌 60ms 即切换（旧实现固定 110ms，跟手性差）
	scene.set("_hover_idx", -1)
	scene.set("_hover_pending_idx", -1)
	scene.call("_kill_hover_tween", b0)
	b0.position.y = base.y
	var core: Vector2 = base + Vector2(20.0, 40.0)
	scene.call("_update_hover_at", core)
	scene.set("_hover_pending_at",
		int(scene.get("_hover_pending_at")) - (int(scene.HOVER_SWITCH_DELAY_MS) + 1))
	scene.call("_update_hover_at", core)
	_check(int(scene.get("_hover_idx")) == 0,
		"R2 命中牌 %dms 即切换（跟手）" % int(scene.HOVER_SWITCH_DELAY_MS))
	_check(int(scene.HOVER_SWITCH_DELAY_MS) < 110, "R2 切换阈值已从 110ms 下调")

	# R2b：容器内但不在任何牌上（牌列下方）→ 用留出档延迟，底边抖动不落牌
	var below: Vector2 = base + Vector2(20.0, 140.0)
	scene.call("_update_hover_at", below)
	scene.set("_hover_pending_at",
		int(scene.get("_hover_pending_at")) - (int(scene.HOVER_SWITCH_DELAY_MS) + 1))
	scene.call("_update_hover_at", below)
	_check(int(scene.get("_hover_idx")) == 0, "R2b 牌列下方未达留出延迟，保持抬起")
	scene.set("_hover_pending_at",
		int(scene.get("_hover_pending_at")) - (int(scene.HOVER_LEAVE_DELAY_MS) + 1))
	scene.call("_update_hover_at", below)
	_check(int(scene.get("_hover_idx")) == -1, "R2b 超过留出延迟后落回")
	_check(int(scene.HOVER_LEAVE_DELAY_MS) > int(scene.HOVER_SWITCH_DELAY_MS),
		"R2b 留出档比切换档更保守")

	# R3：位置由补间推进，不再同帧瞬移
	scene.set("_hover_idx", -1)
	scene.call("_kill_hover_tween", b0)
	b0.position.y = base.y
	scene.call("_on_hand_card_hover", b0, true)
	_check(abs(b0.position.y - base.y) < 0.01, "R3 悬停当帧不瞬移（补间推进）")
	await _wait_hover_anim(scene)
	_check(abs(b0.position.y - (base.y - 20.0)) < 0.01,
		"R3 补间结束到达上浮位 (y=%.2f)" % b0.position.y)
	scene.call("_on_hand_card_hover", b0, false)
	await _wait_hover_anim(scene)
	_check(abs(b0.position.y - base.y) < 0.01, "R3 落下补间结束复位 (y=%.2f)" % b0.position.y)

	# R3b：重排必须先杀补间，否则牌会被动画拉回旧坐标
	scene.call("_on_hand_card_hover", b0, true)
	scene.call("_layout_hand_cards")
	_check(abs(b0.position.y - base.y) < 0.01, "R3b 重排立即覆盖补间位置（无回弹）")
	await _wait_hover_anim(scene)
	_check(abs(b0.position.y - base.y) < 0.01,
		"R3b 补间已终止，重排后位置稳定 (y=%.2f)" % b0.position.y)
	scene.set("_hover_idx", -1)

	# R4：手牌上沿 14px 容错带（贴边滑过不落牌，越界才复位）
	var gr: Rect2 = scene.hand_container.get_global_rect()
	_check(bool(scene.call("_hover_keep_above",
			Vector2(gr.position.x + 10.0, gr.position.y - 8.0), gr)),
		"R4 顶边 8px 内仍视为在牌上")
	_check(not bool(scene.call("_hover_keep_above",
			Vector2(gr.position.x + 10.0, gr.position.y - int(scene.HOVER_EXIT_GRACE) - 1.0), gr)),
		"R4 超出容错带即复位")
	_check(not bool(scene.call("_hover_keep_above",
			Vector2(gr.position.x - 2.0, gr.position.y - 8.0), gr)),
		"R4 横向移出牌列不复位判定（交回常规路径）")


# ---- 警告 toast：右栏空白格，不压手牌 / 操作区 / 日志 ----
func _test_warning_toast(scene) -> void:
	var gp = scene.get_node_or_null("GamePage")
	var toast = gp.get_node_or_null("ToastLayer") if gp else null
	_check(toast != null, "警告 toast：ToastLayer 存在")
	if toast == null:
		return

	scene.call("_show_center_warning", "第一行提示\n第二行提示")
	var box = scene.get("_warning_toast")
	_check(box != null and is_instance_valid(box), "警告 toast 已创建")
	if box == null or not is_instance_valid(box):
		return
	_check(box.get_parent() == toast, "警告 toast 挂在 ToastLayer")
	_check(box.visible, "警告 toast 显示")

	var want: Rect2 = scene.WARNING_TOAST_RECT
	var got := Rect2(box.position, box.size)
	_check(got.position.is_equal_approx(want.position) and got.size.is_equal_approx(want.size),
		"toast 位于右栏空白格 %s（实际 %s）" % [str(want), str(got)])
	_check(box.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"toast 不拦截鼠标（不挡手牌点击）")

	var sb = box.get_theme_stylebox("panel")
	_check(sb is StyleBoxFlat, "toast 使用 StyleBoxFlat")
	if sb is StyleBoxFlat:
		_check(sb.corner_radius_top_left == int(scene.PANEL_RADIUS)
			and sb.border_width_left == int(scene.BORDER_W_ACTIVE),
			"toast 走视觉规范（圆角 %d / 描边 %dpx）"
				% [int(scene.PANEL_RADIUS), int(scene.BORDER_W_ACTIVE)])
		_check(sb.border_color.is_equal_approx(Color(0.906, 0.298, 0.235, 1.0)),
			"toast 描边为警告红 (%s)" % str(sb.border_color))

	for n in ["HandContainer", "ActionPanel", "CardInfoLabel", "InfoLabel",
			"LogLabel", "TutorialLabel", "DeckCountLabel"]:
		var c = gp.get_node_or_null(n)
		if c == null or not c.visible:
			continue
		var cr := Rect2(c.position, c.size)
		_check(not cr.intersects(got),
			"toast 不与 %s 重叠 (toast=%s node=%s)" % [n, str(got), str(cr)])

	var vp: Rect2 = scene.get_viewport_rect()
	_check(vp.encloses(got), "toast 完整落在窗口内")

	# 单例复用：连续报错只更新文本，不叠框
	var cnt: int = toast.get_child_count()
	scene.call("_show_center_warning", "第二条（覆盖前一条）")
	_check(toast.get_child_count() == cnt,
		"连续报错不叠框（子节点数 %d）" % toast.get_child_count())
	var lbl = scene.get("_warning_label")
	_check(lbl != null and lbl.text == "第二条（覆盖前一条）", "toast 文本更新为最新一条")

	scene.call("_hide_warning_toast")
	_check(not box.visible, "开局/收尾时警告 toast 可隐藏")


# ---- 左上状态栏：只放常驻状态、4 行硬上限，一次性消息统一走 toast（P14-E）----
# 历史 bug：_show_info() 把「牌不够大！/ Σ…」拼在状态后面，第 5 行溢出到 y=152 的
# 「桌面: …」上，真机截图里就是那团压住的灰字。
# §2 之后这块 Label 整块退休（visible = false）：玩家链 / 人机手牌改由席位卡承担，
# 但节点与 4 行上限都保留 —— _update_info_label 照常写文本，verify_game_mode 也还读它。
func _test_info_label_budget(scene) -> void:
	var info: Label = scene.info_label
	_check(info != null, "InfoLabel 节点仍在（§2 起整块隐藏，节点不删）")
	if info == null:
		return
	_check(not info.visible, "§2：InfoLabel 已隐藏（玩家链改由席位卡承担）")
	_check(info.max_lines_visible == scene.INFO_LABEL_MAX_LINES,
		"状态栏设了 %d 行上限（实际 %d）" % [scene.INFO_LABEL_MAX_LINES, info.max_lines_visible])
	_check(info.clip_text, "状态栏开启 clip_text（超长也不越界）")

	# §3.7：18 号「桌面: …」大字已删除，中央第一行就是小卡行（顶 287）；
	# 状态栏底 60 与它之间还隔着席位卡带，两者绝不可能叠。
	var content_top: float = LayoutScript.table_content_rect().position.y
	var info_bottom: float = info.position.y + info.size.y
	_check(info_bottom <= content_top,
		"状态栏底边 %.1f 不越过中央内容顶边 %.1f" % [info_bottom, content_top])
	_check(scene.find_child("TableLabel", true, false) == null,
		"18 号牌型大字已删除（§3.7：牌型名并入副标题）")
	var sub_lbl: Label = scene.table_sub_label
	_check(sub_lbl != null
			and Rect2(sub_lbl.position, sub_lbl.size) == LayoutScript.table_sub_rect(),
		"副标题仍在 Layout.table_sub_rect() 上（%s）"
			% str(LayoutScript.table_sub_rect()))

	var before_text: String = info.text
	var before_lines: int = info.get_line_count()
	var long_msg := "牌不够大！\n原子序数和 16 大于桌面 9（数值越小牌越大）"
	scene.call("_show_info", long_msg)
	_check(not info.text.contains("牌不够大"),
		"拒绝原因不再挤进状态栏（%s）" % info.text.replace("\n", " / "))
	_check(info.get_line_count() == before_lines,
		"调用 _show_info 前后状态栏行数不变（%d）" % before_lines)
	_check(info.get_line_count() <= scene.INFO_LABEL_MAX_LINES,
		"状态栏行数不超上限（%d <= %d）" % [info.get_line_count(), scene.INFO_LABEL_MAX_LINES])
	_check(before_text != "" or info.text != "", "状态栏非空")
	# §2：玩家链改由席位卡承担 —— 卡数 = 玩家数 - 1（不含自己）
	var gm = scene.game_manager
	if gm != null:
		_check(scene.ui_seats.card_count() == gm.get_player_count() - 1,
			"席位卡张数 = 玩家数 - 1（%d 张 / %d 人）"
				% [scene.ui_seats.card_count(), gm.get_player_count()])
	var lbl = scene.get("_warning_label")
	_check(lbl != null and String(lbl.text).contains("牌不够大"),
		"同一条消息改由右栏 toast 承担（%s）" % (String(lbl.text).replace("\n", " / ") if lbl else "无"))


# ---- 视觉规范工厂：卡牌 / 按钮 / 提示框共用同一套圆角 · 描边 · 阴影 ----
func _test_style_factory(scene) -> void:
	var card = scene.call("_make_panel_style", "card")
	_check(card is StyleBoxFlat, "工厂返回 StyleBoxFlat")
	if not (card is StyleBoxFlat):
		return
	_check(card.corner_radius_top_left == int(scene.CARD_RADIUS)
		and card.corner_radius_bottom_right == int(scene.CARD_RADIUS),
		"卡牌圆角统一为 %d" % int(scene.CARD_RADIUS))
	_check(card.border_width_left == int(scene.BORDER_W), "卡牌描边 1px")
	_check(card.shadow_size == int(scene.SHADOW_SIZE), "卡牌带轻投影")
	_check(card.bg_color.is_equal_approx(Color(0.973, 0.976, 0.988, 1.0)),
		"卡牌底色 #F8F9FC 未变")
	_check(card.border_color.is_equal_approx(Color(0.63, 0.66, 0.71, 1.0)),
		"卡牌描边 #A1A8B5 未变")

	var sel = scene.call("_make_panel_style", "card_selected")
	_check(sel.bg_color.is_equal_approx(Color(1.0, 1.0, 0.82, 1.0))
		and sel.border_color.is_equal_approx(Color(0.9, 0.65, 0.1, 1.0)),
		"选中态颜色不变（浅黄 / 橙金）")
	_check(sel.border_width_left == int(scene.BORDER_W_ACTIVE), "选中态描边 2px")

	var hov = scene.call("_make_panel_style", "card_hover")
	_check(hov.bg_color.is_equal_approx(Color(0.9, 0.93, 0.98, 1.0))
		and hov.border_color.is_equal_approx(Color(0.35, 0.55, 0.85, 1.0)),
		"悬停态颜色不变（浅蓝 / 主题蓝）")
	var hsel = scene.call("_make_panel_style", "card_hover_selected")
	_check(hsel.bg_color.is_equal_approx(Color(1.0, 0.98, 0.72, 1.0))
		and hsel.border_color.is_equal_approx(Color(0.85, 0.55, 0.0, 1.0)),
		"选中悬停仍是黄色系（不盖掉选中态）")

	var mini = scene.call("_make_panel_style", "mini_card")
	_check(mini.corner_radius_top_left == int(scene.CARD_RADIUS) and mini.shadow_size == 0,
		"桌面小卡同圆角、无投影（密度高）")
	var mini_h = scene.call("_make_panel_style", "mini_card_hover")
	_check(mini_h.bg_color.is_equal_approx(Color(0.9, 0.93, 0.98, 0.95)),
		"小卡悬停底色不变")

	var btn = scene.call("_make_panel_style", "button")
	_check(btn.corner_radius_top_left == int(scene.BUTTON_RADIUS)
		and btn.shadow_size == int(scene.SHADOW_SIZE),
		"按钮圆角 BUTTON_RADIUS(%d)（比卡牌小一档）/ 投影同卡牌" % int(scene.BUTTON_RADIUS))
	_check(btn.corner_radius_top_left < int(scene.CARD_RADIUS),
		"按钮圆角必须小于卡牌圆角（尺寸更小，8px 会显得过圆）")
	_check(btn.content_margin_left == 10 and btn.content_margin_top == 6, "按钮内边距 10/6")

	var warn = scene.call("_make_panel_style", "toast_warning")
	var info = scene.call("_make_panel_style", "toast_info")
	_check(warn.corner_radius_top_left == int(scene.PANEL_RADIUS)
		and info.corner_radius_top_left == int(scene.PANEL_RADIUS),
		"提示框圆角走面板规范 %d" % int(scene.PANEL_RADIUS))
	_check(warn.border_width_left == int(scene.BORDER_W_ACTIVE)
		and info.border_width_left == int(scene.BORDER_W_ACTIVE),
		"提示框描边 2px")

	# 真实控件必须来自工厂
	if not scene.hand_buttons.is_empty():
		var sb = scene.hand_buttons[0].get_theme_stylebox("normal")
		_check(sb is StyleBoxFlat and sb.corner_radius_top_left == int(scene.CARD_RADIUS),
			"手牌实际样式来自工厂（圆角 %d）" % int(scene.CARD_RADIUS))


# ---------------- 化合价文本：多价元素不画出卡边 ----------------
# 历史 bug：CardValence 直接拼 card.common_valence。"-1 +1 +3 +5 +7"（Cl）在 13px 下实测 85px，
# 正好等于整张卡宽；触屏 15px 达 98px；紧凑档 label 只有 44 宽 → 文字画到卡片外面。
func _test_valence_fit(scene) -> void:
	var cl_card = null
	var h_card = null
	for e in CardDatabaseScript.get_element_data():
		var card = CardDataScript.new(e[0], e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8], e[9], e[10], e[11], e[12])
		if card.symbol == "Cl":
			cl_card = card
		elif card.symbol == "H":
			h_card = card
	_check(cl_card != null and h_card != null, "价态自适应：Cl / H 数据可取")
	if cl_card == null or h_card == null:
		return

	var btn = scene.call("_build_card_button", cl_card, 0)
	scene.hand_container.add_child(btn)
	var chip = btn.get_node_or_null("CardValenceChip")
	var val: Label = chip.get_node_or_null("CardValence") if chip else null
	if chip == null or val == null:
		_check(false, "价态自适应：CardValenceChip / CardValence 节点缺失")
		btn.queue_free()
		return

	# 1) 全宽卡：可用宽 = 85 - CARD_VAL_CHIP_PAD*2(10) = 75（文字两侧各留 5px 粉底余量）
	var w_full: float = _measure_valence(scene, val)
	_check(w_full <= 75.0, "Cl 全宽卡价态不溢出（实测 %.1f ≤ 75）" % w_full)
	_check(val.clip_text, "价态 Label 打开 clip_text 兜底（任何数据都不画出卡边）")

	# 2) 紧凑档：可用宽 = 44 - 10 = 34，且只留两端价（P14-A：不再带 "…"）
	scene.call("_apply_card_compact", btn, true)
	var w_compact: float = _measure_valence(scene, val)
	_check(w_compact <= 34.0, "Cl 紧凑档价态不溢出（实测 %.1f ≤ 34，当前 \"%s\"）" % [w_compact, val.text])
	_check(val.text == "-1 +7", "紧凑档只留两端价（实际 \"%s\"）" % val.text)
	_check(val.get_theme_font_size("font_size") >= 12,
		"紧凑档价态不缩成糊字（实际 %d ≥ 12）" % val.get_theme_font_size("font_size"))

	# 3) 双 / 单价元素不降级
	_check(scene._format_valence_full([2, 3]) == "+2 +3", "双价元素仍显示全价（Fe → +2 +3）")
	# 4) 两个价以内原样返回（不动数据顺序）；3 个以上才排序取首尾，且不再附加省略号
	_check(scene._format_valence_pair([1, -1]) == "+1 -1",
		"pair 两价原样返回（H=[1,-1] → \"+1 -1\"，实际 \"%s\"）" % scene._format_valence_pair([1, -1]))
	_check(scene._format_valence_pair([-1, 1, 3, 5, 7]) == "-1 +7",
		"pair 多价排序取首尾（Cl → \"-1 +7\"，实际 \"%s\"）" % scene._format_valence_pair([-1, 1, 3, 5, 7]))
	_check(not scene._format_valence_pair([-1, 1, 3, 5, 7]).contains("…"),
		"pair 多价不带省略号（P14-A 视觉回归）")
	# 5) 帮助页图鉴与卡面同源（不再各写一套裁剪）
	_check(scene.call("_help_valence_text", cl_card) == scene._format_valence_pair(cl_card.common_valence),
		"帮助页图鉴价态与卡面同一套裁剪")
	btn.queue_free()


func _measure_valence(scene, lbl: Label) -> float:
	var fs: int = lbl.get_theme_font_size("font_size")
	return scene._valence_width(lbl.get_theme_font("font"), lbl.text, fs)


# 取指定元素的 CardData（29 种数据只读，不碰对局状态）
func _find_card(symbol: String):
	for e in CardDatabaseScript.get_element_data():
		if e[0] == symbol:
			return CardDataScript.new(e[0], e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8], e[9], e[10], e[11], e[12])
	return null


# ---------------- A1：卡面价态圆底 ----------------
# 纯文字在白卡上偏「漂」，加一层极浅暖底把价态托起来；宽度必须跟着实测文字宽走 ——
# 写死 85 的话，紧凑档（文字只有 32px）会盖住相邻牌露出的窄条。
func _test_valence_chip(scene) -> void:
	var cl_card = _find_card("Cl")
	if cl_card == null:
		_check(false, "价态圆底：Cl 数据可取")
		return
	var btn = scene.call("_build_card_button", cl_card, 0)
	scene.hand_container.add_child(btn)
	var chip = btn.get_node_or_null("CardValenceChip")
	var val: Label = chip.get_node_or_null("CardValence") if chip else null
	_check(chip != null, "价态圆底节点存在（CardValenceChip）")
	_check(val != null, "价态文字节点存在（CardValence）")
	if chip == null or val == null:
		btn.queue_free()
		return
	_check(val.get_parent() == chip,
		"粉底是文字父节点（同体，不可能再错位）")
	var sb = chip.get_theme_stylebox("panel")
	_check(sb is StyleBoxFlat and sb.corner_radius_top_left == int(scene.CHIP_RADIUS),
		"价态圆底走工厂（圆角 CHIP_RADIUS=%d）" % int(scene.CHIP_RADIUS))
	_check(chip.mouse_filter == Control.MOUSE_FILTER_IGNORE, "价态圆底不吃鼠标（不挡牌面点击）")
	var fit_w: float = float(val.get_meta("fit_w", 0.0))
	var expect_w: float = minf(fit_w + scene.CARD_VAL_CHIP_PAD * 2.0, float(chip.get_meta("row_w", 85.0)))
	_check(absf(chip.size.x - expect_w) < 0.5,
		"圆底宽度 = 实测文字宽 + padding（fit=%.1f chip=%.1f expect=%.1f）" % [fit_w, chip.size.x, expect_w])
	# 紧凑档：chip 必须跟着 44px 行宽一起收，且文字仍在粉底内居中
	scene.call("_apply_card_compact", btn, true)
	var fit_w2: float = float(val.get_meta("fit_w", 0.0))
	var expect_w2: float = minf(fit_w2 + scene.CARD_VAL_CHIP_PAD * 2.0, float(chip.get_meta("row_w", 44.0)))
	_check(absf(chip.size.x - expect_w2) < 0.5
			and chip.position.x >= float(chip.get_meta("row_x", 6.0)) - 0.5
			and chip.position.x + chip.size.x <= float(chip.get_meta("row_x", 6.0)) + float(chip.get_meta("row_w", 44.0)) + 0.5,
		"紧凑档圆底不越出行宽（chip=%.1f x=%.1f w=%.1f）" % [chip.size.x, chip.position.x, expect_w2])
	_check(val.size.x == chip.size.x and absf(val.position.x) < 0.01,
		"紧凑档文字仍铺满粉底（label w=%.1f @x=%.1f）" % [val.size.x, val.position.x])
	btn.queue_free()


# ---------------- A1：日志底板（半透明圆角 + 与日志同显隐） ----------------
func _test_log_panel(scene) -> void:
	var page = scene.game_page
	var panel = page.get_node_or_null("LogPanel") if page else null
	_check(panel is Panel, "日志底板节点存在（LogPanel）")
	if panel == null or scene.log_label == null:
		return
	_check(panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "日志底板不吃鼠标（不挡手牌 / 按钮）")
	var sb = panel.get_theme_stylebox("panel")
	_check(sb is StyleBoxFlat and sb.bg_color.a > 0.3 and sb.bg_color.a < 1.0,
		"日志底板半透明（alpha=%.2f）" % (sb.bg_color.a if sb is StyleBoxFlat else -1.0))
	_check(sb is StyleBoxFlat and sb.corner_radius_top_left == int(scene.PANEL_RADIUS),
		"日志底板走面板规范（圆角 %d）" % int(scene.PANEL_RADIUS))
	_check(panel.get_index() < scene.log_label.get_index(), "日志底板画在文字之下")
	var r_label: Rect2 = Rect2(scene.log_label.position, scene.log_label.size)
	var r_panel: Rect2 = Rect2(panel.position, panel.size)
	_check(r_panel.encloses(r_label), "日志底板完整包住 LogLabel（%s ⊇ %s）" % [str(r_panel), str(r_label)])
	# 右栏同一格互斥：规则提醒占位时，日志与底板必须一起让位
	scene._level0_set_rule_tips_visible(true)
	_check(not panel.visible and not scene.log_label.visible, "规则提醒占位时底板与日志一起隐藏")
	scene._level0_set_rule_tips_visible(false)
	_check(panel.visible and scene.log_label.visible, "规则提醒退场后底板与日志一起恢复")
	scene._ensure_log_panel()
	_check(page.get_node_or_null("LogPanel") == panel, "重复 _ensure_log_panel 幂等（不叠第二块）")



