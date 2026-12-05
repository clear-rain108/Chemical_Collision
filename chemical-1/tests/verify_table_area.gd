# ============================================================
# tests/verify_table_area.gd
# 牌桌区（M1 → §1 → §3.2）回归锁：桌面底板 / 内层虚线 + 网格 / 大字 + 副标题 /
# 出牌槽 / 牌库堆 / 弃牌 chip
#
#   1) 桌面底板是 GamePage 的第 1 个子节点（背景之后、所有静态文字之前）——
#      挂错位置就会盖住教程文本或状态栏，纯几何断言查不出来（M0 踩过的坑）
#   2) 底板铺满牌桌带：托住日志抽屉 / 提示条 / 教程文本带，又不越过手牌带与状态栏
#   3) 底板内层虚线框比板小一圈、周期表网格 7 条竖线等距（§1 新增）
#   4) 板内各块（大字 / 副标题 / 出牌槽 / 牌库堆 / 弃牌 chip / 内层虚线框）互不相交，且全在板里
#   5) 出牌槽纯函数：单张居中、多张压缩、顺序从左到右、不出可用区
#   6) 桌面小卡的实际位置 == Layout.table_slot_rects()（写死的旧槽位已删除）
#   7) 牌库堆数字跟着 db.get_remaining_count() 走（抽空 → 压暗到 0.45 透明度）
#
# 运行：godot --headless --path . --script tests/verify_table_area.gd
# ============================================================
extends SceneTree

const LayoutScript = preload("res://scripts/ui/Layout.gd")
const CardPatternsScript = preload("res://scripts/CardPatterns.gd")

var fails: int = 0
var scene = null


func _init():
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


func _approx(a: float, b: float) -> bool:
	return absf(a - b) < 0.01


func _node_rect(c: Control) -> Rect2:
	return Rect2(c.position, c.size)


# 牌桌框的子节点是相对框定位的 → 换算成画布坐标
func _inner_rect(c: Control) -> Rect2:
	if scene.table_frame == null or not is_instance_valid(scene.table_frame):
		return Rect2()
	return Rect2(scene.table_frame.position + c.position, c.size)


