# ============================================================
# tests/verify_status_bar.gd
# 状态栏去重（§9）回归锁
#
#   1) 三行结构：第一行「第 N 回合 · 阶段」，第二行左「牌权：」，第二行中「出牌方向 · …」
#   2) 去重：状态栏里不再出现「手牌 N/M」「牌库 N」「桌面: …」——
#      这三样分别由手牌小标题 / 牌库堆卡背 / 桌面大标题承担（旧长句是纯重复）
#   3) 几何：三块都来自 Layout.status_*，互不交叠，且都在工具按钮簇左沿之前
#   4) 手牌小标题接过张数：「我的手牌: 8/16」跟随视角座位
#   5) 牌库数字的唯一来源是牌库堆卡背（抽牌后跟着变，状态栏不动）
#   6) 非标准局：模式名仍挂第一行末尾（D24：必须随时看得见）
#
# 运行：godot --headless --path . -s tests/verify_status_bar.gd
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


func _rect(node: Control) -> Rect2:
	return Rect2(node.position, node.size)


func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_structure()
	_test_geometry()
	await _test_live_text()
	_test_mode_suffix()

	if fails == 0:
		print("ALL STATUS BAR TESTS PASSED")
	else:
		print("%d STATUS BAR TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. 三行结构 ----------------
func _test_structure() -> void:
	var turn: Label = scene.status_bar_label
	var owner: Label = scene.status_owner_label
	var dir: Label = scene.status_dir_label
	_check(turn != null and is_instance_valid(turn), "第一行标签已建（回合 · 阶段）")
	_check(owner != null and is_instance_valid(owner), "第二行左标签已建（牌权）")
	_check(dir != null and is_instance_valid(dir), "第二行中标签已建（出牌方向）")
	if turn == null or owner == null or dir == null:
		return
	_check(turn.name == "StatusTurnLabel", "第一行节点名 StatusTurnLabel（实际 %s）" % turn.name)
	_check(owner.name == "StatusOwnerLabel", "牌权行节点名 StatusOwnerLabel（实际 %s）" % owner.name)
	_check(dir.name == "StatusDirLabel", "方向行节点名 StatusDirLabel（实际 %s）" % dir.name)
	# 三行都在 ContentLayer 里（与手牌 / 小卡同层，靠树序盖住静态节点）
	var cl = scene._layer(0)
	_check(turn.get_parent() == cl and owner.get_parent() == cl and dir.get_parent() == cl,
		"三个标签都挂在 ContentLayer 上")


# ---------------- 2. 几何 ----------------
func _test_geometry() -> void:
	var turn: Label = scene.status_bar_label
	var owner: Label = scene.status_owner_label
	var dir: Label = scene.status_dir_label
	if turn == null or owner == null or dir == null:
		return
	_check(_rect(turn) == LayoutScript.status_turn_rect(),
		"第一行矩形 = Layout.status_turn_rect() %s（实际 %s）"
			% [str(LayoutScript.status_turn_rect()), str(_rect(turn))])
	_check(_rect(owner) == LayoutScript.status_owner_rect(),
		"牌权行矩形 = Layout.status_owner_rect() %s（实际 %s）"
			% [str(LayoutScript.status_owner_rect()), str(_rect(owner))])
	_check(_rect(dir) == LayoutScript.status_dir_rect(),
		"方向行矩形 = Layout.status_dir_rect() %s（实际 %s）"
			% [str(LayoutScript.status_dir_rect()), str(_rect(dir))])
	var band: Rect2 = LayoutScript.status_band()
	for pair in [["第一行", _rect(turn)], ["牌权行", _rect(owner)], ["方向行", _rect(dir)]]:
		_check(band.encloses(pair[1]), "%s %s 落在状态栏 %s 内"
			% [pair[0], str(pair[1]), str(band)])
	_check(not _rect(turn).intersects(_rect(owner)), "第一行与牌权行不交叠")
	_check(not _rect(owner).intersects(_rect(dir)), "牌权行与方向行横向让开")
	# 工具按钮簇左沿（重排 ⇅ 的 x = TOOL_ROW_LEFT）
	var row_left: float = float(scene.TOOL_ROW_LEFT)
	for pair in [["第一行", _rect(turn)], ["方向行", _rect(dir)]]:
		_check(pair[1].end.x <= row_left,
			"%s右 %.0f 不顶到工具按钮簇左 %.0f" % [pair[0], pair[1].end.x, row_left])


# ---------------- 3. 实况文案 + 去重 ----------------
func _test_live_text() -> void:
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	var gm = scene.game_manager
	_check(gm != null, "开局后 game_manager 就绪")
	if gm == null:
		return
	scene.call("_update_status_bar")
	scene.call("_update_hand_label")
	var turn: Label = scene.status_bar_label
	var owner: Label = scene.status_owner_label
	var dir: Label = scene.status_dir_label
	var cp = gm.get_current_player()
	_check(cp != null, "当前行动者非空")
	if cp == null:
		return
	# 第一行：第 N 回合 · 阶段
	_check(turn.text.begins_with("第 %d 回合" % (int(gm.turn_count) + 1)),
		"第一行「%s」= 第 %d 回合" % [turn.text, int(gm.turn_count) + 1])
	_check(turn.text.contains("出牌阶段") or turn.text.contains("弃牌阶段"),
		"第一行带阶段（%s）" % turn.text)
	# 第二行左：牌权 = 当前行动者
	_check(owner.text.begins_with("牌权："), "牌权行以「牌权：」开头（%s）" % owner.text)
	_check(owner.text.contains(cp.player_name),
		"牌权行点名当前行动者 %s（%s）" % [cp.player_name, owner.text])
	_check(owner.text.contains("(人机)") == bool(cp.is_ai),
		"牌权行的 (人机) 标记与 is_ai 一致（%s）" % owner.text)
	# 第二行中：出牌方向（与方向环同源）
	_check(dir.text.contains("出牌方向"), "方向行含「出牌方向」（%s）" % dir.text)
	_check(dir.text.contains("顺时针") if gm.get_direction_clockwise() else dir.text.contains("逆时针"),
		"方向行与 game_manager 一致（%s）" % dir.text)
	# 去重：三样旧信息不再出现在状态栏里（§3.3：牌库数字的唯一来源是牌堆下方的「牌库 N」）
	_check(not turn.text.contains("手牌") and not owner.text.contains("手牌")
			and not dir.text.contains("手牌"),
		"状态栏不再重复「手牌 N/M」")
	_check(not turn.text.contains("牌库") and not owner.text.contains("牌库")
			and not dir.text.contains("牌库"),
		"状态栏不再重复「牌库 N」（牌堆下方已有「牌库 N」小标题）")
	_check(not turn.text.contains("桌面"), "状态栏不再重复「桌面: …」（桌面大标题已有）")
	# 手牌小标题接过张数
	var hl: Label = scene.hand_label
	_check(hl != null and hl.text.contains("/"),
		"手牌小标题带张数（%s）" % (hl.text if hl else "无"))
	if hl != null:
		var view = scene.call("_hand_view_player", cp)
		if view != null:
			_check(hl.text.contains(str(int(view.get_hand_count()))),
				"小标题张数 = 视角座位手牌数 %d（%s）"
					% [int(view.get_hand_count()), hl.text])
	# 牌库数字唯一来源 = 牌堆下方的「牌库 N」；抽牌后它变、状态栏不动
	var pile_label: Label = scene.deck_pile_label
	var before_turn: String = turn.text
	var db = gm.get_database()
	if pile_label != null and db != null:
		var n0: int = int(db.get_remaining_count())
		db.draw_cards(2)
		scene.call("_update_table_decor")
		scene.call("_update_status_bar")
		_check(pile_label.text == "牌库 %d" % (n0 - 2),
			"抽 2 张后「牌库 N」%s → %s" % ["牌库 %d" % n0, pile_label.text])
		_check(turn.text == before_turn, "抽牌不影响状态栏文案（%s）" % turn.text)


# ---------------- 4. 模式后缀（D24）----------------
func _test_mode_suffix() -> void:
	var gm = scene.game_manager
	var turn: Label = scene.status_bar_label
	if gm == null or turn == null:
		return
	if not gm.has_method("set_game_mode_safe"):
		_check(false, "game_manager 缺 set_game_mode_safe，无法验证模式后缀")
		return
	var GameModesScript = load("res://scripts/GameModes.gd")
	gm.set_game_mode_safe(GameModesScript.Id.SKELETON)     # 骷髅局（非标准局）
	scene.call("_update_status_bar")
	_check(turn.text.contains("模式"), "非标准局：第一行末尾挂模式名（%s）" % turn.text)
	_check(turn.text.contains(gm.get_game_mode_name()),
		"模式名 = %s（%s）" % [gm.get_game_mode_name(), turn.text])
	_check(turn.text.begins_with("第 "), "模式名挂在回合之后，不影响第一行开头（%s）" % turn.text)
	gm.set_game_mode_safe(GameModesScript.Id.STANDARD)
	scene.call("_update_status_bar")
	_check(not turn.text.contains("模式"), "标准局：第一行不带模式后缀（%s）" % turn.text)

