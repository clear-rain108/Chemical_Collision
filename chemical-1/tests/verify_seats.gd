# ============================================================
# tests/verify_seats.gd
# 席位卡（§2）回归锁
#
#   1) 几何：seat_rects() 三档（1~3 张大卡 / 4 张紧凑一行 / 5~7 张加第二行），
#      张张落在 16..824 × 62..186 自由带里，第二行让开日志抽屉
#   1b) 围坐姿态（§3.6-a）：seat_poses() 中间那张抬高 6 + 左右各内倾 2°，
#      旋转后的 AABB 仍在 68..186 里；紧凑卡只倾斜不抬升；卡节点 pivot 在中心
#   2) 卡内几何：seat_metrics() 的头像 / 名字 / 手牌数 / 牌背堆 / 圆点都在卡内，
#      紧凑卡按高度等比缩放（0.75）且字号有下限
#   3) 节点：SeatLayer 挂在 GamePage 上、不吃点击、树序在牌桌框 / 方向环之后、
#      ContentLayer 之前；重复 build() 不重复建节点
#   4) 实况：卡数 = 玩家数 - 1、不含自己、名字与手牌数跟数据走
#   5) 当前行动者：卡描边换绿 + 头像绿圈 + 右下小圆点；换人后跟着换
#   6) 复用：内容签名没变时一个节点都不重建（AI 每手都走 _refresh_ui）
#   7) 徽章：冷却 ❄ / 已过 ⏸ / 接炸中 ⚠（只标族炸主人）
#   8) 退休：InfoLabel 隐藏；「桌面: …」搬进牌桌框标题行（Layout.table_text_rect()），
#      §3.2 起该行是 18 号牌型大字，「桌面」四字小标题（TableTitleLabel）已彻底删除
#
# 运行：godot --headless --path . -s tests/verify_seats.gd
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


func _approx(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) < tol


func _rect(node: Control) -> Rect2:
	return Rect2(node.position, node.size)


