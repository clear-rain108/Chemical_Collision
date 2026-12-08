# ============================================================
# tests/verify_victory_reveal.gd
# 胜利揭晓 + 名次榜（出牌反馈 §E4）
#
#   1) 装配：GameUI 上有 ui_reveal、默认开启、开局前不显示
#   2) 结构：结束页上有 VictoryReveal 层（全屏压暗 + 居中白卡 + 标题/副标题/分隔线
#      + 每个座位一行），字号下限、行不重叠、卡片不越界
#   3) 名次：胜者第一 → 手牌少的靠前 → 同手牌按座位号；rank 连续；0 张写「出完」
#   4) 动画：起始全透明且 scale < 1 → 0.4s 后已显形 → 播完 hidden + 不挡点击
#   5) 幂等：同一局反复 _show_end_page 只播一次；换一局（新 GameManager）再播
#   6) 边界：退出 / 初始化失败（无胜者）不播；reset 立刻收干净；关掉开关不播
#   7) 8 人局：行数 / 面板高度仍在画布内
#   8) 开关：--no-reveal 纯函数解析
#
# 运行：Godot --headless --path . -s tests/verify_victory_reveal.gd
# ============================================================
extends SceneTree

const GameUIScript = preload("res://scripts/GameUI.gd")

var fails: int = 0
var total: int = 0
var scene = null
var reveal = null
var end_page = null
var gm = null


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	total += 1
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


func _labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append(node)
	for c in node.get_children():
		_labels(c, out)


func _min_font_size(node: Node) -> int:
	var labels: Array = []
	_labels(node, labels)
	var min_fs := 999
	for lb in labels:
		var fs: int = lb.get_theme_font_size("font_size")
		if fs > 0 and fs < min_fs:
			min_fs = fs
	return min_fs


func _label_text(node: Node, path: String) -> String:
	var lb = node.get_node_or_null(path) if node else null
	return lb.text if lb is Label else "<missing>"


# 把当前局判给 idx 号座位（结算页只看 phase / winner_index）
func _force_win(index: int) -> void:
	gm.phase = 2
	gm.winner_index = index


func _finish() -> void:
	if fails == 0:
		print("ALL VICTORY REVEAL TESTS PASSED (%d checks)" % total)
	else:
		print("%d/%d VICTORY REVEAL TESTS FAILED" % [fails, total])
	quit(1 if fails > 0 else 0)