func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_frame_rect()
	_test_draw_order()
	_test_neighbors()
	_test_inner_parts()
	_test_slot_math()
	await _test_live_cards()
	_test_deck_pile()
	_test_center_panel()

	if fails == 0:
		print("ALL TABLE AREA TESTS PASSED")
	else:
		print("%d TABLE AREA TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. 牌桌框本体 ----------------
func _test_frame_rect() -> void:
	var gp = scene.get_node_or_null("GamePage")
	_check(gp != null, "GamePage 存在")
	var frame: Panel = scene.table_frame
	_check(frame != null and is_instance_valid(frame), "牌桌框 TableFrame 已建（_build_table_decor）")
	if frame == null or not is_instance_valid(frame):
		return
	_check(frame.get_parent() == gp, "牌桌框挂在 GamePage 上（跟随页面显隐）")
	_check(_node_rect(frame) == LayoutScript.table_frame(),
		"牌桌框 = Layout.table_frame() %s（实际 %s）"
			% [str(LayoutScript.table_frame()), str(_node_rect(frame))])
	_check(frame.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"牌桌框不吃点击（mouse_filter = IGNORE）")
	_check(LayoutScript.board_band().encloses(_node_rect(frame)),
		"牌桌框整体落在牌桌带 %s 内" % str(LayoutScript.board_band()))
	# 幂等：重复构建不叠框
	var before: int = gp.get_child_count()
	scene.call("_build_table_decor")
	_check(gp.get_child_count() == before, "重复 _build_table_decor() 不重复建节点")

	# §1 视觉：圆角 18 / 描边 1px / 无阴影 —— 它是一整张「桌子」，不是浮起来的卡片
	var sb = frame.get_theme_stylebox("panel")
	_check(sb is StyleBoxFlat, "底板使用 StyleBoxFlat（实际 %s）" % str(sb))
	if sb is StyleBoxFlat:
		_check(sb.corner_radius_top_left == LayoutScript.TABLE_RADIUS,
			"底板圆角 %d（实际 %d）" % [LayoutScript.TABLE_RADIUS, sb.corner_radius_top_left])
		_check(sb.border_width_left == 1 and sb.border_width_top == 1,
			"底板描边 1px（实际 %d/%d）" % [sb.border_width_left, sb.border_width_top])
		_check(sb.shadow_size == 0, "底板无阴影（实际 shadow_size=%d）" % sb.shadow_size)
		_check(sb.bg_color.a > 0.9, "底板接近不透明（alpha %.2f）" % sb.bg_color.a)



# ---------------- 2. 树序：框必须在所有静态文字之前 ----------------
func _test_draw_order() -> void:
	var frame: Panel = scene.table_frame
	if frame == null or not is_instance_valid(frame):
		return
	var gp = frame.get_parent()
	var idx: int = frame.get_index()
	_check(idx == 1, "牌桌框是 GamePage 的第 1 个子节点（在背景之后），实际 index=%d" % idx)
	var bg = gp.get_node_or_null("GameBackground")
	_check(bg == null or bg.get_index() < idx, "牌桌框画在背景之上")
	# 所有会落到框里的静态文字 / 手牌容器都必须画在框之上
	for n in ["InfoLabel", "TutorialLabel", "HandLabel", "HandContainer",
			"ActionPanel", "CardInfoLabel", "LogLabel"]:
		var c: Control = gp.get_node_or_null(n)
		if c == null:
			continue
		_check(c.get_index() > idx,
			"%s 画在牌桌框之上（index %d > %d）" % [n, c.get_index(), idx])
	# 运行时小卡在 ContentLayer 里，整层都在静态节点之后
	var cl = scene._layer(0)
	_check(cl != null and cl.get_index() > idx, "ContentLayer（小卡所在层）画在牌桌框之上")


# ---------------- 3. 底板托住桌内各块（§1）----------------
# M1 时代这里是「框的四邻都让开」；§1 起底板铺满牌桌带，席位卡 / 教程文本 / 日志抽屉 /
# 操作按钮全部浮在它上面 —— 相交才是对的，谁盖谁由树序决定（见 _test_draw_order）。
func _test_neighbors() -> void:
	var frame_rect: Rect2 = LayoutScript.table_frame()
	var drawer := Rect2(LayoutScript.LOG_LEFT, LayoutScript.LOG_TOP_MIN,
		LayoutScript.LOG_W, LayoutScript.LOG_BOTTOM - LayoutScript.LOG_TOP_MIN)
	_check(frame_rect.encloses(drawer),
		"桌面底板包住日志抽屉最高形态（%s ⊇ %s）" % [str(frame_rect), str(drawer)])
	_check(frame_rect.encloses(LayoutScript.hint_strip()),
		"桌面底板包住提示条 %s" % str(LayoutScript.hint_strip()))
	_check(frame_rect.encloses(LayoutScript.tutorial_band()),
		"桌面底板包住教程文本带 %s" % str(LayoutScript.tutorial_band()))
	var tallest := Rect2(LayoutScript.ACTION_LEFT, LayoutScript.ACTION_TOP_MIN,
		LayoutScript.ACTION_W, LayoutScript.ACTION_BOTTOM - LayoutScript.ACTION_TOP_MIN)
	_check(frame_rect.intersects(tallest),
		"操作面板列压在底板右下角上（§1 的预期重叠，不是缺陷）")
	_check(tallest.end.y > frame_rect.end.y,
		"操作面板列比底板更长（下沿 %.0f > 板底 %.0f）→ 必须画在底板之上"
			% [tallest.end.y, frame_rect.end.y])
	_check(frame_rect.end.x > LayoutScript.ACTION_LEFT,
		"底板右沿 %.0f 越过操作面板列左 %.0f（整张桌子铺满）"
			% [frame_rect.end.x, LayoutScript.ACTION_LEFT])
	# 三条硬边界：不许压手牌带 / 不许越过「我的手牌:」/ 不许顶到状态栏
	_check(not frame_rect.intersects(LayoutScript.hand_band()), "桌面底板不压手牌带")
	_check(frame_rect.end.y <= LayoutScript.HAND_LABEL_TOP + 0.01,
		"桌面底板底 %.0f ≤ 「我的手牌:」顶 %.0f"
			% [frame_rect.end.y, LayoutScript.HAND_LABEL_TOP])
	_check(frame_rect.position.y > LayoutScript.STATUS_H,
		"桌面底板顶 %.0f 在状态栏底 %.0f 之下"
			% [frame_rect.position.y, LayoutScript.STATUS_H])



# ---------------- 4. 框内三块 ----------------
func _test_inner_parts() -> void:
	var frame: Panel = scene.table_frame
	if frame == null or not is_instance_valid(frame):
		return
	var frame_rect: Rect2 = _node_rect(frame)
	# §3.2 副标题：它不是底板的子节点（画布坐标的 Label，与 TableLabel 同层），
	# 但几何仍然只有一个真源 —— Layout.table_sub_rect()
	var sub: Label = scene.table_sub_label
	_check(sub != null and is_instance_valid(sub), "桌面副标题 TableSubLabel 已建（§3.2）")
	if sub != null and is_instance_valid(sub):
		_check(_node_rect(sub) == LayoutScript.table_sub_rect(),
			"副标题落在 Layout.table_sub_rect() %s（实际 %s）"
				% [str(LayoutScript.table_sub_rect()), str(_node_rect(sub))])
		_check(frame_rect.encloses(_node_rect(sub)), "副标题在框内")
		_check(sub.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER,
			"副标题水平居中（与大字 / 小卡同一轴线）")
		_check(sub.get_theme_font_size("font_size") == 10,
			"副标题 10 号字（实际 %d）" % sub.get_theme_font_size("font_size"))
		_check(sub.mouse_filter == Control.MOUSE_FILTER_IGNORE, "副标题不吃点击")
	# §3.2 弃牌 chip：底板子节点（与牌库堆同列），只写张数不画牌面
	var chip: Panel = scene.discard_chip
	_check(chip != null and is_instance_valid(chip), "弃牌计数 DiscardChip 已建（§3.2）")
	if chip != null and is_instance_valid(chip):
		_check(chip.get_parent() == frame, "弃牌 chip 是牌桌框的子节点（跟着桌面走）")
		_check(_inner_rect(chip) == LayoutScript.table_chip_rect(),
			"弃牌 chip 落在 Layout.table_chip_rect() %s（实际 %s）"
				% [str(LayoutScript.table_chip_rect()), str(_inner_rect(chip))])
		_check(frame_rect.encloses(_inner_rect(chip)), "弃牌 chip 在框内")
		_check(not _inner_rect(chip).intersects(LayoutScript.deck_pile_rect()),
			"弃牌 chip 不叠牌库堆")
		_check(not _inner_rect(chip).intersects(LayoutScript.table_slot_area()),
			"弃牌 chip 不叠出牌槽（放右侧列才永远不压牌）")
		_check(chip.mouse_filter == Control.MOUSE_FILTER_IGNORE, "弃牌 chip 不吃点击")
	var chip_lbl: Label = scene.discard_chip_label
	_check(chip_lbl != null and is_instance_valid(chip_lbl), "弃牌张数 DiscardChipLabel 已建")
	if chip_lbl != null and is_instance_valid(chip_lbl):
		_check(chip_lbl.text.begins_with("弃牌"), "chip 文案以「弃牌」开头（%s）" % chip_lbl.text)
	var pile: Panel = scene.deck_pile
	_check(pile != null and is_instance_valid(pile), "牌库堆 DeckPile 已建")
	if pile != null and is_instance_valid(pile):
		_check(pile.get_parent() == frame, "牌库堆是牌桌框的子节点")
		_check(_inner_rect(pile) == LayoutScript.deck_pile_rect(),
			"牌库堆落在 Layout.deck_pile_rect() %s（实际 %s）"
				% [str(LayoutScript.deck_pile_rect()), str(_inner_rect(pile))])
		_check(frame_rect.encloses(_inner_rect(pile)), "牌库堆在框内")
		_check(not _inner_rect(pile).intersects(LayoutScript.table_slot_area()),
			"牌库堆与出牌槽不相交")
		_check(pile.mouse_filter == Control.MOUSE_FILTER_IGNORE, "牌库堆不吃点击")
		# §3.3 三叠：三张卡背按 i 升序挂在牌堆下 —— 后加的画在上面，前牌就是最后一张
		var backs: Array = []
		for c in pile.get_children():
			if String(c.name).begins_with("DeckPileBack"):
				backs.append(c)
		_check(backs.size() == LayoutScript.TABLE_PILE_DEPTH,
			"牌库堆是 %d 叠（实际 %d 张卡背）"
				% [LayoutScript.TABLE_PILE_DEPTH, backs.size()])
		if backs.size() == LayoutScript.TABLE_PILE_DEPTH:
			var layers_ok := true
			var styles_ok := true
			for i in range(backs.size()):
				var b: Panel = backs[i]
				var br := Rect2(frame.position + pile.position + b.position, b.size)
				if br != LayoutScript.deck_pile_layer_rect(i):
					layers_ok = false
				if not (b.get_theme_stylebox("panel") is StyleBoxFlat):
					styles_ok = false
			_check(layers_ok, "三张卡背逐张落在 Layout.deck_pile_layer_rect(i)")
			_check(styles_ok, "三张卡背都是 StyleBoxFlat（同一份卡背观感）")
			var front: Panel = backs[backs.size() - 1]
			_check(Rect2(frame.position + pile.position + front.position, front.size)
					== LayoutScript.deck_pile_face_rect(),
				"前牌 = Layout.deck_pile_face_rect() %s" % str(LayoutScript.deck_pile_face_rect()))
			# 后两张压暗一档 → 才看得出是「一摞」，不是一张厚边框
			_check(backs[0].modulate.a < front.modulate.a - 0.01,
				"后两张压暗一档（%.2f < 前牌 %.2f）"
					% [backs[0].modulate.a, front.modulate.a])
	var cnt: Label = scene.deck_pile_label
	_check(cnt != null and is_instance_valid(cnt), "「牌库 N」小标题 DeckPileLabel 已建（§3.3）")
	if cnt != null and is_instance_valid(cnt):
		_check(cnt.get_parent() == frame, "「牌库 N」是牌桌框的子节点（与弃牌 chip 同层）")
		_check(_inner_rect(cnt) == LayoutScript.deck_pile_text_rect(),
			"「牌库 N」落在 Layout.deck_pile_text_rect() %s（实际 %s）"
				% [str(LayoutScript.deck_pile_text_rect()), str(_inner_rect(cnt))])
		_check(cnt.get_theme_font_size("font_size") == 10,
			"「牌库 N」10 号字（实际 %d）" % cnt.get_theme_font_size("font_size"))
		_check(not _inner_rect(cnt).intersects(LayoutScript.deck_pile_rect()),
			"「牌库 N」不叠牌堆（它在外包框之外）")
		if chip != null and is_instance_valid(chip):
			_check(absf(_inner_rect(cnt).end.x - _inner_rect(chip).end.x) < 0.01,
				"「牌库 N」与弃牌 chip 右沿对齐（%.0f / %.0f）"
					% [_inner_rect(cnt).end.x, _inner_rect(chip).end.x])
			_check(not _inner_rect(cnt).intersects(_inner_rect(chip)),
				"「牌库 N」不叠弃牌 chip")
	# 内层虚线框（§1）：底板的子节点，坐标相对底板，比板小一圈；不吃点击
	var inner_node: Control = frame.get_node_or_null("TableInner")
	_check(inner_node != null, "内层虚线框 TableInner 已建")
	if inner_node != null:
		_check(inner_node.get_parent() == frame, "内层虚线框是底板的子节点（坐标相对底板）")
		_check(_inner_rect(inner_node) == LayoutScript.table_inner(),
			"内层虚线框落在 Layout.table_inner() %s（实际 %s）"
				% [str(LayoutScript.table_inner()), str(_inner_rect(inner_node))])
		_check(inner_node.mouse_filter == Control.MOUSE_FILTER_IGNORE, "内层虚线框不吃点击")
		_check(frame_rect.encloses(_inner_rect(inner_node)), "内层虚线框在底板里")
	# 周期表网格：7 条等距竖线，全部落在内框内（多一条少一条都是画歪）
	var gx: Array = LayoutScript.table_grid_x()
	_check(gx.size() == LayoutScript.TABLE_GRID_COLS - 1,
		"周期表网格 %d 条竖线（8 列 - 1）" % gx.size())
	var step: float = LayoutScript.table_inner().size.x / float(LayoutScript.TABLE_GRID_COLS)
	var even := true
	var inside := true
	for i in range(gx.size()):
		if absf(float(gx[i]) - (LayoutScript.table_inner().position.x + step * float(i + 1))) > 0.01:
			even = false
		if float(gx[i]) <= LayoutScript.table_inner().position.x \
				or float(gx[i]) >= LayoutScript.table_inner().end.x:
			inside = false
	_check(even, "网格竖线等距（步距 %.2f）" % step)
	_check(inside, "网格竖线都落在内框里")


# ---------------- 5. 出牌槽纯函数 ----------------
func _test_slot_math() -> void:
	var area: Rect2 = LayoutScript.table_slot_area()
	_check(LayoutScript.table_slot_rects(0).is_empty(), "0 张牌 → 无槽位")

	var one: Array = LayoutScript.table_slot_rects(1)
	_check(one.size() == 1, "1 张牌 → 1 个槽位")
	if one.size() == 1:
		var r: Rect2 = one[0]
		_check(r.size == Vector2(LayoutScript.MINI_W, LayoutScript.MINI_H),
			"槽位尺寸 = 小卡尺寸 %.0f×%.0f（实际 %s）"
				% [LayoutScript.MINI_W, LayoutScript.MINI_H, str(r.size)])
		_check(_approx(r.position.x, area.position.x + (area.size.x - r.size.x) * 0.5)
				and _approx(r.position.y, area.position.y),
			"单张牌在出牌槽内水平居中（实际 %s）" % str(r.position))
		_check(area.encloses(r), "槽位落在出牌槽可用区 %s 内" % str(area))

	for n in [2, 3, 5, 8]:
		var rects: Array = LayoutScript.table_slot_rects(n)
		var ordered := true
		var inside := true
		for i in range(rects.size()):
			if not area.encloses(rects[i]):
				inside = false
			if i > 0 and rects[i].position.x <= rects[i - 1].position.x:
				ordered = false
		_check(rects.size() == n, "%d 张牌 → %d 个槽位" % [n, rects.size()])
		_check(inside, "%d 张牌：每个槽位都在可用区内" % n)
		_check(ordered, "%d 张牌：槽位自左向右排列" % n)
		# 居中：首尾留白相等（容差 0.5px，float 除法误差）
		var left_pad: float = rects[0].position.x - area.position.x
		var right_pad: float = area.end.x - (rects[n - 1].position.x + rects[n - 1].size.x)
		_check(absf(left_pad - right_pad) <= 0.5,
			"%d 张牌：左右留白相等（%.2f vs %.2f）" % [n, left_pad, right_pad])
		_check(LayoutScript.table_slot_step(n) <= LayoutScript.MINI_STEP_MAX + 0.01,
			"%d 张牌：间距不超过上限 %.0f" % [n, LayoutScript.MINI_STEP_MAX])


# ---------------- 6. 实况小卡位置 ----------------
func _test_live_cards() -> void:
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	var gm = scene.game_manager
	_check(gm != null, "牌桌区实况：开局后 game_manager 已就绪")
	if gm == null:
		return
	if gm.get_current_player() == null or gm.get_current_player().get_hand_count() < 3:
		_check(false, "牌桌区实况：手牌不足 3 张")
		return
	var cp = gm.get_current_player()
	var cards: Array = [cp.hand[0], cp.hand[1], cp.hand[2]]
	gm.table_player_index = gm.get_current_player_index()
	gm.table_cards = cards
	gm.table_pattern = CardPatternsScript.CardPattern.ELEMENT
	scene.call("_update_table_label")

	var expect: Array = LayoutScript.table_slot_rects(3)
	_check(scene.table_card_buttons.size() == 3,
		"桌面打出 3 张 → 3 张小卡（实际 %d）" % scene.table_card_buttons.size())
	if scene.table_card_buttons.size() != 3:
		return
	var frame_rect: Rect2 = LayoutScript.table_frame()
	var aligned := true
	for i in range(3):
		var b: Control = scene.table_card_buttons[i]
		if not _approx(b.position.x, expect[i].position.x) or not _approx(b.position.y, expect[i].position.y):
			aligned = false
			print("  [slot %d] 期望 %s 实际 %s" % [i, str(expect[i].position), str(b.position)])
		if not frame_rect.encloses(Rect2(b.position, Vector2(LayoutScript.MINI_W, LayoutScript.MINI_H))):
			aligned = false
			print("  [slot %d] 小卡 %s 出了牌桌框 %s" % [i, str(b.position), str(frame_rect)])
	_check(aligned, "3 张小卡逐个落在 Layout.table_slot_rects(3) 上、且在牌桌框内")
	_check(scene.table_card_buttons[0].custom_minimum_size == Vector2(LayoutScript.MINI_W, LayoutScript.MINI_H),
		"小卡尺寸与 Layout.MINI_W/H 同源（%s）" % str(scene.table_card_buttons[0].custom_minimum_size))
	# 旧写死槽位（20..600 × 186..276）与日志抽屉重叠 —— 明确断言已经不可能
	var old_slot := Rect2(20.0, 186.0, 580.0, 90.0)
	var drawer := Rect2(LayoutScript.LOG_LEFT, LayoutScript.LOG_TOP_MIN,
		LayoutScript.LOG_W, LayoutScript.LOG_BOTTOM - LayoutScript.LOG_TOP_MIN)
	_check(old_slot.intersects(drawer), "（对照）旧槽位确实会被抽屉压住，已废弃")
	_check(not expect[0].intersects(drawer), "新槽位与抽屉最高形态不相交")

	gm.table_cards = []
	gm.table_player_index = -1
	gm.table_pattern = -1
	scene.call("_update_table_label")
	_check(scene.table_card_buttons.is_empty(), "清桌后小卡槽为空")


# ---------------- 7. 牌库堆数字 ----------------
func _test_deck_pile() -> void:
	var gm = scene.game_manager
	var cnt: Label = scene.deck_pile_label
	if gm == null or cnt == null or not is_instance_valid(cnt):
		_check(false, "牌库堆：label / game_manager 缺失")
		return
	var db = gm.get_database()
	_check(db != null, "牌库堆：CardDatabase 已就绪")
	if db == null:
		return
	scene.call("_update_table_decor")
	_check(cnt.text == "牌库 %d" % db.get_remaining_count(),
		"「牌库 N」= db.get_remaining_count()（%s vs %d）"
			% [cnt.text, db.get_remaining_count()])
	_check(scene.deck_pile.modulate.a > 0.99, "牌库还有牌 → 卡背不透明")

	# 抽走几张后必须跟着变（不是建的时候写一次就完事）
	var before: int = db.get_remaining_count()
	var drawn: Array = db.draw_cards(3)
	_check(drawn.size() == 3, "从牌库抽 3 张（实际 %d）" % drawn.size())
	scene.call("_update_table_decor")
	_check(cnt.text == "牌库 %d" % (before - drawn.size()),
		"抽牌后「牌库 N」跟着变（%s，期望 %d）" % [cnt.text, before - drawn.size()])

	# 抽空 → 0 + 整叠压暗
	db.draw_cards(db.get_remaining_count())
	scene.call("_update_table_decor")
	_check(cnt.text == "牌库 0", "牌库抽空后显示「牌库 0」（实际 %s）" % cnt.text)
	_check(absf(scene.deck_pile.modulate.a - 0.45) < 0.01,
		"牌库抽空后整叠压暗到 0.45（实际 %.2f）" % scene.deck_pile.modulate.a)
	_check(absf(cnt.modulate.a - 0.45) < 0.01,
		"牌库抽空后「牌库 N」一起压暗（实际 %.2f）" % cnt.modulate.a)


# ---------------- 8. 中央面板（§3.7）：副标题 / 弃牌 chip ----------------
func _test_center_panel() -> void:
	var gm = scene.game_manager
	var sub: Label = scene.table_sub_label
	var cl: Label = scene.discard_chip_label
	if gm == null or sub == null or cl == null:
		_check(false, "中央面板：节点或 game_manager 缺失")
		return

	# 空桌：中央一个字的正文都没有（18 号大字已删除），chip 0 且压暗
	gm.table_cards = []
	gm.table_player_index = -1
	gm.table_pattern = -1
	scene.call("_update_table_label")
	scene.call("_update_table_decor")
	_check(scene.find_child("TableLabel", true, false) == null,
		"18 号牌型大字已删除（§3.7）")
	_check(sub.text == "", "空桌不留上一手的副标题（实际「%s」）" % sub.text)
	_check(cl.text == "弃牌 0", "空桌 chip 显示「弃牌 0」（实际 %s）" % cl.text)
	_check(absf(scene.discard_chip.modulate.a - 0.6) < 0.01,
		"0 张时 chip 压暗到 0.6（实际 %.2f）" % scene.discard_chip.modulate.a)

	# 摆一手真实的牌：牌型名 + 谁打出 + 几张 都在副标题里
	var cp = gm.get_current_player()
	if cp == null or cp.get_hand_count() < 2:
		_check(false, "中央面板：当前玩家手牌不足 2 张")
		return
	gm.table_cards = [cp.hand[0], cp.hand[1]]
	gm.table_player_index = gm.get_current_player_index()
	gm.table_pattern = CardPatternsScript.CardPattern.ELEMENT
	scene.call("_update_table_label")
	var want_type: String = CardPatternsScript.get_pattern_name(CardPatternsScript.CardPattern.ELEMENT)
	_check(sub.text.begins_with(want_type),
		"副标题首位是牌型名（实际 %s，期望以「%s」开头）" % [sub.text, want_type])
	_check(sub.get_theme_font_size("font_size") == 10,
		"副标题 10 号字（实际 %d）" % sub.get_theme_font_size("font_size"))
	_check(not sub.text.contains("桌面: "), "副标题不再带「桌面: 」前缀（那段大字已删）")
	_check(sub.text.contains("打出"), "副标题写「谁打出」（%s）" % sub.text)
	_check(sub.text.contains("2 张"), "副标题写张数（%s）" % sub.text)
	_check(sub.text.contains(cp.player_name), "副标题带出牌者名字（%s）" % sub.text)

	# 弃牌 chip：数字必须来自引擎（AI 达上限自动弃牌不经过 UI，前端计数会漏）
	var d0: int = gm.get_discard_count()
	gm.player_discard_and_pass(gm.get_current_player_index(), cp.hand[0])
	_check(gm.get_discard_count() == d0 + 1,
		"弃牌后引擎计数 +1（%d → %d）" % [d0, gm.get_discard_count()])
	scene.call("_update_table_decor")
	_check(cl.text == "弃牌 %d" % gm.get_discard_count(),
		"chip 跟着引擎计数（实际 %s）" % cl.text)
	_check(scene.discard_chip.modulate.a > 0.99, "有弃牌后 chip 恢复不透明")

	# 联机口径：弃牌数**不进 state_hash**（D23：进度计数不进指纹），但要进快照
	var h_before: int = gm.state_hash()
	var snap: Dictionary = gm.to_snapshot()
	gm.discard_count += 7
	_check(gm.state_hash() == h_before, "弃牌数不进 state_hash（改它不影响指纹）")
	_check(int(snap.get("discard_count", -1)) == d0 + 1,
		"快照里带 discard_count（%s）" % str(snap.get("discard_count")))
	gm.discard_count -= 7