func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_geometry()
	_test_poses()
	_test_metrics()
	_test_node()
	await _test_live()
	_test_active_follow()
	_test_reuse()
	_test_badges()
	_test_retired_labels()

	if fails == 0:
		print("ALL SEAT CARD TESTS PASSED")
	else:
		print("%d SEAT CARD TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. 卡位几何 ----------------
func _test_geometry() -> void:
	_check(LayoutScript.seat_rects(0).is_empty(), "0 个人机 → 不画卡")
	var one: Array = LayoutScript.seat_rects(1)
	_check(one.size() == 1 and one[0] == Rect2(44, 78, 220, 104),
		"1 个人机 → v7 左列大卡 %s" % str(one[0] if one.size() == 1 else "无"))
	var two: Array = LayoutScript.seat_rects(2)
	_check(two.size() == 2, "2 个人机 → 2 张卡")
	if two.size() == 2:
		_check(two[0].size == Vector2(220, 104) and two[1].size == Vector2(220, 104),
			"3 人局：两张都是 220×104 大卡")
		_check(_approx(two[1].position.x, 596.0), "右卡 x = 596（避开 824 起的警告 toast）")
		_check(two[1].end.x <= 824.0, "右卡右沿 %.0f ≤ 824" % two[1].end.x)
		_check(not two[0].intersects(two[1]), "左右两张卡不相交")
	# 3 张：仍是大卡，在 44..816 里均分（三张一字排开，不缩水、不重叠）
	var three: Array = LayoutScript.seat_rects(3)
	_check(three.size() == 3, "3 个人机 → 3 张卡")
	if three.size() == 3:
		var big_ok := true
		for r in three:
			if r.size != Vector2(220, 104) or not _approx(r.position.y, 78.0):
				big_ok = false
		_check(big_ok, "4 人局：3 张仍是 220×104 大卡（不缩水）")
		_check(_approx(three[0].position.x, 44.0) and _approx(three[1].position.x, 320.0)
				and _approx(three[2].position.x, 596.0),
			"3 张 x = 44 / 320 / 596")
		_check(not three[0].intersects(three[1]) and not three[1].intersects(three[2]),
			"3 张两两不相交")
		_check(_approx(three[1].position.x - three[0].end.x,
				three[2].position.x - three[1].end.x),
			"3 张间距相等（%.0f / %.0f）"
				% [three[1].position.x - three[0].end.x, three[2].position.x - three[1].end.x])
		_check(three[2].end.x <= 824.0, "最右一张右沿 %.0f ≤ 824" % three[2].end.x)
	# 4 张起：紧凑一行，按可用宽度均分，右沿不超过 816
	var compact: Array = LayoutScript.seat_rects(4)
	_check(compact.size() == 4, "4 个人机 → 4 张紧凑卡")
	var all_in_band := true
	for r in compact:
		if r.size != Vector2(168, 78) or r.end.x > 824.0 or r.position.y < 62.0:
			all_in_band = false
	_check(all_in_band, "紧凑卡都是 168×78，x 右沿 ≤ 824、顶 ≥ 62")
	if compact.size() == 4:
		_check(_approx(compact[3].end.x, 816.0), "第 4 张右沿 %.0f = 816（距 toast 8px）"
			% compact[3].end.x)
		_check(_approx(compact[1].position.x - compact[0].end.x,
				compact[3].position.x - compact[2].end.x),
			"4 张按可用宽度均分（间距 %.0f）" % (compact[1].position.x - compact[0].end.x))
		_check(compact[0].position.y + compact[0].size.y <= 152.0,
			"紧凑卡底 %.0f 停在「桌面」文案行 152 之上"
				% (compact[0].position.y + compact[0].size.y))
	# 5~7 张：第二行从 320 起（让开日志抽屉 312）
	var many: Array = LayoutScript.seat_rects(7)
	_check(many.size() == 7, "7 个人机（8 人局）→ 7 张卡")
	if many.size() == 7:
		var row2_ok := true
		for i in range(4, 7):
			if many[i].position.y <= many[0].position.y or many[i].position.x < 320.0:
				row2_ok = false
		_check(row2_ok, "第 5~7 张换到第二行、x ≥ 320（不压日志抽屉）")
		_check(many[6].end.x <= 824.0, "第二行最右一张右沿 %.0f ≤ 824" % many[6].end.x)
	# Layout 自检里也锁了席位带
	var bad: Array = LayoutScript.band_violations()
	_check(bad.is_empty(), "Layout.band_violations() 为空（%s）"
		% (" / ".join(bad) if not bad.is_empty() else "无冲突"))
	var band: Rect2 = LayoutScript.seat_band()
	_check(_approx(band.position.y, 62.0) and _approx(band.end.y, 186.0)
			and _approx(band.end.x, 824.0),
		"席位带 = 16..824 × 62..186（实际 %s）" % str(band))


# ---------------- 1b. 围坐姿态（§3.6-a） ----------------
func _test_poses() -> void:
	_check(LayoutScript.seat_poses(0).is_empty(), "0 个人机 → 没有姿态")
	var one: Array = LayoutScript.seat_poses(1)
	_check(one.size() == 1 and _approx(float(one[0]["rot_deg"]), 0.0)
			and Rect2(one[0]["rect"]) == LayoutScript.seat_rects(1)[0],
		"1 张：不抬不斜（单人不排弧）")
	var two: Array = LayoutScript.seat_poses(2)
	_check(two.size() == 2
			and _approx(float(two[0]["rot_deg"]), LayoutScript.SEAT_TILT_DEG)
			and _approx(float(two[1]["rot_deg"]), -LayoutScript.SEAT_TILT_DEG),
		"2 张：左 +%.1f° / 右 −%.1f°（都朝桌心）"
			% [LayoutScript.SEAT_TILT_DEG, LayoutScript.SEAT_TILT_DEG])
	var three: Array = LayoutScript.seat_poses(3)
	_check(three.size() == 3, "3 张：seat_poses 也是 3 张（实际 %d）" % three.size())
	if three.size() == 3:
		var base_y: float = LayoutScript.seat_rects(3)[0].position.y
		_check(_approx(float(three[0]["rot_deg"]), LayoutScript.SEAT_TILT_DEG)
				and _approx(float(three[1]["rot_deg"]), 0.0)
				and _approx(float(three[2]["rot_deg"]), -LayoutScript.SEAT_TILT_DEG),
			"3 张：左 +2° / 中 0° / 右 −2°（中卡正对桌心）")
		_check(_approx(float(three[0]["rect"].position.y), base_y)
				and _approx(float(three[1]["rect"].position.y), base_y - LayoutScript.SEAT_ARC_LIFT)
				and _approx(float(three[2]["rect"].position.y), base_y),
			"3 张：只有中间那张抬 %.0f（两端不动 = 浅弧）" % LayoutScript.SEAT_ARC_LIFT)
		_check(_approx(float(three[1]["rect"].position.y), 72.0),
			"中卡 y = 72（%0.0f），AABB 顶 68.1 仍在底板 68 内"
				% float(three[1]["rect"].position.y))
		# 斜卡的四个角也得在席位带里（AABB 判定）
		var aabb_ok := true
		var aabb_msg := ""
		for i in range(3):
			var box: Rect2 = LayoutScript.seat_aabb(three[i]["rect"], float(three[i]["rot_deg"]))
			if box.position.y < 68.0 or box.end.y > 186.0:
				aabb_ok = false
				aabb_msg = "第 %d 张 AABB y %.1f..%.1f" % [i + 1, box.position.y, box.end.y]
		_check(aabb_ok, "3 张：旋转后的 AABB 都在 68..186 里 %s" % aabb_msg)
	# 紧凑布局：只倾斜不抬升（第一行顶 72 已贴底板，再抬就出板）
	for n in [4, 5, 7]:
		var poses: Array = LayoutScript.seat_poses(n)
		var base: Array = LayoutScript.seat_rects(n)
		var same_y := true
		var tilted := true
		for i in range(poses.size()):
			var r: Rect2 = poses[i]["rect"]
			if not _approx(r.position.y, base[i].position.y) \
					or not _approx(r.position.x, base[i].position.x):
				same_y = false
			if absf(float(poses[i]["rot_deg"])) > LayoutScript.SEAT_COMPACT_TILT + 0.01:
				tilted = false
		_check(same_y, "%d 张紧凑卡：不抬升、不挪位（两行布局的弧会断）" % n)
		_check(tilted, "%d 张紧凑卡：内倾不超过 ±%.1f°"
			% [n, LayoutScript.SEAT_COMPACT_TILT])
	# 每行两端的内倾方向：最左正、最右负（行内只有 1 张时不斜）
	var p4: Array = LayoutScript.seat_poses(4)
	_check(_approx(float(p4[0]["rot_deg"]), LayoutScript.SEAT_COMPACT_TILT)
			and _approx(float(p4[3]["rot_deg"]), -LayoutScript.SEAT_COMPACT_TILT),
		"4 张：左端 +%.1f° / 右端 −%.1f°"
			% [LayoutScript.SEAT_COMPACT_TILT, LayoutScript.SEAT_COMPACT_TILT])
	_check(_approx(float(LayoutScript.seat_poses(5)[4]["rot_deg"]), 0.0),
		"5 张：第二行只有一张 → 不斜")
	# 5 张起第二行也在 AABB 里（x 不越 824、底不越 466）
	var many: Array = LayoutScript.seat_poses(7)
	var row2_ok := true
	for i in range(4, many.size()):
		var box: Rect2 = LayoutScript.seat_aabb(many[i]["rect"], float(many[i]["rot_deg"]))
		if box.end.x > 824.0 or box.end.y > 466.0 or box.position.x < 16.0:
			row2_ok = false
	_check(row2_ok, "7 张：第二行旋转后 x ∈ 16..824、y 底 ≤ 466")


# ---------------- 2. 卡内几何 ----------------
func _test_metrics() -> void:
	var big: Rect2 = LayoutScript.seat_rects(2)[0]
	var mb: Dictionary = LayoutScript.seat_metrics(big)
	_check(_approx(mb["scale"], 1.0), "大卡缩放 = 1.0（实际 %.2f）" % mb["scale"])
	_check(_approx(mb["avatar_r"], 20.0), "头像半径 20（实际 %.1f）" % mb["avatar_r"])
	_check(big.grow(0.01).has_point(mb["avatar_center"]), "头像圆心在卡内 %s" % str(mb["avatar_center"]))
	_check(big.encloses(Rect2(mb["name_rect"])), "名字行在卡内 %s" % str(mb["name_rect"]))
	_check(big.encloses(Rect2(mb["count_rect"])), "手牌数在卡内 %s" % str(mb["count_rect"]))
	_check(int(mb["name_font"]) == LayoutScript.SEAT_NAME_FONT,
		"大卡名字字号 = %d（实际 %d）" % [LayoutScript.SEAT_NAME_FONT, int(mb["name_font"])])
	# 紧凑卡：等比缩到 0.75，字号降档但有下限
	var small: Rect2 = LayoutScript.seat_rects(4)[0]
	var ms: Dictionary = LayoutScript.seat_metrics(small)
	_check(_approx(ms["scale"], 0.75), "紧凑卡缩放 0.75（实际 %.2f）" % ms["scale"])
	_check(int(ms["name_font"]) < int(mb["name_font"]),
		"紧凑卡名字字号降档（%d < %d）" % [int(ms["name_font"]), int(mb["name_font"])])
	_check(int(ms["name_font"]) >= 9 and int(ms["count_font"]) >= 8,
		"紧凑卡字号有下限（名字 %d / 手牌 %d）" % [int(ms["name_font"]), int(ms["count_font"])])
	_check(small.encloses(Rect2(ms["name_rect"])), "紧凑卡名字行在卡内")
	# 牌背堆：4 张按 step 错开，最右一张仍在卡内
	for m_pair in [[big, mb], [small, ms]]:
		var r: Rect2 = m_pair[0]
		var m: Dictionary = m_pair[1]
		var step: float = m["pile_step"]
		var origin: Vector2 = m["pile_origin"]
		var card_size: Vector2 = m["pile_card"]
		var last_end: Vector2 = origin + Vector2(step * float(LayoutScript.SEAT_PILE_COUNT - 1), 0.0) + card_size
		_check(r.grow(0.01).has_point(last_end),
			"牌背堆最后一张右下角 %s 在卡内 %s" % [str(last_end), str(r)])


# ---------------- 3. 节点 ----------------
func _test_node() -> void:
	var gp = scene.get_node_or_null("GamePage")
	_check(gp != null, "GamePage 存在")
	var node: Control = scene.ui_seats.node
	_check(node != null and is_instance_valid(node), "席位层已建（_build_seats）")
	if node == null or not is_instance_valid(node):
		return
	_check(node.name == "SeatLayer", "节点名 SeatLayer（实际 %s）" % node.name)
	_check(node.get_parent() == gp, "挂在 GamePage 上（跟随页面显隐）")
	_check(node.mouse_filter == Control.MOUSE_FILTER_IGNORE, "席位层不吃点击（IGNORE）")
	var frame: Control = scene.table_frame
	_check(frame != null and node.get_index() > frame.get_index(),
		"画在牌桌框之上（index %d > %d）" % [node.get_index(), frame.get_index()])
	var ring: Control = scene.ui_ring.node
	_check(ring != null and node.get_index() > ring.get_index(),
		"画在方向环之上（index %d > %d）—— 树序保持不变（§3.6-c 后两者几何上已不相交）"
			% [node.get_index(), ring.get_index()])
	var cl = scene._layer(0)
	_check(cl != null and node.get_index() < cl.get_index(),
		"画在 ContentLayer 之下（index %d < %d）—— 抽屉展开时能盖住卡"
			% [node.get_index(), cl.get_index()])
	var before: int = gp.get_child_count()
	scene.call("_build_seats")
	_check(gp.get_child_count() == before, "重复 _build_seats() 不重复建节点")
	# 卡本身也不吃点击（它是纯展示）
	for card in scene.ui_seats.cards:
		_check(card.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"席位卡不吃点击（%s）" % card.name)


# ---------------- 4. 实况 ----------------
func _test_live() -> void:
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	var gm = scene.game_manager
	_check(gm != null, "开局后 game_manager 就绪")
	if gm == null:
		return
	scene.call("_update_seats")
	var n: int = int(gm.get_player_count())
	_check(scene.ui_seats.card_count() == n - 1,
		"卡数 = 玩家数 - 1（%d 张 / %d 人）" % [scene.ui_seats.card_count(), n])
	var players: Array = gm.get_players()
	var me: int = -1
	for i in range(n):
		if not players[i].is_ai:
			me = i
			break
	_check(me >= 0, "找到本地视角座位（%d）" % me)
	var seats: Array = []
	for i in range(scene.ui_seats.card_count()):
		seats.append(scene.ui_seats.seat_of(i))
	_check(not seats.has(me), "本地座位不出卡（%s 不含 %d）" % [str(seats), me])
	var names_ok := true
	var counts_ok := true
	for i in range(scene.ui_seats.card_count()):
		var card = scene.ui_seats.cards[i]
		var seat: int = scene.ui_seats.seat_of(i)
		var p = players[seat]
		var name_lbl = card.get_node_or_null("SeatName")
		var cnt_lbl = card.get_node_or_null("SeatCount")
		if name_lbl == null or name_lbl.text != String(p.player_name):
			names_ok = false
		if cnt_lbl == null or cnt_lbl.text != "手牌 %d" % int(p.get_hand_count()):
			counts_ok = false
	_check(names_ok, "每张卡的名字 = 该座位 player_name")
	_check(counts_ok, "每张卡的手牌数跟 get_hand_count() 走")
	# 卡位与 Layout 一致（§3.6-a 起用 seat_poses：中间那张会抬高，位置以 pose 为准）
	var poses: Array = LayoutScript.seat_poses(scene.ui_seats.card_count())
	var placed_ok := true
	var rot_ok := true
	var pivot_ok := true
	for i in range(scene.ui_seats.card_count()):
		var card = scene.ui_seats.cards[i]
		if _rect(card) != Rect2(poses[i]["rect"]):
			placed_ok = false
		if not _approx(card.rotation_degrees, float(poses[i]["rot_deg"])):
			rot_ok = false
		if card.pivot_offset != card.size * 0.5:
			pivot_ok = false
	_check(placed_ok, "每张卡都落在 Layout.seat_poses(%d) 的 rect 上" % poses.size())
	if not poses.is_empty():
		_check(rot_ok, "每张卡的角度 = seat_poses() 的 rot_deg（%.1f°）"
			% float(poses[0]["rot_deg"]))
	_check(pivot_ok, "旋转支点在卡中心（pivot_offset = size/2，不然会绕左上角甩出去）")


# ---------------- 5. 当前行动者跟着换 ----------------
func _test_active_follow() -> void:
	var gm = scene.game_manager
	if gm == null or scene.ui_seats.card_count() == 0:
		return
	# 挑一个「有卡」的座位当行动者：卡描边 / 头像圈 / 圆点三处都要亮
	var target: int = scene.ui_seats.seat_of(0)
	gm.current_player_index = target
	scene.call("_update_seats")
	var card = scene.ui_seats.cards[0]
	var dot = card.get_node_or_null("SeatActiveDot")
	_check(dot != null and dot.visible, "轮到它：右下小圆点亮起")
	var sb: StyleBoxFlat = card.get_theme_stylebox("panel")
	_check(sb != null and sb is StyleBoxFlat
			and sb.border_color.is_equal_approx(Color(0.153, 0.682, 0.376, 1.0)),
		"轮到它：卡描边换成行动绿（%s）" % (str(sb.border_color) if sb is StyleBoxFlat else "无"))
	var avatar = card.get_node_or_null("SeatAvatar")
	var asb: StyleBoxFlat = avatar.get_theme_stylebox("panel") if avatar else null
	_check(asb != null and asb is StyleBoxFlat
			and asb.border_color.is_equal_approx(Color(0.153, 0.682, 0.376, 1.0)),
		"轮到它：头像外圈也是行动绿")
	# 换成另一个人 → 上一张卡的强调色必须收回
	if scene.ui_seats.card_count() > 1:
		var other: int = scene.ui_seats.seat_of(1)
		gm.current_player_index = other
		scene.call("_update_seats")
		_check(not dot.visible, "换人后上一张卡的小圆点熄灭")
		var sb2: StyleBoxFlat = card.get_theme_stylebox("panel")
		_check(sb2 is StyleBoxFlat and not sb2.border_color.is_equal_approx(Color(0.153, 0.682, 0.376, 1.0)),
			"换人后上一张卡恢复中性描边")
		var dot2 = scene.ui_seats.cards[1].get_node_or_null("SeatActiveDot")
		_check(dot2 != null and dot2.visible, "新的行动者卡亮起小圆点")


# ---------------- 6. 内容签名复用 ----------------
func _test_reuse() -> void:
	var before_ids: Array = []
	for card in scene.ui_seats.cards:
		before_ids.append(card.get_instance_id())
	scene.call("_update_seats")
	scene.call("_update_seats")
	var same := true
	for i in range(scene.ui_seats.cards.size()):
		if scene.ui_seats.cards[i].get_instance_id() != before_ids[i]:
			same = false
	_check(same, "内容没变：连续刷新不重建节点（%d 张）" % before_ids.size())
	# 手牌数变了 → 只改文字，节点还是那批
	var gm = scene.game_manager
	if gm == null or scene.ui_seats.card_count() == 0:
		return
	var seat: int = scene.ui_seats.seat_of(0)
	var p = gm.get_players()[seat]
	var hand: Array = p.hand
	var back = hand[hand.size() - 1] if hand.size() > 0 else null
	if back != null:
		hand.remove_at(hand.size() - 1)
		scene.call("_update_seats")
		var cnt = scene.ui_seats.cards[0].get_node_or_null("SeatCount")
		_check(cnt != null and cnt.text == "手牌 %d" % hand.size(),
			"手牌少一张：卡上数字跟着变（%s）" % (cnt.text if cnt else "无"))
		_check(scene.ui_seats.cards[0].get_instance_id() == before_ids[0],
			"手牌变了也不重建卡（只改文字）")
		hand.append(back)
		scene.call("_update_seats")


# ---------------- 7. 徽章 ----------------
func _test_badges() -> void:
	var gm = scene.game_manager
	if gm == null or scene.ui_seats.card_count() == 0:
		return
	var seat: int = scene.ui_seats.seat_of(0)
	var p = gm.get_players()[seat]
	# §3.6：徽章不再是「20px 实心圆 + 白色 emoji」，而是无底彩色单字
	var b0 = scene.ui_seats.cards[0].get_node_or_null("SeatBadge0")
	_check(b0 is Label, "徽章是 Label（§3.6 去掉实心圆底，实际 %s）"
		% (b0.get_class() if b0 != null else "无"))
	if b0 is Label:
		_check(b0.text == "冷", "徽章文案是单字「冷」（实际 %s）" % b0.text)
		_check(not b0.has_theme_stylebox_override("panel"),
			"徽章没有底色 StyleBox（不再是一块实心圆）")
		_check(b0.get_theme_font_size("font_size") == 10,
			"徽章字号 10（实际 %d）" % b0.get_theme_font_size("font_size"))
		_check(b0.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT, "徽章右对齐（贴卡右边）")
	_check(scene.ui_seats.cards[0].get_node_or_null("SeatBadgeLabel0") == null,
		"旧的子 Label（SeatBadgeLabel0）已退休")
	# 冷却「冷」
	p.clan_bomb_cooling = true
	scene.call("_update_seats")
	_check(scene.ui_seats.cards[0].get_node("SeatBadge0").visible, "族炸冷却：「冷」徽章亮起")
	p.clan_bomb_cooling = false
	# 已过「过」
	p.has_passed = true
	scene.call("_update_seats")
	_check(scene.ui_seats.cards[0].get_node("SeatBadge1").visible, "已过牌：「过」徽章亮起")
	p.has_passed = false
	scene.call("_update_seats")
	_check(not scene.ui_seats.cards[0].get_node("SeatBadge1").visible, "过牌状态复位：徽章熄灭")
	# 接炸中「炸」：只标族炸主人
	gm.clan_bomb_chain_active = true
	gm.clan_bomb_owner = seat
	scene.call("_update_seats")
	_check(scene.ui_seats.cards[0].get_node("SeatBadge2").visible,
		"接炸中：族炸主人的「炸」徽章亮起")
	if scene.ui_seats.card_count() > 1:
		_check(not scene.ui_seats.cards[1].get_node("SeatBadge2").visible,
			"接炸中：其他座位不亮「炸」（链激活时全标等于没信息）")
	gm.clan_bomb_chain_active = false
	gm.clan_bomb_owner = -1
	scene.call("_update_seats")
	_check(not scene.ui_seats.cards[0].get_node("SeatBadge2").visible, "接炸链结束：「炸」熄灭")


# ---------------- 8. 退休的两块文字 ----------------
func _test_retired_labels() -> void:
	var info: Label = scene.info_label
	_check(info != null and not info.visible, "InfoLabel 已隐藏（玩家链改由席位卡承担）")
	var tbl: Label = scene.table_label
	_check(tbl != null, "TableLabel 仍在（§3.2 起是 18 号大字「桌面: 族炸」）")
	if tbl != null:
		var want: Rect2 = LayoutScript.table_text_rect()
		_check(_rect(tbl) == want,
			"桌面大字在内容行 %s（实际 %s）" % [str(want), str(_rect(tbl))])
		_check(LayoutScript.table_frame().encloses(_rect(tbl)), "桌面大字落在牌桌框内")
		_check(tbl.text.begins_with("桌面"), "文案仍以「桌面」开头（%s）" % tbl.text)
	# §3.2：原「桌面」四字小标题（TableTitleLabel，§1 起就隐藏）正式退休 ——
	# 它的位置与职责由 18 号大字接管，副标题另占一行。
	# 用 find_child 而不是读 game_ui.table_title_label：那个字段已经删了，读它会直接脚本报错。
	_check(scene.find_child("TableTitleLabel", true, false) == null,
		"「桌面」四字小标题已退休（§3.2，整棵树里不再有这个节点）")
	var sub: Label = scene.table_sub_label
	_check(sub != null and sub.visible, "桌面副标题 TableSubLabel 已建且可见（§3.2）")
	if sub != null:
		var swant: Rect2 = LayoutScript.table_sub_rect()
		_check(_rect(sub) == swant,
			"桌面副标题在小卡行下方 %s（实际 %s）" % [str(swant), str(_rect(sub))])
	# 席位卡与教程文本带 / 日志抽屉最高形态都不相交（3 人局 = 2 个人机）
	for r in LayoutScript.seat_rects(2):
		_check(not r.intersects(LayoutScript.tutorial_band()),
			"席位卡 %s 不压教程文本带" % str(r))
	var drawer := Rect2(LayoutScript.LOG_LEFT, LayoutScript.LOG_TOP_MIN,
		LayoutScript.LOG_W, LayoutScript.LOG_BOTTOM - LayoutScript.LOG_TOP_MIN)
	for r in LayoutScript.seat_rects(2):
		_check(not r.intersects(drawer), "席位卡 %s 不与日志抽屉最高形态相交" % str(r))



