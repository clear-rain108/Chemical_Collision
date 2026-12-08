# ============================================================
# scripts/ui/VictoryReveal.gd
# 胜利揭晓 + 名次榜（出牌反馈 §E4）：结算页出现的那一下，先盖一层
# 「谁赢了 + 各家还剩几张」的榜单，再淡出把结算卡让出来。
#
# 为什么盖在结束页上、而不是抢在结束页之前切页：
#   `_refresh_ui()` 只要 `is_game_over()` 就反复调 `_show_end_page()`，
#   想在它前面插一个「先播 1.9 秒再进结束页」的状态机，等于给刷新循环加一个
#   必须幂等的中断点（AI / 联机 / 退出三条路径都会踩）。改成「结束页照常建、
#   揭晓层压在上面」—— 揭晓层只是 end_page 的一个子节点，淡出后 visible=false，
#   结束页的淡入 / 入场动画一个都不用改。
#
# 三条不变量：
#   1. 一局只播一次：靠 `_played_gm` 认 GameManager 实例（每局 new 一个），
#      `_show_end_page()` 被反复调用不会重播，换局自然重放，不需要外部 reset；
#   2. 绝不挡点击更久：总时长有上限，播完 visible=false + mouse_filter=IGNORE；
#      中途切页由 reset() 立刻收干净（否则整页按钮永远点不到）；
#   3. 名次是纯函数（build_ranking），排序规则只看「胜者 → 手牌少 → 座位号」，
#      与画法无关，测试可以脱离动画单独验。
# ============================================================
extends RefCounted

# ---- 版式（1024×648 画布，与结束页同一坐标系）----
const PANEL_W := 520.0
const ROW_H := 36.0
const ROW_STEP := 40.0            # 行高 36 + 4 间距
const ROW_TOP := 104.0            # 榜单第一行在面板内的 y
const PANEL_HEAD := 116.0         # 标题 + 副标题占掉的高度
const PANEL_BOTTOM := 26.0
const PANEL_PAD_X := 20.0
const Z_LAYER := 60               # 高于结算卡（0）与页面装饰

# ---- 动画（毫秒）----
const DIM_ALPHA := 0.45           # 压暗程度：够盖住结算卡，又看得见背后的装饰
const BACKDROP_MS := 180.0
const PANEL_MS := 280.0
const PANEL_DELAY_MS := 120.0
const ROW_START_MS := 340.0
const ROW_STAGGER_MS := 70.0
const ROW_MS := 220.0
const HOLD_MS := 950.0            # 全部行显形后再停留这么久，够读名次
const FADE_OUT_MS := 260.0

var _ui = null
var overlay: Control = null       # 整层（含压暗底 + 榜单卡）
var _tween: Tween = null
var _played_gm = null             # 已播过揭晓的那一局（GameManager 实例）
var _ranking: Array = []          # build_ranking() 的结果（测试直读）
var _rows: Array = []             # 行 Panel（按名次顺序）
var _played_count: int = 0
var _enabled: bool = true


func _init(ui) -> void:
	_ui = ui


# 开关（--no-reveal）：录屏 / 无障碍 / 快速回归时可整层关掉，结算页行为零变化
func set_enabled(on: bool) -> void:
	_enabled = on
	if not on:
		reset()


func is_enabled() -> bool:
	return _enabled


# 测试用：实际播过几次（被去重 / 被关掉的调用不计）
func play_count() -> int:
	return _played_count


func get_ranking() -> Array:
	return _ranking


func get_rows() -> Array:
	return _rows


func is_showing() -> bool:
	return overlay != null and is_instance_valid(overlay) and overlay.visible


# ============================================================
# 一、名次（纯数据）
# ============================================================
# 规则：「胜者永远第一 → 手牌少的靠前 → 座位号小的靠前」。
# 牌局结束时胜者手牌为 0，本来就会排在最前；显式先判 winner 是为了
# 「退出 / 未分胜负」这类 winner_index = -1 的局面也能给出稳定顺序。
func build_ranking(gm) -> Array:
	var out: Array = []
	if gm == null:
		return out
	var ps: Array = gm.get_players()
	var win = gm.get_winner()
	for i in range(ps.size()):
		var p = ps[i]
		out.append({
			"seat": i,
			"name": p.player_name,
			"hand": p.hand.size(),
			"winner": p == win,
			"is_ai": p.is_ai,
		})
	out.sort_custom(func(a, b) -> bool:
		if a["winner"] != b["winner"]:
			return a["winner"]
		if a["hand"] != b["hand"]:
			return a["hand"] < b["hand"]
		return a["seat"] < b["seat"])
	for i in range(out.size()):
		out[i]["rank"] = i + 1
	return out


