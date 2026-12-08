# ============================================================
# tests/verify_gas_ascend.gd
# 气态单质升空（出牌反馈 §E3）
#
#   1) 桌面小卡上刻着出牌时的 table_pattern（清桌后牌型已重置，动效只能读节点）
#   2) 气态单质入场带上浮（gas_bob_tween），位移 ≤ 6px 且结束回槽位；非气态不带上浮
#   3) 清桌 / 换桌时气态牌生成 GasRiseGhost：挂在 layer 0、起点 = 原位、
#      700ms 内上移 110px 并淡出，结束后自己 queue_free
#   4) 非气态牌不升空；混合手只升气态那几张
#   5) 同一批牌复用（表里还有牌）不升空 —— 升空只发生在「离场」
#
# 运行：Godot --headless --path . -s tests/verify_gas_ascend.gd
# ============================================================
extends SceneTree

const CardDatabaseScript = preload("res://scripts/CardDatabase.gd")
const CardDataScript = preload("res://scripts/CardData.gd")
const CardPatternsScript = preload("res://scripts/CardPatterns.gd")

var fails: int = 0
var total: int = 0
var scene = null
var gm = null
var gas_card = null
var solid_card = null


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	total += 1
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


func _run() -> void:
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	gm = scene.game_manager
	_check(gm != null, "开局后 game_manager 就绪")
	if gm == null:
		quit(1)
		return

	var db = CardDatabaseScript.new()
	db.generate_deck()
	for c in db.deck:
		if gas_card == null and String(c.single_form) == CardDataScript.FORM_GAS:
			gas_card = c
		elif solid_card == null and String(c.single_form) == CardDataScript.FORM_SOLID:
			solid_card = c
	_check(gas_card != null and solid_card != null, "牌库里能取到气态 / 固态样例")

	await _test_stamp_and_bob()
	await _test_rise_on_clear()
	await _test_no_rise()
	await _test_reuse_no_rise()

	await _clear_ghosts()
	scene.queue_free()
	for _i in range(3):
		await process_frame
	if fails == 0:
		print("ALL GAS ASCEND TESTS PASSED（%d 条）" % total)
	else:
		print("%d/%d GAS ASCEND TESTS FAILED" % [fails, total])
	quit(1 if fails > 0 else 0)


# ---------------- 工具 ----------------
func _put_table(cards: Array, pat: int) -> void:
	gm.table_cards = cards
	gm.table_player_index = gm.get_current_player_index()
	gm.table_pattern = pat
	scene.call("_update_table_label")


func _empty_table() -> void:
	gm.table_cards = []
	gm.table_player_index = -1
	gm.table_pattern = -1
	scene.call("_update_table_label")


func _ghosts() -> Array:
	var out: Array = []
	var layer = scene._layer(0)
	if layer == null:
		return out
	for c in layer.get_children():
		if is_instance_valid(c) and String(c.name).begins_with("GasRiseGhost"):
			out.append(c)
	return out


func _clear_ghosts() -> void:
	for g in _ghosts():
		var tw = g.get_meta("gas_rise_tween", false)
		if tw is Tween and tw.is_valid():
			tw.kill()
		g.queue_free()
	for _i in range(3):
		await process_frame


# ---------------- 1 + 2. 牌型戳 / 入场浮一下 ----------------
func _test_stamp_and_bob() -> void:
	await _clear_ghosts()
	var pat = CardPatternsScript.CardPattern.ELEMENT
	_put_table([gas_card], pat)
	_check(scene.table_card_buttons.size() == 1, "1 张气态牌 → 1 张小卡")
	if scene.table_card_buttons.size() != 1:
		return
	var btn = scene.table_card_buttons[0]
	_check(int(btn.get_meta("table_pattern", -1)) == pat, "小卡上刻着出牌时的牌型（清桌后仍可读）")
	var bob = btn.get_meta("gas_bob_tween", null)
	_check(bob is Tween and bob.is_valid(), "气态牌入场走上浮（gas_bob_tween）")

	var slot: Vector2 = btn.position
	var peak: float = 0.0
	for _i in range(12):
		await process_frame
		peak = maxf(peak, slot.y - btn.position.y)
	_check(peak > 0.5, "上浮肉眼可见（峰值 %.2f px）" % peak)
	_check(peak <= 6.01, "上浮不超过 6px（峰值 %.2f）" % peak)
	await create_timer(0.5).timeout
	_check(btn.position == slot, "上浮结束后精确回到槽位 %s" % str(slot))

	# 非气态：同样的位置流程，但不该有上浮
	await _clear_ghosts()
	_put_table([solid_card], pat)
	var sbtn = scene.table_card_buttons[0] if scene.table_card_buttons.size() == 1 else null
	_check(sbtn != null and not (sbtn.get_meta("gas_bob_tween", false) is Tween), "固态牌入场不带上浮")
	await _clear_ghosts()
	_empty_table()
	await process_frame


