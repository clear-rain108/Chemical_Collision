# ============================================================
# tests/verify_table_area.gd
# 牌桌区（M1）回归锁：牌桌框 / 标题 / 出牌槽 / 牌库堆
#
#   1) 牌桌框是 GamePage 的第 1 个子节点（背景之后、所有静态文字之前）——
#      挂错位置就会盖住教程文本或状态栏，纯几何断言查不出来（M0 踩过的坑）
#   2) 框的四种邻居都让开：日志抽屉最高形态 / 提示条 / 操作面板列 / 教程文本带
#   3) 框内三块（标题 / 出牌槽 / 牌库堆）互不相交，且全在框里
#   4) 出牌槽纯函数：单张居中、多张压缩、顺序从左到右、不出可用区
#   5) 桌面小卡的实际位置 == Layout.table_slot_rects()（写死的旧槽位已删除）
#   6) 牌库堆数字跟着 db.get_remaining_count() 走（抽空 → 压暗到 0.45 透明度）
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
	for n in ["InfoLabel", "TableLabel", "TutorialLabel", "HandLabel", "HandContainer",
			"ActionPanel", "CardInfoLabel", "LogLabel"]:
		var c: Control = gp.get_node_or_null(n)
		if c == null:
			continue
		_check(c.get_index() > idx,
			"%s 画在牌桌框之上（index %d > %d）" % [n, c.get_index(), idx])
	# 运行时小卡在 ContentLayer 里，整层都在静态节点之后
	var cl = scene._layer(0)
	_check(cl != null and cl.get_index() > idx, "ContentLayer（小卡所在层）画在牌桌框之上")


# ---------------- 3. 四邻让开 ----------------
func _test_neighbors() -> void:
	var frame_rect: Rect2 = LayoutScript.table_frame()
	var drawer := Rect2(LayoutScript.LOG_LEFT, LayoutScript.LOG_TOP_MIN,
		LayoutScript.LOG_W, LayoutScript.LOG_BOTTOM - LayoutScript.LOG_TOP_MIN)
	_check(not frame_rect.intersects(drawer),
		"牌桌框不与日志抽屉最高形态相交（%s vs %s）" % [str(frame_rect), str(drawer)])
	_check(not frame_rect.intersects(LayoutScript.hint_strip()),
		"牌桌框不压提示条 %s" % str(LayoutScript.hint_strip()))
	var tallest := Rect2(LayoutScript.ACTION_LEFT, LayoutScript.ACTION_TOP_MIN,
		LayoutScript.ACTION_W, LayoutScript.ACTION_BOTTOM - LayoutScript.ACTION_TOP_MIN)
	_check(not frame_rect.intersects(tallest),
		"牌桌框不压操作面板列最高形态 %s" % str(tallest))
	_check(not frame_rect.intersects(LayoutScript.tutorial_band()),
		"牌桌框不压教程文本带 %s" % str(LayoutScript.tutorial_band()))
	_check(frame_rect.end.x <= LayoutScript.ACTION_LEFT,
		"牌桌框右 %.0f ≤ 操作面板列左 %.0f" % [frame_rect.end.x, LayoutScript.ACTION_LEFT])


# ---------------- 4. 框内三块 ----------------
func _test_inner_parts() -> void:
	var frame: Panel = scene.table_frame
	if frame == null or not is_instance_valid(frame):
		return
	var frame_rect: Rect2 = _node_rect(frame)
	var title: Label = scene.table_title_label
	_check(title != null and is_instance_valid(title), "「桌面」小标题 TableTitleLabel 已建")
	if title != null and is_instance_valid(title):
		_check(title.text != "", "小标题文案非空（%s）" % title.text)
		_check(title.get_parent() == frame, "小标题是牌桌框的子节点（跟着框走）")
		_check(_inner_rect(title) == LayoutScript.table_title_rect(),
			"小标题落在 Layout.table_title_rect() %s（实际 %s）"
				% [str(LayoutScript.table_title_rect()), str(_inner_rect(title))])
		_check(frame_rect.encloses(_inner_rect(title)), "小标题在框内")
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
	var cnt: Label = scene.deck_pile_label
	_check(cnt != null and is_instance_valid(cnt), "牌库剩余张数 DeckPileLabel 已建")
	if cnt != null and is_instance_valid(cnt) and pile != null:
		_check(cnt.get_parent() == pile, "剩余张数是卡背的子节点（位置随卡背）")
	_check(cnt.size == pile.size, "剩余张数铺满卡背（%s）" % str(cnt.size))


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
	_check(cnt.text == str(db.get_remaining_count()),
		"牌库堆数字 = db.get_remaining_count()（%s vs %d）"
			% [cnt.text, db.get_remaining_count()])
	_check(scene.deck_pile.modulate.a > 0.99, "牌库还有牌 → 卡背不透明")

	# 抽走几张后必须跟着变（不是建的时候写一次就完事）
	var before: int = db.get_remaining_count()
	var drawn: Array = db.draw_cards(3)
	_check(drawn.size() == 3, "从牌库抽 3 张（实际 %d）" % drawn.size())
	scene.call("_update_table_decor")
	_check(cnt.text == str(before - drawn.size()),
		"抽牌后牌库堆数字跟着变（%s，期望 %d）" % [cnt.text, before - drawn.size()])

	# 抽空 → 数字 0 + 卡背压暗
	db.draw_cards(db.get_remaining_count())
	scene.call("_update_table_decor")
	_check(cnt.text == "0", "牌库抽空后显示 0（实际 %s）" % cnt.text)
	_check(absf(scene.deck_pile.modulate.a - 0.45) < 0.01,
		"牌库抽空后卡背压暗到 0.45（实际 %.2f）" % scene.deck_pile.modulate.a)