# ============================================================
# 二、播放入口
# ============================================================
# 没有胜者（中途退出 / 初始化失败）不播：那时没有「名次」可说，
# 结束页的标题本身就是结论。
func play(gm) -> void:
	if not _enabled:
		return
	if gm == null or gm == _played_gm:
		return
	if gm.get_winner() == null:
		return
	_played_gm = gm
	_ranking = build_ranking(gm)
	_build(gm)
	_animate()
	_played_count += 1


# 立刻收干净（切页 / 关开关 / 测试）：结束页重新出现时不会留着半透明遮罩
func reset() -> void:
	_destroy()
	_played_gm = null
	_ranking.clear()


func _destroy() -> void:
	# 先停补间再释放节点：补间还活着时把目标 queue_free 掉，同一帧里
	# 后续的 tween_property 会往已释放对象写属性（日志刷 "previously freed"）。
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_rows.clear()
	if overlay != null and is_instance_valid(overlay):
		overlay.visible = false
		overlay.queue_free()
	overlay = null


# ============================================================
# 三、搭层
# ============================================================
func _build(gm) -> void:
	_destroy()
	var page: Control = _ui.end_page
	if page == null or not is_instance_valid(page):
		return

	overlay = Control.new()
	overlay.name = "VictoryReveal"
	# 揭晓期间吞掉点击：这时候结算卡的按钮还在淡入，点下去多半是误触
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = Z_LAYER
	page.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.name = "RevealDim"
	dim.color = Color(0.04, 0.07, 0.10, 0.0)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var win = gm.get_winner()
	var human_win: bool = win != null and not win.is_ai
	var rows: int = _ranking.size()
	var h: float = PANEL_HEAD + float(rows) * ROW_STEP + PANEL_BOTTOM
	var card := Panel.new()
	card.name = "RevealCard"
	card.size = Vector2(PANEL_W, h)
	var page_size: Vector2 = _canvas_size(page)
	card.position = Vector2(round((page_size.x - PANEL_W) * 0.5), round((page_size.y - h) * 0.5))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cs: StyleBoxFlat = _ui._make_panel_style("card")
	cs.bg_color = Color(1, 1, 1, 0.98)
	card.add_theme_stylebox_override("panel", cs)
	# 从 0.9 弹到 1.0：pivot 必须居中，否则缩放会从左上角「长出来」
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2(0.9, 0.9)
	card.modulate.a = 0.0
	overlay.add_child(card)

	var accent: Color = _ui.START_C_ACCENT
	var title: Label = _ui._start_label("胜利！" if human_win else "本局结束", 34,
		accent if human_win else _ui.START_C_SUB, HORIZONTAL_ALIGNMENT_CENTER)
	title.name = "RevealTitle"
	title.position = Vector2(0, 24)
	title.size = Vector2(PANEL_W, 42)
	title.modulate.a = 0.0
	card.add_child(title)

	var sub_text := "获胜者：%s" % win.player_name if win != null else "本局结束"
	if gm.turn_count > 0:
		sub_text += "     ·     共 %d 回合" % gm.turn_count
	var sub: Label = _ui._start_label(sub_text, 16, _ui.START_C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	sub.name = "RevealSub"
	sub.position = Vector2(0, 70)
	sub.size = Vector2(PANEL_W, 24)
	sub.modulate.a = 0.0
	card.add_child(sub)

	var div := ColorRect.new()
	div.name = "RevealDivider"
	div.color = _ui.END_C_DIVIDER
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	div.position = Vector2(PANEL_PAD_X, ROW_TOP - 10.0)
	div.size = Vector2(PANEL_W - PANEL_PAD_X * 2.0, 1)
	div.modulate.a = 0.0
	card.add_child(div)

	for i in range(rows):
		card.add_child(_make_row(i, _ranking[i]))


# 画布尺寸：优先读页面实际大小；headless / 尚未布局时回落到设计画布，
# 否则卡片会被居中到 (0,0) 附近，越界检查全崩。
func _canvas_size(page: Control) -> Vector2:
	if page != null and is_instance_valid(page) and page.size.x > 1.0 and page.size.y > 1.0:
		return page.size
	return Vector2(1152.0, 648.0)


# 一行名次：名次号 / 名字 / 余牌。胜者行用主题蓝 12% 底 + 蓝字，
# 其余行用结束页统计块同款浅蓝底 —— 两档色差够大，一眼看出谁赢。
func _make_row(i: int, info: Dictionary) -> Panel:
	var is_win: bool = bool(info["winner"])
	var row := Panel.new()
	row.name = "RevealRow%d" % i
	row.position = Vector2(PANEL_PAD_X, ROW_TOP + float(i) * ROW_STEP)
	row.size = Vector2(PANEL_W - PANEL_PAD_X * 2.0, ROW_H)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	var accent: Color = _ui.START_C_ACCENT
	sb.bg_color = Color(accent.r, accent.g, accent.b, 0.12) if is_win else _ui.END_C_STAT_BG
	sb.set_corner_radius_all(6)
	sb.corner_detail = 6
	row.add_theme_stylebox_override("panel", sb)
	row.modulate.a = 0.0
	# 淡入时从 base_y + 14 落到 base_y：目标位置必须记下来，
	# 否则中途重播会以「当前（已偏移）位置」为终点，越播越往下。
	row.set_meta("base_y", row.position.y)
	row.set_meta("winner", is_win)
	_rows.append(row)

	var no: Label = _ui._start_label("%d" % int(info["rank"]), 20,
		accent if is_win else _ui.START_C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	no.name = "RevealRow%dRank" % i
	no.position = Vector2(0, 6)
	no.size = Vector2(38, 24)
	row.add_child(no)

	var nm: Label = _ui._start_label(String(info["name"]), 17,
		accent if is_win else _ui.START_C_TITLE, HORIZONTAL_ALIGNMENT_LEFT)
	nm.name = "RevealRow%dName" % i
	nm.position = Vector2(44, 8)
	nm.size = Vector2(300, 22)
	row.add_child(nm)

	var hand_text := "出完" if int(info["hand"]) == 0 else "剩 %d 张" % int(info["hand"])
	var hand: Label = _ui._start_label(hand_text, 14,
		_ui.START_C_SUB if is_win else _ui.START_C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	hand.name = "RevealRow%dHand" % i
	hand.position = Vector2(row.size.x - 130.0, 9)
	hand.size = Vector2(116, 20)
	row.add_child(hand)
	return row


# ============================================================
# 四、动画
# ============================================================
# 一条补间、全部并行、每步显式 delay：这样总时长可以精确算出来
# （_hold_seconds），测试也只要等一个数就能断言「播完了」。
func _animate() -> void:
	if overlay == null or not is_instance_valid(overlay):
		return
	var card = overlay.get_node_or_null("RevealCard")
	var dim = overlay.get_node_or_null("RevealDim")
	if card == null or dim == null:
		return
	overlay.modulate.a = 1.0
	var tw: Tween = _ui.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(dim, "color:a", DIM_ALPHA, BACKDROP_MS / 1000.0)
	tw.parallel().tween_property(card, "modulate:a", 1.0, PANEL_MS / 1000.0)\
		.set_delay(PANEL_DELAY_MS / 1000.0)
	tw.parallel().tween_property(card, "scale", Vector2.ONE, PANEL_MS / 1000.0)\
		.set_delay(PANEL_DELAY_MS / 1000.0).set_trans(Tween.TRANS_BACK)
	for n in [card.get_node_or_null("RevealTitle"), card.get_node_or_null("RevealSub"),
			card.get_node_or_null("RevealDivider")]:
		if n != null:
			tw.parallel().tween_property(n, "modulate:a", 1.0, 0.2).set_delay(0.26)
	var i := 0
	for row in _rows:
		if not is_instance_valid(row):
			i += 1
			continue
		var base_y: float = float(row.get_meta("base_y"))
		row.position.y = base_y + 14.0
		var delay: float = (ROW_START_MS + float(i) * ROW_STAGGER_MS) / 1000.0
		tw.parallel().tween_property(row, "modulate:a", 1.0, ROW_MS / 1000.0).set_delay(delay)
		tw.parallel().tween_property(row, "position:y", base_y, ROW_MS / 1000.0).set_delay(delay)
		i += 1
	var hold: float = _hold_seconds()
	tw.parallel().tween_property(overlay, "modulate:a", 0.0, FADE_OUT_MS / 1000.0).set_delay(hold)
	tw.parallel().tween_callback(_finish).set_delay(hold + FADE_OUT_MS / 1000.0)
	_tween = tw


# 从第一行开始显形，到最后一行落位，再停 HOLD_MS —— 单位：秒
func _hold_seconds() -> float:
	var n: int = maxi(_rows.size() - 1, 0)
	return (ROW_START_MS + float(n) * ROW_STAGGER_MS + ROW_MS + HOLD_MS) / 1000.0


# 播完只做「隐形 + 不挡点击」：节点留着，重复进入结束页也不会重建
func _finish() -> void:
	_tween = null
	if overlay == null or not is_instance_valid(overlay):
		return
	overlay.visible = false
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.modulate.a = 1.0