# ---------------- 3. 清桌升空 ----------------
func _test_rise_on_clear() -> void:
	await _clear_ghosts()
	_put_table([gas_card], CardPatternsScript.CardPattern.ELEMENT)
	if scene.table_card_buttons.size() != 1:
		_check(false, "升空测试：小卡没建出来")
		return
	var btn = scene.table_card_buttons[0]
	var start: Vector2 = btn.global_position
	_empty_table()
	var ghosts: Array = _ghosts()
	_check(ghosts.size() == 1, "清桌 → 生成 1 个 GasRiseGhost（实际 %d）" % ghosts.size())
	if ghosts.size() != 1:
		return
	var g: Control = ghosts[0]
	_check(g.global_position.distance_to(start) < 0.5,
		"升空起点 = 小卡原位（%s → %s）" % [str(start), str(g.global_position)])
	_check(g.mouse_filter == Control.MOUSE_FILTER_IGNORE, "升空副本不吃点击")
	_check(g.scale.is_equal_approx(Vector2.ONE), "升空不缩放（牌面不变形）")
	_check(not btn.visible, "原小卡立刻隐身（同一帧不会看到两张）")
	for _i in range(18):
		await process_frame
	_check(is_instance_valid(g), "升空过程中副本仍存活")
	var risen: float = start.y - g.global_position.y
	_check(risen > 1.0, "副本确实在往上走（已上移 %.1f px）" % risen)
	_check(absf(g.global_position.x - start.x) <= 10.01,
		"横向漂移不超过 10px（%+.1f）" % (g.global_position.x - start.x))
	var alpha: float = g.modulate.a
	_check(alpha < 1.0, "副本同时淡出（alpha %.2f）" % alpha)
	await create_timer(0.9).timeout
	_check(not is_instance_valid(g) or g.is_queued_for_deletion(), "700ms 后副本自动释放")
	await _clear_ghosts()


# ---------------- 4. 不该升空的两种情况 ----------------
func _test_no_rise() -> void:
	await _clear_ghosts()
	_put_table([solid_card], CardPatternsScript.CardPattern.ELEMENT)
	_empty_table()
	await process_frame
	_check(_ghosts().is_empty(), "固态牌清桌不升空")

	await _clear_ghosts()
	_put_table([gas_card, solid_card], CardPatternsScript.CardPattern.SEQUENCE)
	_check(scene.table_card_buttons.size() == 2, "混合手 2 张小卡")
	_empty_table()
	for _i in range(2):
		await process_frame
	_check(_ghosts().size() == 1, "混合手只升气态那一张（实际 %d）" % _ghosts().size())
	await _clear_ghosts()


# ---------------- 5. 复用不升空 ----------------
func _test_reuse_no_rise() -> void:
	await _clear_ghosts()
	var pat = CardPatternsScript.CardPattern.ELEMENT
	_put_table([gas_card], pat)
	var first = scene.table_card_buttons[0] if scene.table_card_buttons.size() == 1 else null
	_put_table([gas_card], pat)   # 同一批牌 + 同一牌型 → 走复用分支
	_check(scene.table_card_buttons.size() == 1 and scene.table_card_buttons[0] == first,
		"同批牌刷新走复用（不重建小卡）")
	await process_frame
	_check(_ghosts().is_empty(), "复用 / 表里还有牌时不升空（升空只发生在离场）")
	_empty_table()
	await process_frame
	await _clear_ghosts()