func _run() -> void:
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	# ---------- A. 装配 ----------
	reveal = scene.ui_reveal
	end_page = scene.end_page
	_check(reveal != null, "GameUI 上装配了 ui_reveal 模块")
	if reveal == null:
		_finish()
		return
	_check(reveal.is_enabled(), "默认开启胜利揭晓")
	_check(reveal.play_count() == 0, "开局前没播过（计数 0）")
	_check(not reveal.is_showing(), "开局前不显示揭晓层")
	_check(end_page != null and end_page.get_node_or_null("VictoryReveal") == null,
		"结束页初始没有揭晓层（按需创建）")

	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	gm = scene.game_manager
	_check(gm != null, "自由局开局成功")
	if gm == null:
		_finish()
		return

	var canvas: Vector2 = end_page.size
	if canvas.x < 1.0:
		canvas = Vector2(1152, 648)

	# ---------- B. 结构（判胜后的第一帧，动画还没开始步进）----------
	# 手牌数造出「胜者 0 张 + 2 / 2 / 5」，同时验「胜者优先」和「同手牌按座位」
	var players: Array = gm.get_players()
	players[0].hand.resize(0)
	players[1].hand.resize(2)
	players[2].hand.resize(2)
	players[3].hand.resize(5)
	_force_win(0)
	scene.call("_show_end_page", "")

	var ov = end_page.get_node_or_null("VictoryReveal")
	var card = ov.get_node_or_null("RevealCard") if ov else null
	var dim = ov.get_node_or_null("RevealDim") if ov else null
	_check(ov != null and ov.visible, "胜利时结束页上出现揭晓层")
	_check(reveal.is_showing(), "is_showing() 与节点状态一致")
	_check(reveal.play_count() == 1, "首次胜利播一次")
	_check(ov is Control and ov.mouse_filter == Control.MOUSE_FILTER_STOP, "揭晓期间吞掉点击")
	_check(ov != null and ov.z_index >= 60, "揭晓层压在结算卡之上（z ≥ 60）")
	_check(dim is ColorRect, "有压暗底 RevealDim")
	_check(dim is ColorRect and dim.color.a <= 0.001, "压暗底从全透明开始（淡入用）")
	_check(card is Panel, "榜单卡 RevealCard 是 Panel")
	if card is Panel:
		var cs = card.get_theme_stylebox("panel")
		_check(cs is StyleBoxFlat and cs.bg_color.get_luminance() > 0.9, "榜单卡白底")
		_check(cs is StyleBoxFlat and cs.corner_radius_top_left == 8, "榜单卡圆角 8（与结算卡同款）")
		_check(cs is StyleBoxFlat and cs.shadow_size >= 3, "榜单卡带阴影（有卡片层次）")
		_check(card.position.y >= 0 and card.position.y + card.size.y <= canvas.y,
			"榜单卡纵向不越界")
		_check(card.modulate.a <= 0.001, "榜单卡从全透明开始")
		_check(card.scale.x < 0.95, "榜单卡从小弹入（起始 scale < 1）")
		_check(is_equal_approx(card.pivot_offset.x, card.size.x * 0.5), "榜单卡 pivot 居中（缩放不跑偏）")
	_check(_label_text(card, "RevealTitle") == "胜利！", "人类获胜标题「胜利！」")
	_check(_label_text(card, "RevealSub").begins_with("获胜者："), "副标题给出获胜者")
	_check(card != null and card.get_node_or_null("RevealDivider") is ColorRect,
		"标题与榜单之间有分隔线")
	_check(card != null and _min_font_size(card) >= 13,
		"榜单卡最小字号 ≥ 13（实际 %d）" % (_min_font_size(card) if card else -1))

	# ---------- C. 名次（纯数据，与画法无关）----------
	var ranking: Array = reveal.get_ranking()
	_check(ranking.size() == 4, "名次条数 = 玩家数")
	var ranks_ok := true
	for i in range(ranking.size()):
		if int(ranking[i]["rank"]) != i + 1:
			ranks_ok = false
	_check(ranks_ok, "名次 1..N 连续")
	_check(ranking.size() > 0 and bool(ranking[0]["winner"]) and int(ranking[0]["seat"]) == 0,
		"胜者排第一")
	_check(ranking.size() > 3 and int(ranking[1]["hand"]) == 2 and int(ranking[2]["hand"]) == 2
		and int(ranking[3]["hand"]) == 5, "其余按手牌升序（2 / 2 / 5）")
	_check(ranking.size() > 2 and int(ranking[1]["seat"]) == 1 and int(ranking[2]["seat"]) == 2,
		"同手牌按座位号定序（1 在 2 前）")

	var rows: Array = reveal.get_rows()
	_check(rows.size() == 4, "榜单渲染了 4 行（每座位一行）")
	if rows.size() == 4:
		_check(_label_text(rows[0], "RevealRow0Name") == String(ranking[0]["name"]),
			"第一行名字 = 胜者")
		_check(_label_text(rows[0], "RevealRow0Rank") == "1", "行首显示名次号")
		_check(_label_text(rows[0], "RevealRow0Hand") == "出完", "胜者余牌写「出完」")
		_check(_label_text(rows[3], "RevealRow3Hand") == "剩 5 张",
			"其余写「剩 N 张」（实际 %s）" % _label_text(rows[3], "RevealRow3Hand"))
		var prev_bottom := -1.0
		var rows_ok := true
		for r in rows:
			if r.position.y < prev_bottom - 0.01:
				rows_ok = false
			prev_bottom = r.position.y + r.size.y
		_check(rows_ok, "行自上而下不重叠")
		_check(rows[0].get_parent() == card, "行挂在榜单卡里（不再另起浮层）")
		var sb0 = rows[0].get_theme_stylebox("panel")
		var sb1 = rows[1].get_theme_stylebox("panel")
		_check(sb0 is StyleBoxFlat and sb0.bg_color.a > 0.05 and sb0.bg_color.a < 0.3,
			"胜者行 12% 主题蓝高亮")
		_check(sb1 is StyleBoxFlat and sb1.bg_color.is_equal_approx(GameUIScript.END_C_STAT_BG),
			"其余行用统计块同款浅蓝底")
		_check(rows[0].modulate.a <= 0.001, "行从全透明开始（错峰淡入）")

	# ---------- D. 动画：显形 → 停留 → 自动隐形 ----------
	await create_timer(0.45).timeout
	_check(ov != null and is_instance_valid(ov) and ov.visible, "0.45s 时揭晓层仍在（够时间读）")
	_check(ov != null and is_equal_approx(ov.size.x, canvas.x) and is_equal_approx(ov.size.y, canvas.y),
		"揭晓层铺满整页（%.0f×%.0f）" % [ov.size.x, ov.size.y])
	_check(dim is ColorRect and dim.color.a > 0.3, "压暗底已淡入（a = %.2f）" % dim.color.a)
	_check(card != null and card.modulate.a > 0.9, "榜单卡已显形（a = %.2f）" % card.modulate.a)
	_check(card != null and card.scale.x > 0.95, "榜单卡已弹到接近原尺寸（scale = %.2f）" % card.scale.x)
	_check(rows.size() > 0 and rows[0].modulate.a > 0.5, "第一行已淡入")
	_check(card != null and absf(card.position.x + card.size.x * 0.5 - canvas.x * 0.5) <= 1.0,
		"榜单卡水平居中")

	await create_timer(reveal._hold_seconds() + 0.5).timeout
	_check(not reveal.is_showing(), "播完自行隐形（不留在页面上）")
	_check(ov != null and not ov.visible, "揭晓层节点 hidden")
	_check(ov != null and ov.mouse_filter == Control.MOUSE_FILTER_IGNORE, "隐形后不再挡点击")
	_check(ov != null and is_equal_approx(ov.modulate.a, 1.0), "隐形后 alpha 复位（重播不会半透明）")

	# ---------- E. 幂等：同一局反复进结算页只播一次 ----------
	var before: int = reveal.play_count()
	for _i in range(3):
		scene.call("_show_end_page", "")
	await process_frame
	_check(reveal.play_count() == before, "同一局反复 _show_end_page 不重播（%d）" % reveal.play_count())
	_check(not reveal.is_showing(), "重进结算页不会把已播完的层翻出来")

	# ---------- F. 边界：无胜者不播 ----------
	reveal.reset()
	gm.winner_index = -1
	scene.call("_show_end_page", "游戏已退出")
	await process_frame
	_check(end_page.get_node_or_null("VictoryReveal") == null, "中途退出（无胜者）不建揭晓层")
	_check(reveal.play_count() == before, "退出不增加播放次数")
	_check(_label_text(end_page.get_node_or_null("EndCard"), "EndTitle") == "游戏已退出",
		"退出态结束页照旧（揭晓层没抢走标题）")
	gm.phase = 0
	scene.call("_show_end_page", "初始化失败")
	await process_frame
	_check(end_page.get_node_or_null("VictoryReveal") == null, "初始化失败也不播")

	# ---------- G. 换一局：新 GameManager → 重新播 ----------
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	gm = scene.game_manager
	_check(gm != null, "第二局开局成功")
	_force_win(1)
	scene.call("_show_end_page", "")
	_check(reveal.play_count() == before + 1, "新一局重新播（不因上一局播过而哑掉）")
	var ov2 = end_page.get_node_or_null("VictoryReveal")
	_check(ov2 != null and ov2.visible, "第二局揭晓层可见")
	var card2 = ov2.get_node_or_null("RevealCard") if ov2 else null
	_check(_label_text(card2, "RevealTitle") == "本局结束", "AI 获胜标题「本局结束」")
	var win2 = gm.get_winner()
	var sub2: String = _label_text(card2, "RevealSub")
	_check(win2 != null and sub2 == "获胜者：%s" % win2.player_name,
		"AI 获胜副标题 = 获胜者 + 座位名（实际 %s）" % sub2)
	reveal.reset()
	await process_frame
	_check(end_page.get_node_or_null("VictoryReveal") == null, "reset() 立刻移除揭晓层")

	# ---------- H. 8 人局：行数 / 面板高度仍在画布内 ----------
	scene.call("_show_start_page")
	await process_frame
	scene.player_spin.value = 8
	scene.ai_spin.value = 3
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	gm = scene.game_manager
	_check(gm != null and gm.get_players().size() == 8, "8 人局开局成功")
	_force_win(0)
	scene.call("_show_end_page", "")
	var ov8 = end_page.get_node_or_null("VictoryReveal")
	var card8 = ov8.get_node_or_null("RevealCard") if ov8 else null
	_check(card8 != null and reveal.get_rows().size() == 8, "8 人局渲染 8 行")
	_check(card8 != null and card8.position.y >= 0 and card8.position.y + card8.size.y <= canvas.y,
		"8 行时榜单卡仍在画布内（y %.0f..%.0f）" % [card8.position.y, card8.position.y + card8.size.y])
	_check(card8 != null and _min_font_size(card8) >= 13, "8 人局字号下限不变")
	var ranks8: Array = reveal.get_ranking()
	var ranks8_ok: bool = ranks8.size() == 8
	for i in range(8):
		if i < ranks8.size() and int(ranks8[i]["rank"]) != i + 1:
			ranks8_ok = false
	_check(ranks8_ok, "8 人局名次 1..8 连续")
	_check(ranks8.size() > 0 and bool(ranks8[0]["winner"]), "8 人局胜者仍排第一")
	reveal.reset()

	# ---------- I. 开关 ----------
	reveal.set_enabled(false)
	_check(not reveal.is_enabled(), "可以关掉揭晓（--no-reveal）")
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	gm = scene.game_manager
	_force_win(0)
	var n0: int = reveal.play_count()
	scene.call("_show_end_page", "")
	_check(reveal.play_count() == n0, "关掉后不播")
	_check(end_page.get_node_or_null("VictoryReveal") == null, "关掉后结束页没有揭晓层")
	reveal.set_enabled(true)

	_check(GameUIScript.no_reveal_requested(["--no-reveal"]), "--no-reveal 被识别")
	_check(not GameUIScript.no_reveal_requested(["--touch-ui"]), "无关参数不误伤")
	_check(not GameUIScript.no_reveal_requested([]), "空参数默认不关")

	_finish()




