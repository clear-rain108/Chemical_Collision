# ============================================================
# tests/verify_layout.gd
# 游玩页「纵向带」布局的地基断言（T0）：
#   1) Layout.gd 自身自洽（band_violations() 为空）
#   2) GameUI 的旧常量与 Layout 同值（两处真源不许漂移）
#   3) Main.tscn 的节点矩形落在 Layout 给的带里（编辑器预览 = 运行时几何）
#   4) 关键区块两两不相交：手牌带 / 提示条 / 日志抽屉 / 操作面板列 / 状态栏按钮簇
#   5) 手牌牌面完整落在手牌带内（不压提示条、不出画布）
#
# 为什么要有这一套：布局散在 tscn + const + 各模块计算里，改一处忘一处就会叠字。
# 这里只读几何、不跑对局，几十毫秒就能定位「谁压了谁」。
#
# 运行：godot --headless --path . -s tests/verify_layout.gd
# ============================================================
extends SceneTree

const LayoutScript = preload("res://scripts/ui/Layout.gd")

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


func _rect(node: Control) -> Rect2:
	return Rect2(node.position, node.size)


func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_layout_self_consistent()
	_test_consts_in_sync()
	_test_scene_nodes()
	_test_no_overlap()
	_test_hand_cards_band()

	if fails == 0:
		print("ALL LAYOUT TESTS PASSED")
	else:
		print("%d LAYOUT TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. Layout.gd 自洽 ----------------
func _test_layout_self_consistent() -> void:
	var bad: Array = LayoutScript.band_violations()
	_check(bad.is_empty(), "Layout 纵向带自洽（%s）" % (" / ".join(bad) if not bad.is_empty() else "无冲突"))
	_check(_approx(LayoutScript.hand_band().end.y, LayoutScript.CANVAS_H),
		"手牌带底 = 画布底（%.0f）" % LayoutScript.hand_band().end.y)
	_check(LayoutScript.hand_band().position.y > LayoutScript.board_band().end.y,
		"手牌带顶 %.0f 在牌桌底 %.0f 之下"
			% [LayoutScript.hand_band().position.y, LayoutScript.board_band().end.y])


# ---------------- 2. const 与 Layout 同值 ----------------
func _test_consts_in_sync() -> void:
	_check(_approx(scene.ACTION_PANEL_LEFT, LayoutScript.ACTION_LEFT),
		"ACTION_PANEL_LEFT = Layout.ACTION_LEFT(%.0f)" % LayoutScript.ACTION_LEFT)
	_check(_approx(scene.ACTION_PANEL_RIGHT, LayoutScript.ACTION_RIGHT),
		"ACTION_PANEL_RIGHT = Layout.ACTION_RIGHT(%.0f)" % LayoutScript.ACTION_RIGHT)
	_check(_approx(scene.ACTION_PANEL_BOTTOM, LayoutScript.ACTION_BOTTOM),
		"ACTION_PANEL_BOTTOM = Layout.ACTION_BOTTOM(%.0f)" % LayoutScript.ACTION_BOTTOM)
	_check(_approx(float(scene.LOG_W) + float(scene.LOG_PANEL_PAD), LayoutScript.LOG_W),
		"LOG_W + LOG_PANEL_PAD = Layout.LOG_W(%.0f，抽屉面板总宽)" % LayoutScript.LOG_W)
	_check(_approx(scene.LOG_DRAWER_LEFT, LayoutScript.LOG_LEFT),
		"LOG_DRAWER_LEFT = Layout.LOG_LEFT(%.0f)" % LayoutScript.LOG_LEFT)
	_check(_approx(scene.LOG_DRAWER_BOTTOM, LayoutScript.LOG_BOTTOM),
		"LOG_DRAWER_BOTTOM = Layout.LOG_BOTTOM(%.0f)" % LayoutScript.LOG_BOTTOM)
	_check(_approx(scene.LOG_DRAWER_TOP_MIN, LayoutScript.LOG_TOP_MIN),
		"LOG_DRAWER_TOP_MIN = Layout.LOG_TOP_MIN(%.0f)" % LayoutScript.LOG_TOP_MIN)
	# 两列单元格 + 间距必须放得下：否则竖列会退化成一列，面板高度翻倍
	var cell: float = float(scene.ACTION_PANEL_CELL_W)
	var sep := 4.0
	if scene.action_panel != null:
		sep = float(scene.action_panel.get_theme_constant("h_separation"))
	_check(cell * 2.0 + sep <= LayoutScript.ACTION_W + 0.01,
		"两列单元格 %d×2 + 间距 %.0f = %.0f ≤ 列宽 %.0f"
			% [int(cell), sep, cell * 2.0 + sep, LayoutScript.ACTION_W])


# ---------------- 3. Main.tscn 节点落在带里 ----------------
func _test_scene_nodes() -> void:
	var gp = scene.get_node_or_null("GamePage")
	_check(gp != null, "GamePage 存在")
	if gp == null:
		return

	var hc = gp.get_node_or_null("HandContainer")
	_check(hc != null, "HandContainer 存在")
	if hc != null:
		_check(_rect(hc) == LayoutScript.hand_band(),
			"HandContainer = 手牌带 %s（实际 %s）" % [str(LayoutScript.hand_band()), str(_rect(hc))])

	var ci = gp.get_node_or_null("CardInfoLabel")
	_check(ci != null, "CardInfoLabel 存在")
	if ci != null:
		_check(_rect(ci) == LayoutScript.hint_strip(),
			"CardInfoLabel = 提示条 %s（实际 %s）" % [str(LayoutScript.hint_strip()), str(_rect(ci))])

	var ap: Control = gp.get_node_or_null("ActionPanel")
	_check(ap != null, "ActionPanel 存在")
	if ap != null:
		_check(_approx(ap.position.x, LayoutScript.ACTION_LEFT)
				and _approx(ap.size.x, LayoutScript.ACTION_W)
				and _approx(ap.position.y + ap.size.y, LayoutScript.ACTION_BOTTOM),
			"ActionPanel 贴右列（左 %.0f 宽 %.0f 下沿 %.0f，实际 %s）"
				% [LayoutScript.ACTION_LEFT, LayoutScript.ACTION_W, LayoutScript.ACTION_BOTTOM,
					str(_rect(ap))])

	var panel: Control = gp.get_node_or_null("LogPanel")
	_check(panel != null, "LogPanel 存在（_ensure_log_panel 已建）")
	if panel != null:
		_check(_approx(panel.position.x, LayoutScript.LOG_LEFT),
			"日志抽屉左边缘 = %.0f（实际 %.0f）" % [LayoutScript.LOG_LEFT, panel.position.x])
		_check(_approx(panel.size.x, LayoutScript.LOG_W),
			"日志抽屉宽 = %.0f（实际 %.0f）" % [LayoutScript.LOG_W, panel.size.x])
		_check(_approx(panel.position.y + panel.size.y, LayoutScript.LOG_BOTTOM),
			"日志抽屉下沿贴 %.0f（实际 %.0f）"
				% [LayoutScript.LOG_BOTTOM, panel.position.y + panel.size.y])
		_check(panel.position.y >= LayoutScript.LOG_TOP_MIN - 0.01,
			"日志抽屉顶 %.0f 不低于 %.0f（不压「桌面: …」）"
				% [panel.position.y, LayoutScript.LOG_TOP_MIN])

	# 手牌小标题：Layout 是唯一真源（466..490），Label 最小高 23 也必须落在块内
	var hl: Control = gp.get_node_or_null("HandLabel")
	_check(hl != null, "HandLabel 存在")
	if hl != null:
		var band: Rect2 = LayoutScript.hand_label_band()
		_check(band.encloses(_rect(hl)),
			"HandLabel 落在小标题块 %s 内（实际 %s）" % [str(band), str(_rect(hl))])
		_check(_rect(hl).end.y <= LayoutScript.HAND_TOP,
			"HandLabel 底 %.0f 不越过手牌带顶 %.0f" % [_rect(hl).end.y, LayoutScript.HAND_TOP])

	# 状态栏：底边不越过牌桌顶
	_check(_approx(LayoutScript.STATUS_H, 60.0), "状态栏高 60（实际 %.0f）" % LayoutScript.STATUS_H)
	_check(LayoutScript.STATUS_H <= LayoutScript.BOARD_TOP,
		"状态栏底 %.0f 不越过牌桌顶 %.0f" % [LayoutScript.STATUS_H, LayoutScript.BOARD_TOP])

	# 工具按钮簇：整体落在状态栏内、右边界对齐
	var hint: Button = scene.hint_button
	var quit_b: Button = scene.quit_button
	_check(hint != null and quit_b != null, "工具按钮已绑定")
	if hint != null and quit_b != null:
		var cluster := Rect2(hint.position,
				Vector2(quit_b.position.x + quit_b.size.x - hint.position.x, hint.size.y))
		_check(LayoutScript.status_band().encloses(cluster),
			"工具按钮簇整体在状态栏内（%s ⊆ %s）" % [str(cluster), str(LayoutScript.status_band())])
		_check(_approx(cluster.end.x, scene.TOOL_BTN_RIGHT),
			"按钮簇右边界 = TOOL_BTN_RIGHT(%d)（实际 %.0f）" % [scene.TOOL_BTN_RIGHT, cluster.end.x])
		var status_lbl: Label = scene.status_bar_label
		_check(status_lbl != null, "状态栏文字已建")
		if status_lbl != null:
			_check(status_lbl.position.x + status_lbl.size.x <= cluster.position.x,
				"状态栏文字右 %.0f 不压按钮簇左 %.0f"
					% [status_lbl.position.x + status_lbl.size.x, cluster.position.x])

	# 桌面底板（§1）：板 / 内层虚线 / 网格 / 标题 / 牌库堆都按 Layout 摆，不留第二处真源
	var frame: Control = scene.table_frame
	_check(frame != null and is_instance_valid(frame), "桌面底板 TableFrame 已建")
	if frame != null and is_instance_valid(frame):
		_check(_rect(frame) == LayoutScript.table_frame(),
			"TableFrame = Layout.table_frame() %s（实际 %s）"
				% [str(LayoutScript.table_frame()), str(_rect(frame))])
		var origin: Vector2 = frame.position
		# §3.2 中央面板：副标题在底板内层（大字 / 小卡 / 牌库堆的几何断言在 verify_table_area）
		var sub_lbl: Control = scene.table_sub_label
		_check(sub_lbl != null and is_instance_valid(sub_lbl), "TableSubLabel 已建（§3.2 桌面副标题）")
		if sub_lbl != null and is_instance_valid(sub_lbl):
			_check(_rect(sub_lbl) == LayoutScript.table_sub_rect(),
				"TableSubLabel = Layout.table_sub_rect() %s（实际 %s）"
					% [str(LayoutScript.table_sub_rect()), str(_rect(sub_lbl))])
		# 弃牌 chip 是底板的子节点：坐标相对底板，所以要加 origin
		var chip: Control = scene.discard_chip
		_check(chip != null and is_instance_valid(chip), "DiscardChip 已建（§3.2 弃牌计数）")
		if chip != null and is_instance_valid(chip):
			_check(Rect2(origin + chip.position, chip.size) == LayoutScript.table_chip_rect(),
				"DiscardChip = Layout.table_chip_rect() %s（实际 %s）"
					% [str(LayoutScript.table_chip_rect()),
						str(Rect2(origin + chip.position, chip.size))])
		var pile: Control = scene.deck_pile
		if pile != null and is_instance_valid(pile):
			_check(Rect2(origin + pile.position, pile.size) == LayoutScript.deck_pile_rect(),
				"DeckPile = Layout.deck_pile_rect() %s（实际 %s）"
					% [str(LayoutScript.deck_pile_rect()), str(Rect2(origin + pile.position, pile.size))])
			# §3.3 三叠：外包框必须包住前牌（前牌 y 与 §3.2 的单张逐像素相同 —— 只往后长）
			_check(LayoutScript.deck_pile_rect().encloses(LayoutScript.deck_pile_face_rect()),
				"牌库堆外包框 %s 包住前牌 %s"
					% [str(LayoutScript.deck_pile_rect()), str(LayoutScript.deck_pile_face_rect())])
			# §3.3「牌库 N」小标题：牌堆下方一行，与弃牌 chip 同层（都是底板的子节点）
			var pile_cnt: Control = scene.deck_pile_label
			_check(pile_cnt != null and is_instance_valid(pile_cnt),
				"DeckPileLabel 已建（§3.3「牌库 N」小标题）")
			if pile_cnt != null and is_instance_valid(pile_cnt):
				_check(Rect2(origin + pile_cnt.position, pile_cnt.size) == LayoutScript.deck_pile_text_rect(),
					"DeckPileLabel = Layout.deck_pile_text_rect() %s（实际 %s）"
						% [str(LayoutScript.deck_pile_text_rect()),
							str(Rect2(origin + pile_cnt.position, pile_cnt.size))])
		# 内层虚线框（§1）：底板内缩 14，坐标相对底板
		var inner: Control = frame.get_node_or_null("TableInner")
		_check(inner != null, "内层虚线框 TableInner 已建（底板的子节点）")
		if inner != null:
			_check(Rect2(origin + inner.position, inner.size) == LayoutScript.table_inner(),
				"TableInner = Layout.table_inner() %s（实际 %s）"
					% [str(LayoutScript.table_inner()),
						str(Rect2(origin + inner.position, inner.size))])
		_check(LayoutScript.board_band().encloses(_rect(frame)),
			"桌面底板整体落在牌桌带 %s 内" % str(LayoutScript.board_band()))


# ---------------- 4. 关键区块两两不相交 ----------------
func _test_no_overlap() -> void:
	var gp = scene.get_node_or_null("GamePage")
	if gp == null:
		return
	var named := {}
	# §1 起 TableFrame 是「桌面底板」：席位卡 / 教程文本 / 日志抽屉 / 操作按钮本来就浮在它上面，
	# 所以它退出「两两不相交」名单；谁盖谁改由树序保证（见 verify_table_area._test_draw_order）。
	for n in ["HandContainer", "CardInfoLabel", "ActionPanel", "LogLabel", "HandLabel",
			"TutorialLabel"]:
		var c: Control = gp.get_node_or_null(n)
		if c != null and c.visible:
			named[n] = _rect(c)
	var keys: Array = named.keys()
	for i in range(keys.size()):
		for j in range(i + 1, keys.size()):
			var a: String = keys[i]
			var b: String = keys[j]
			_check(not named[a].intersects(named[b]),
				"%s 与 %s 不相交（%s vs %s）" % [a, b, str(named[a]), str(named[b])])

	# 操作面板随行数向上生长，长到最高也不许压手牌带 / 提示条
	var tallest := Rect2(LayoutScript.ACTION_LEFT, LayoutScript.ACTION_TOP_MIN,
			LayoutScript.ACTION_W, LayoutScript.ACTION_BOTTOM - LayoutScript.ACTION_TOP_MIN)
	_check(not tallest.intersects(LayoutScript.hand_band()),
		"操作面板最高形态（顶 %.0f）仍不压手牌带" % LayoutScript.ACTION_TOP_MIN)
	_check(not tallest.intersects(LayoutScript.hint_strip()),
		"操作面板最高形态不与提示条相交")
	# 日志抽屉最高形态同理
	var drawer := Rect2(LayoutScript.LOG_LEFT, LayoutScript.LOG_TOP_MIN,
			LayoutScript.LOG_W, LayoutScript.LOG_BOTTOM - LayoutScript.LOG_TOP_MIN)
	_check(not drawer.intersects(LayoutScript.hand_band()), "日志抽屉最高形态不压手牌带")
	_check(not drawer.intersects(LayoutScript.hint_strip()), "日志抽屉与提示条横向让开")

	# 桌面底板（§1）：铺满牌桌带、托住桌内各块；边界由手牌带 / 状态栏 / 「我的手牌:」钉死
	var table_rect: Rect2 = LayoutScript.table_frame()
	_check(_approx(table_rect.position.x, LayoutScript.HAND_LEFT)
			and _approx(table_rect.end.x, LayoutScript.CANVAS_W - 16.0),
		"桌面底板左右与手牌带左沿 / 画布内缩 16 对齐（%s）" % str(table_rect))
	_check(table_rect.position.y > LayoutScript.STATUS_H,
		"桌面底板顶 %.0f 在状态栏底 %.0f 之下"
			% [table_rect.position.y, LayoutScript.STATUS_H])
	_check(table_rect.end.y <= LayoutScript.HAND_LABEL_TOP + 0.01,
		"桌面底板底 %.0f 不越过「我的手牌:」顶 %.0f"
			% [table_rect.end.y, LayoutScript.HAND_LABEL_TOP])
	_check(not table_rect.intersects(LayoutScript.hand_band()), "桌面底板不压手牌带")
	# 底板托住：日志抽屉最高形态 / 提示条 / 教程文本带 / 内层虚线框；席位卡整张坐在板上
	for pair in [["日志抽屉最高形态", drawer], ["提示条", LayoutScript.hint_strip()],
			["教程文本带", LayoutScript.tutorial_band()],
			["内层虚线框", LayoutScript.table_inner()]]:
		_check(table_rect.encloses(pair[1]),
			"桌面底板托住%s %s" % [pair[0], str(pair[1])])
	for n in [1, 4, 7]:
		for sr in LayoutScript.seat_rects(n):
			_check(table_rect.encloses(sr),
				"%d 人局席位卡 %s 坐在桌面底板上" % [n, str(sr)])
	_check(not LayoutScript.table_slot_area().intersects(LayoutScript.deck_pile_rect()),
		"出牌槽与牌库堆不相交")
	_check(table_rect.encloses(LayoutScript.table_content_rect()), "中央内容在桌面底板内")
	_check(not LayoutScript.table_slot_area().intersects(LayoutScript.hint_strip()),
		"出牌槽与提示条不相交（两者同板上下相邻）")
	# 提示条 / 操作面板列允许与底板相交 —— 它们浮在底板上，只要求画在底板之上（树序）

	# 抽屉是个覆盖层（浮在牌桌左下的空白区上），但四邻必须让开：
	# 手牌带（含「我的手牌:」小标题）/ 提示条 / 操作面板列
	var panel: Control = gp.get_node_or_null("LogPanel")
	if panel != null and panel.visible:
		var pr := _rect(panel)
		var hc: Control = gp.get_node_or_null("HandContainer")
		if hc != null:
			_check(not pr.intersects(_rect(hc)),
				"日志抽屉 %s 不压手牌带 %s" % [str(pr), str(_rect(hc))])
		var hl: Control = gp.get_node_or_null("HandLabel")
		if hl != null and hl.visible:
			_check(not pr.intersects(_rect(hl)),
				"日志抽屉 %s 不压「我的手牌:」小标题 %s" % [str(pr), str(_rect(hl))])
		var ci: Control = gp.get_node_or_null("CardInfoLabel")
		if ci != null and ci.visible:
			_check(not pr.intersects(_rect(ci)),
				"日志抽屉 %s 不压提示条 %s" % [str(pr), str(_rect(ci))])
		var ap: Control = gp.get_node_or_null("ActionPanel")
		if ap != null and ap.visible:
			_check(not pr.intersects(_rect(ap)),
				"日志抽屉 %s 不压操作面板 %s" % [str(pr), str(_rect(ap))])
		# 底板必须完整包住正文与标题条（drawer 是「底板 = 内容 + padding」推导出来的）
		var ll: Control = gp.get_node_or_null("LogLabel")
		if ll != null and ll.visible:
			_check(pr.encloses(_rect(ll)),
				"日志底板包住正文（%s ⊇ %s）" % [str(pr), str(_rect(ll))])


# ---------------- 5. 手牌牌面落在手牌带内 ----------------
func _test_hand_cards_band() -> void:
	var hc: Control = scene.get_node_or_null("GamePage/HandContainer")
	if hc == null:
		return
	var base_y: float = hc.position.y + float(scene.call("_hand_base_y"))
	var card_top: float = base_y
	var card_bottom: float = base_y + float(scene.CARD_H)
	_check(card_top >= LayoutScript.HAND_TOP,
		"牌面顶 %.0f 不低于手牌带顶 %.0f（悬停上浮也在带内）" % [card_top, LayoutScript.HAND_TOP])
	_check(card_bottom <= LayoutScript.CANVAS_H,
		"牌面底 %.0f 不出画布 %.0f" % [card_bottom, LayoutScript.CANVAS_H])
	_check(card_top >= LayoutScript.hint_strip().end.y,
		"牌面顶 %.0f 在提示条底 %.0f 之下" % [card_top, LayoutScript.hint_strip().end.y])
	# 弧形（M3）：最外侧那张比基准行再低「下沉量」，悬停那张则比基准行高 HOVER_LIFT ——
	# 两端都得在带内：上不越带顶（否则悬停时压到「我的手牌:」），下不出画布。
	var arc: float = float(scene.call("_hand_arc_lift", 8))
	var slack: float = LayoutScript.HAND_H - float(scene.CARD_H) - float(scene.HOVER_LIFT)
	_check(arc <= slack + 0.01,
		"弧形下沉量 %.0f ≤ 带底空档 %.0f（不是拍脑袋的数）" % [arc, slack])
	_check(card_top - float(scene.HOVER_LIFT) >= LayoutScript.HAND_TOP - 0.01,
		"悬停上浮 %.0f 后牌面顶 %.0f 仍在带顶 %.0f 之下"
			% [float(scene.HOVER_LIFT), card_top - float(scene.HOVER_LIFT), LayoutScript.HAND_TOP])
	_check(card_top + arc + float(scene.CARD_H) <= LayoutScript.CANVAS_H,
		"弧形最低那张牌底 %.0f 不出画布 %.0f"
			% [card_top + arc + float(scene.CARD_H), LayoutScript.CANVAS_H])
	# 扇形（§3.9）：旋转把外圈那张的角再往下推 ov.y（8° 时 6.0px），
	# 所以「下沉 + 旋转外扩」一起花带底那 20px 空档 —— 只算下沉会得出「还有 8px 余量」的错觉。
	var ov: Vector2 = scene.call("_hand_fan_overhang", 8)
	_check(arc + ov.y <= slack + 0.01,
		"弧形下沉 %.0f + 旋转外扩 %.1f ≤ 带底空档 %.0f（旋转也算进纵向预算）"
			% [arc, ov.y, slack])
	_check(card_top + arc + float(scene.CARD_H) + ov.y <= LayoutScript.CANVAS_H,
		"弧形 + 扇形最低那张牌底 %.0f 不出画布 %.0f"
			% [card_top + arc + float(scene.CARD_H) + ov.y, LayoutScript.CANVAS_H])

