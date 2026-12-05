# ============================================================
# tests/verify_seats.gd
# 席位卡（§2 / §3.7 / §3.8）回归锁
#
#   1) 几何：seat_rects() 弧位三档（1~3 张 180×86 / 4 张 160×76 / 5~7 张 104×52），
#      卡心沿一道上凸弧等分，卡底一律 182，张张落在 44..816 × 62..186 里、互不重叠
#   1b) 弧（§3.7）：两端最低、中间最高、左右对称、卡心等距；弧幅 24 / 34 / 46 按档给
#   1c) 三面围坐（§3.8）：1~7 个人机 → 马蹄形七个槽位（下排左右 / 上排左右 / 顶排 1~3），
#      内沿距桌沿极点 56px、左右严格镜像、极角单调（顺时针）、满座顶排压成小卡；
#      seat_rects(n, true) 与 seat_rects(n) 并存（8 个人机才退回弧位）
#   1d) 满座混档（§3.8）：同一局里 180×86 与 104×52 并存，seat_metrics() 各按自己的卡高换档
#   2) 卡内几何：seat_metrics() 的头像 / 名字 / 手牌数 / 牌背堆 / 圆点都在卡内，
#      按高度等比缩放（0.83 / 0.73 / 0.50）且字号有下限；5~7 人的小卡不画牌背堆
#   3) 节点：SeatLayer 挂在 GamePage 上、不吃点击、树序在牌桌框 / 方向环之后、
#      ContentLayer 之前；重复 build() 不重复建节点；卡不旋转（§3.7 弃倾斜）
#   4) 实况：卡数 = 玩家数 - 1、不含自己、名字与手牌数跟数据走；
#      1~7 个人机都三面围坐（§3.8；4 人以上不再退回弧位），
#      教程文本在场时退回顶部弧、教程结束后自动搬回
#   5) 当前行动者：卡描边换绿 + 头像绿圈 + 右下小圆点；换人后跟着换
#   6) 复用：内容签名没变时一个节点都不重建（AI 每手都走 _refresh_ui）
#   7) 徽章：冷却「冷」/ 已过「过」/ 接炸中「炸」（只标族炸主人）
#   8) 退休：InfoLabel 隐藏；18 号牌型大字（TableLabel）整块删除（§3.7），
#      牌型名并入副标题 TableSubLabel 首位
#
# 运行：godot --headless --path . -s tests/verify_seats.gd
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


func _approx(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) < tol


func _rect(node: Control) -> Rect2:
	return Rect2(node.position, node.size)


# 逐像素比矩形（float32 存储 vs Layout 的 float64：155.3333 直接用 == 会假红）
func _same_rect(a: Rect2, b: Rect2) -> bool:
	return _approx(a.position.x, b.position.x) and _approx(a.position.y, b.position.y) \
		and _approx(a.size.x, b.size.x) and _approx(a.size.y, b.size.y)


func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_geometry()
	_test_arc()
	_test_around()
	_test_around_slots()
	_test_around_mixed()
	_test_metrics()
	_test_node()
	await _test_live()
	await _test_tutorial_fallback()
	await _test_small_cards_live()
	await _test_around_live()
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
	# 1 张：180×86，卡心在 44..816 里居中（x = 340），不抬（没有「一排」可弧）
	var one: Array = LayoutScript.seat_rects(1)
	_check(one.size() == 1 and one[0] == Rect2(340, 96, 180, 86),
		"1 个人机 → 居中一张 180×86（%s）" % str(one[0] if one.size() == 1 else "无"))
	# 2 张：贴住弧的两端，一样高（弧幅在两端为 0）
	var two: Array = LayoutScript.seat_rects(2)
	_check(two.size() == 2, "2 个人机 → 2 张卡")
	if two.size() == 2:
		_check(two[0].size == Vector2(180, 86) and two[1].size == Vector2(180, 86),
			"3 人局：两张都是 180×86")
		_check(_approx(two[0].position.x, 44.0) and _approx(two[1].end.x, 816.0),
			"两张贴住弧的两端（x 44 / 右沿 %.0f）" % two[1].end.x)
		_check(_approx(two[0].position.y, two[1].position.y),
			"两张一样高（n = 2 时弧幅为 0，%.0f）" % two[0].position.y)
		_check(not two[0].intersects(two[1]), "左右两张卡不相交")
	# 3 张：中间那张抬到 72（弧顶），两端 96；卡心等距
	var three: Array = LayoutScript.seat_rects(3)
	_check(three.size() == 3, "3 个人机 → 3 张卡")
	if three.size() == 3:
		_check(_approx(three[1].position.x, 340.0),
			"中间那张 x = 340（卡心 430 = 桌面中线，实际 %.0f）" % three[1].position.x)
		_check(_approx(three[0].position.y, 96.0) and _approx(three[1].position.y, 72.0)
				and _approx(three[2].position.y, 96.0),
			"3 张 y = 96 / 72 / 96（弧幅 24，中间抬满）")
		_check(_approx(three[1].get_center().x - three[0].get_center().x,
				three[2].get_center().x - three[1].get_center().x),
			"3 张卡心等距（%.1f）" % (three[1].get_center().x - three[0].get_center().x))
		_check(not three[0].intersects(three[1]) and not three[1].intersects(three[2]),
			"3 张两两不相交")
	# 4 张：160×76，弧幅 34（卡更小 → 余量更大 → 弧更明显）
	var mid: Array = LayoutScript.seat_rects(4)
	_check(mid.size() == 4, "4 个人机 → 4 张卡")
	if mid.size() == 4:
		var mid_ok := true
		for r in mid:
			if r.size != Vector2(160, 76):
				mid_ok = false
		_check(mid_ok, "4 张都是 160×76（比大卡小一档）")
		_check(_approx(mid[0].position.x, 44.0) and _approx(mid[3].end.x, 816.0),
			"4 张贴住弧的两端（x 44 / 右沿 %.0f）" % mid[3].end.x)
		_check(_approx(mid[1].position.y, 106.0 - 34.0 * (8.0 / 9.0), 0.05)
				and _approx(mid[1].position.y, mid[2].position.y, 0.01),
			"4 张：中间两张抬到 %.1f（两端 106、弧幅 34）" % mid[1].position.y)
	# 5~7 张：104×52 一行放完（7 张 + 7.3px 间距是 772px 的硬上限）
	var many: Array = LayoutScript.seat_rects(7)
	_check(many.size() == 7, "7 个人机（8 人局）→ 7 张卡")
	if many.size() == 7:
		var small_ok := true
		for r in many:
			if r.size != Vector2(104, 52):
				small_ok = false
		_check(small_ok, "7 张都是 104×52（一行放完，不再换第二行）")
		_check(_approx(many[0].position.x, 44.0) and _approx(many[6].end.x, 816.0),
			"7 张贴住弧的两端（x 44 / 右沿 %.0f）" % many[6].end.x)
		_check(_approx(many[6].position.x - many[5].end.x, 7.33, 0.05),
			"7 张间距 %.1f（不重叠，也不挤成一片）" % (many[6].position.x - many[5].end.x))
	# Layout 自检里也锁了席位带
	var bad: Array = LayoutScript.band_violations()
	_check(bad.is_empty(), "Layout.band_violations() 为空（%s）"
		% (" / ".join(bad) if not bad.is_empty() else "无冲突"))
	var band: Rect2 = LayoutScript.seat_band()
	_check(_approx(band.position.y, 62.0) and _approx(band.end.y, 186.0)
			and _approx(band.end.x, 824.0),
		"席位带 = 16..824 × 62..186（实际 %s）" % str(band))


# ---------------- 1b. 弧上等分（§3.7） ----------------
func _test_arc() -> void:
	# 三档尺寸 / 弧幅：卡越小、上下余量越大，弧给得越明显
	_check(LayoutScript.seat_card_size(1) == Vector2(180, 86)
			and LayoutScript.seat_card_size(3) == Vector2(180, 86),
		"1~3 张 → 180×86")
	_check(LayoutScript.seat_card_size(4) == Vector2(160, 76), "4 张 → 160×76")
	_check(LayoutScript.seat_card_size(5) == Vector2(104, 52)
			and LayoutScript.seat_card_size(7) == Vector2(104, 52), "5~7 张 → 104×52")
	_check(_approx(LayoutScript.seat_arc_lift(3), 24.0)
			and _approx(LayoutScript.seat_arc_lift(4), 34.0)
			and _approx(LayoutScript.seat_arc_lift(7), 46.0),
		"弧幅 24 / 34 / 46")
	# 弧的形状：两端最低、中间最高、左右对称、两端卡底 = 182
	for n in [2, 3, 5, 6, 7]:
		var rects: Array = LayoutScript.seat_rects(n)
		var base: float = rects[0].position.y
		var top_ok := true
		var bottom_ok := true
		var sym_ok := true
		var mid_lifted := false
		for i in range(rects.size()):
			if rects[i].position.y > base + 0.01:
				top_ok = false
			if rects[i].end.y > 182.01:
				bottom_ok = false
			if rects[i].position.y < base - 0.5:
				mid_lifted = true
			if not _approx(rects[i].position.y,
					rects[rects.size() - 1 - i].position.y, 0.5):
				sym_ok = false
		_check(top_ok, "%d 张：两端最低（基准线 %.0f）" % [n, base])
		_check(bottom_ok, "%d 张：卡底都不越过 182" % n)
		_check(mid_lifted or n == 2,
			"%d 张：中间确实抬起来了（n = 2 时没有「中间」，弧幅自然为 0）" % n)
		_check(_approx(rects[0].end.y, 182.0) and _approx(rects[rects.size() - 1].end.y, 182.0),
			"%d 张：两端卡底 = 182（%.0f / %.0f）"
				% [n, rects[0].end.y, rects[rects.size() - 1].end.y])
		_check(sym_ok, "%d 张：弧左右对称" % n)
	# 卡心等分 + 正中一张落在桌面中线
	var many: Array = LayoutScript.seat_rects(7)
	var step: float = many[1].get_center().x - many[0].get_center().x
	var even := true
	for i in range(1, many.size()):
		if not _approx(many[i].get_center().x - many[i - 1].get_center().x, step, 0.01):
			even = false
	_check(even, "7 张：卡心等分（步距 %.1f）" % step)
	_check(_approx(many[3].get_center().x, 430.0),
		"7 张：正中间那张卡心 = 430（桌面中线，实际 %.1f）" % many[3].get_center().x)
	# 弧顶不许顶出桌面底板（68），弧底不许压到抽屉 / 教程文本（186）
	var y_min: float = 9999.0
	var y_max: float = -9999.0
	for n in [1, 2, 3, 4, 5, 6, 7]:
		for r in LayoutScript.seat_rects(n):
			y_min = minf(y_min, r.position.y)
			y_max = maxf(y_max, r.end.y)
	_check(y_min >= LayoutScript.TABLE_TOP,
		"所有档位的最高卡顶 %.0f 仍在底板顶 %.0f 之下" % [y_min, LayoutScript.TABLE_TOP])
	_check(y_max <= LayoutScript.SEAT_BAND_BOTTOM,
		"所有档位的卡底 %.0f 都停在 %.0f 之上" % [y_max, LayoutScript.SEAT_BAND_BOTTOM])


# ---------------- 1c. 三面围坐（§3.8） ----------------
# 1~3 个人机不再挤在顶带，而是围着桌沿坐：左 / 上 / 右各一张大卡。
func _test_around() -> void:
	var top: Rect2 = LayoutScript.side_seat_top_rect()
	var left: Rect2 = LayoutScript.side_seat_left_rect()
	var right: Rect2 = LayoutScript.side_seat_right_rect()
	# 三席都是大卡：卡内元素不用重排，seat_metrics() 一套通用
	_check(top.size == Vector2(180, 86) and left.size == Vector2(180, 86)
			and right.size == Vector2(180, 86),
		"围坐三席都是 180×86（%s / %s / %s）" % [str(top.size), str(left.size), str(right.size)])
	# 顶席：卡心 = 桌面中线，卡底 = 席位带底 − 4（坐在桌沿上）
	_check(_approx(top.get_center().x, LayoutScript.RING_CENTER.x)
			and _approx(top.end.y,
				LayoutScript.SEAT_BAND_BOTTOM - LayoutScript.SEAT_ARC_BOTTOM_PAD),
		"顶席卡心 x %.0f = 桌面中线 %.0f、卡底 %.0f = 带底 − 4"
			% [top.get_center().x, LayoutScript.RING_CENTER.x, top.end.y])
	# 左右席：内沿距桌沿极点 SIDE_SEAT_GAP（56），纵向 SIDE_SEAT_TOP..BOTTOM
	_check(_approx(LayoutScript.RING_LEFT - left.end.x, LayoutScript.SIDE_SEAT_GAP)
			and _approx(right.position.x - LayoutScript.RING_RIGHT, LayoutScript.SIDE_SEAT_GAP),
		"左右席内沿各距桌沿极点 %.0f（左 %.0f / 右 %.0f）"
			% [LayoutScript.SIDE_SEAT_GAP, LayoutScript.RING_LEFT - left.end.x,
				right.position.x - LayoutScript.RING_RIGHT])
	_check(_approx(left.position.y, LayoutScript.SIDE_SEAT_TOP)
			and _approx(left.end.y, LayoutScript.SIDE_SEAT_BOTTOM)
			and _approx(right.position.y, LayoutScript.SIDE_SEAT_TOP),
		"左右席纵向 %.0f..%.0f（实际 %.0f..%.0f）"
			% [LayoutScript.SIDE_SEAT_TOP, LayoutScript.SIDE_SEAT_BOTTOM,
				left.position.y, left.end.y])
	# 左右镜像：两张卡心之和 = 桌面中线 × 2（三张一起看才是「坐一圈」）
	_check(_approx(left.get_center().x + right.get_center().x,
			LayoutScript.RING_CENTER.x * 2.0),
		"左右席关于桌面中线镜像（心 %.1f / %.1f，中线 %.1f）"
			% [left.get_center().x, right.get_center().x, LayoutScript.RING_CENTER.x])
	# 侧席让开两个硬邻居：牌库堆（右）与操作面板列（下）
	_check(right.position.x >= LayoutScript.deck_pile_rect().end.x,
		"右席左 %.0f 让开牌库堆右 %.0f"
			% [right.position.x, LayoutScript.deck_pile_rect().end.x])
	_check(left.end.y <= LayoutScript.ACTION_TOP_REAL,
		"侧席底 %.0f 在操作面板列实际最高顶 %.0f 之上"
			% [left.end.y, LayoutScript.ACTION_TOP_REAL])
	# 1 / 2 / 3 个人机 → 顶 / 左右 / 左顶右（顺序 = 出牌顺序，从左到右）
	var one: Array = LayoutScript.seat_around_rects(1)
	var two: Array = LayoutScript.seat_around_rects(2)
	var three: Array = LayoutScript.seat_around_rects(3)
	_check(one.size() == 1 and _same_rect(one[0], top), "1 个人机 → 只有顶席")
	_check(two.size() == 2 and _same_rect(two[0], left) and _same_rect(two[1], right),
		"2 个人机 → 左 + 右（两个对手分坐两侧）")
	_check(three.size() == 3 and _same_rect(three[0], left)
			and _same_rect(three[1], top) and _same_rect(three[2], right),
		"3 个人机 → 左 + 顶 + 右（顺序 = 出牌顺序）")
	_check(LayoutScript.seat_around_rects(0).is_empty()
			and LayoutScript.seat_around_rects(9).size() == LayoutScript.SEAT_AROUND_MAX,
		"围坐位自己夹在 1~%d（0 → 空、9 → %d 张）"
			% [LayoutScript.SEAT_AROUND_MAX, LayoutScript.seat_around_rects(9).size()])
	# 唯一入口：seat_rects(n, around)，默认参数仍是弧位（旧调用零改动）
	var via_flag: Array = LayoutScript.seat_rects(3, true)
	_check(via_flag.size() == 3 and _same_rect(via_flag[0], left)
			and _same_rect(via_flag[1], top) and _same_rect(via_flag[2], right),
		"seat_rects(3, true) = 围坐位（三面围坐唯一入口）")
	var default_arc: Array = LayoutScript.seat_rects(3)
	var explicit_arc: Array = LayoutScript.seat_rects(3, false)
	var same := default_arc.size() == explicit_arc.size()
	if same:
		for i in range(default_arc.size()):
			if not _same_rect(default_arc[i], explicit_arc[i]):
				same = false
	_check(same, "seat_rects(n) ≡ seat_rects(n, false)（默认 = 弧上等分）")
	_check(LayoutScript.seat_rects(4, true).size() == 4
			and _same_rect(LayoutScript.seat_rects(4, true)[0],
				LayoutScript.side_seat_left_rect())
			and not _same_rect(LayoutScript.seat_rects(4, true)[0], LayoutScript.seat_rects(4)[0]),
		"4 个人机也走围坐位（左下 + 顶排两张 + 右下，不再挤回顶弧）")
	var eight_around: Array = LayoutScript.seat_rects(8, true)
	var eight_arc: Array = LayoutScript.seat_rects(8)
	_check(eight_around.size() == eight_arc.size()
			and _same_rect(eight_around[0], eight_arc[0]),
		"8 个人机（SEAT_AROUND_MAX 之外）退回弧上等分（around 被忽略）")


# ---------------- 1d. 围坐槽位表（§3.8）：1~7 个人机 ----------------
# 槽位固定七个：左下 / 左上 / 顶左 / 顶中 / 顶右 / 右上 / 右下；n 张取前 n 个，
# 于是每一档都关于 x = 567 镜像、按顺时针（极角递减）出牌。满座（n = 7）顶排压成小卡。
func _test_around_slots() -> void:
	var l_lo: Rect2 = LayoutScript.side_seat_left_rect()
	var l_up: Rect2 = LayoutScript.side_seat_left_upper_rect()
	var r_up: Rect2 = LayoutScript.side_seat_right_upper_rect()
	var r_lo: Rect2 = LayoutScript.side_seat_right_rect()
	var top: Rect2 = LayoutScript.side_seat_top_rect()
	var pair: Array = LayoutScript.side_seat_top_pair()
	var trio: Array = LayoutScript.side_seat_top_trio()
	# 固定像素表：改一个数就要来这里跟着改（改不动就是「故意的」）
	_check(_same_rect(l_lo, Rect2(80, 244, 180, 86)) and _same_rect(r_lo, Rect2(874, 244, 180, 86)),
		"下排侧席 = 80..260 / 874..1054 × 244..330（%s / %s）" % [str(l_lo), str(r_lo)])
	_check(_same_rect(l_up, Rect2(80, 96, 180, 86)) and _same_rect(r_up, Rect2(874, 96, 180, 86)),
		"上排侧席 = 与下排同一条竖线 × 96..182（%s / %s）" % [str(l_up), str(r_up)])
	_check(_same_rect(top, Rect2(477, 96, 180, 86)),
		"顶席 = 477..657 × 96..182，卡心踩桌面中线（%s）" % str(top))
	if pair.size() != 2 or trio.size() != 3:
		_check(false, "槽位表不完整（顶排两张 %d / 顶排三张 %d）" % [pair.size(), trio.size()])
		return
	var pair_gap: float = pair[1].position.x - pair[0].end.x
	_check(_same_rect(pair[0], Rect2(329, 96, 180, 86))
			and _same_rect(pair[1], Rect2(625, 96, 180, 86))
			and _approx(pair_gap, LayoutScript.SEAT_TOP_PAIR_GAP),
		"顶排两张 = 329..509 + 625..805（缝 %.0f = SEAT_TOP_PAIR_GAP %.0f）"
			% [pair_gap, LayoutScript.SEAT_TOP_PAIR_GAP])
	var trio_gap: float = trio[1].position.x - trio[0].end.x
	_check(_same_rect(trio[0], Rect2(319, 130, 104, 52))
			and _same_rect(trio[1], Rect2(515, 130, 104, 52))
			and _same_rect(trio[2], Rect2(711, 130, 104, 52))
			and _approx(trio_gap, LayoutScript.SEAT_TOP_TRIO_GAP),
		"顶排三张 = 319..423 + 515..619 + 711..815（小卡 104×52、缝 %.0f）" % trio_gap)
	# 每一档 = 前 n 个槽位（顺序就是出牌顺序：左下 → 左上 → 顶排 → 右上 → 右下）
	var slot_table: Dictionary = {
		1: [top],
		2: [l_lo, r_lo],
		3: [l_lo, top, r_lo],
		4: [l_lo, pair[0], pair[1], r_lo],
		5: [l_lo, l_up, top, r_up, r_lo],
		6: [l_lo, l_up, pair[0], pair[1], r_up, r_lo],
		7: [l_lo, l_up, trio[0], trio[1], trio[2], r_up, r_lo],
	}
	var slots_ok := true
	var count_ok := true
	for n in range(1, 8):
		var got: Array = LayoutScript.seat_around_rects(n)
		var want: Array = slot_table[n]
		if got.size() != want.size() or got.size() != n:
			count_ok = false
			continue
		for i in range(got.size()):
			if not _same_rect(got[i], want[i]):
				slots_ok = false
	_check(count_ok, "1~7 个人机都排满 n 张（不多不少）")
	_check(slots_ok, "每一档 = 固定槽位序列的前 n 个（左下 → 左上 → 顶 → 右上 → 右下）")
	# 通用不变量：镜像 / 顺时针 / 两两不相交 / 在桌面底板内 / 顶带卡底 182
	var mirror_ok := true
	var cw_ok := true
	var free_ok := true
	var inside_ok := true
	var top_bottom_ok := true
	var table_rect: Rect2 = LayoutScript.table_frame()
	var band_bottom: float = LayoutScript.SEAT_BAND_BOTTOM - LayoutScript.SEAT_ARC_BOTTOM_PAD
	for n in range(1, 8):
		var rects: Array = LayoutScript.seat_around_rects(n)
		for i in range(rects.size()):
			var r: Rect2 = rects[i]
			if not table_rect.encloses(r):
				inside_ok = false
			if r.end.y <= LayoutScript.SIDE_SEAT_TOP and not _approx(r.end.y, band_bottom):
				top_bottom_ok = false
			if not _approx(r.get_center().x + rects[rects.size() - 1 - i].get_center().x,
					LayoutScript.RING_CENTER.x * 2.0):
				mirror_ok = false
			for j in range(i + 1, rects.size()):
				if r.intersects(rects[j]):
					free_ok = false
		for i in range(1, rects.size()):
			var p0: Vector2 = rects[i - 1].get_center()
			var p1: Vector2 = rects[i].get_center()
			var a0: float = atan2(LayoutScript.RING_CENTER.y - p0.y,
				p0.x - LayoutScript.RING_CENTER.x)
			var a1: float = atan2(LayoutScript.RING_CENTER.y - p1.y,
				p1.x - LayoutScript.RING_CENTER.x)
			if a1 >= a0 - 0.0001:
				cw_ok = false
	_check(mirror_ok, "每一档都关于 x = %.0f 严格镜像" % LayoutScript.RING_CENTER.x)
	_check(cw_ok, "出牌顺序 = 顺时针（以 (%.0f,%.0f) 为极点，极角严格递减）"
		% [LayoutScript.RING_CENTER.x, LayoutScript.RING_CENTER.y])
	_check(free_ok, "同一档里任意两张都不相交（含满座顶排缝 92）")
	_check(inside_ok, "所有围坐位都坐在桌面底板 %s 内" % str(table_rect))
	_check(top_bottom_ok, "顶带（顶排 / 上排侧席）卡底一律 %.0f = 席位带底 − 4" % band_bottom)


# ---------------- 1e. 满座混档的卡内几何（§3.8）----------------
# 同一档里既有 180×86 又有 104×52：seat_metrics() 按各自的卡高换档，
# 所以侧席 4 张仍画牌背堆、顶排 3 张不画（s = 0.5 < 0.6），字号也都还在下限之上。
func _test_around_mixed() -> void:
	var seven: Array = LayoutScript.seat_around_rects(7)
	if seven.size() != 7:
		_check(false, "满座应有 7 个围坐位（实际 %d）" % seven.size())
		return
	var side_ok := true
	var top_ok := true
	var boxes_ok := true
	for i in range(seven.size()):
		var m: Dictionary = LayoutScript.seat_metrics(seven[i])
		var is_top: bool = i >= 2 and i <= 4
		if is_top:
			if not _approx(float(m["scale"]), 0.5) or bool(m["pile_visible"]):
				top_ok = false
			if int(m["name_font"]) < 9 or int(m["count_font"]) < 8:
				top_ok = false
		else:
			if not _approx(float(m["scale"]), 86.0 / 104.0) or not bool(m["pile_visible"]):
				side_ok = false
		if not seven[i].encloses(Rect2(m["name_rect"])) \
				or not seven[i].encloses(Rect2(m["count_rect"])) \
				or not seven[i].grow(0.01).has_point(m["avatar_center"]):
			boxes_ok = false
	_check(side_ok, "满座侧席 4 张仍是 0.83 档 + 画牌背堆")
	_check(top_ok, "满座顶排 3 张是 0.50 档 + 不画牌背堆 + 字号有下限")
	_check(boxes_ok, "满座 7 张的头像 / 名字 / 手牌数盒子都在各自卡内（混档不会串档）")


# ---------------- 2. 卡内几何 ----------------
func _test_metrics() -> void:
	# 1~3 人：180×86 → 0.83
	var big: Rect2 = LayoutScript.seat_rects(2)[0]
	var mb: Dictionary = LayoutScript.seat_metrics(big)
	_check(_approx(mb["scale"], 86.0 / 104.0, 0.01),
		"大卡缩放 = 86/104 ≈ 0.83（实际 %.2f）" % mb["scale"])
	_check(_approx(mb["avatar_r"], 20.0 * 86.0 / 104.0, 0.01),
		"头像半径 %0.1f（20 × 缩放）" % mb["avatar_r"])
	_check(big.grow(0.01).has_point(mb["avatar_center"]), "头像圆心在卡内 %s" % str(mb["avatar_center"]))
	_check(big.encloses(Rect2(mb["name_rect"])), "名字行在卡内 %s" % str(mb["name_rect"]))
	_check(big.encloses(Rect2(mb["count_rect"])), "手牌数在卡内 %s" % str(mb["count_rect"]))
	_check(int(mb["name_font"]) == 13,
		"大卡名字字号 13（缓曲线 13 × 0.97，实际 %d）" % int(mb["name_font"]))
	_check(bool(mb["pile_visible"]), "大卡画牌背堆")
	# 4 人：160×76 → 0.73
	var mid: Rect2 = LayoutScript.seat_rects(4)[0]
	var mm: Dictionary = LayoutScript.seat_metrics(mid)
	_check(_approx(mm["scale"], 76.0 / 104.0, 0.01),
		"4 人卡缩放 = 76/104 ≈ 0.73（实际 %.2f）" % mm["scale"])
	_check(int(mm["name_font"]) < int(mb["name_font"]),
		"4 人卡名字字号降档（%d < %d）" % [int(mm["name_font"]), int(mb["name_font"])])
	_check(mid.encloses(Rect2(mm["name_rect"])) and mid.encloses(Rect2(mm["count_rect"])),
		"4 人卡名字行 / 手牌数都在卡内")
	_check(bool(mm["pile_visible"]), "4 人卡仍画牌背堆（0.73 ≥ 0.6）")
	# 5~7 人：104×52 → 0.50，字号有下限、两行不叠、不画牌背堆
	var small: Rect2 = LayoutScript.seat_rects(7)[0]
	var ms: Dictionary = LayoutScript.seat_metrics(small)
	_check(_approx(ms["scale"], 0.5), "小卡缩放 = 52/104 = 0.50（实际 %.2f）" % ms["scale"])
	_check(int(ms["name_font"]) >= 9 and int(ms["count_font"]) >= 8,
		"小卡字号有下限（名字 %d / 手牌 %d）" % [int(ms["name_font"]), int(ms["count_font"])])
	_check(small.encloses(Rect2(ms["name_rect"])), "小卡名字行在卡内 %s" % str(ms["name_rect"]))
	_check(small.encloses(Rect2(ms["count_rect"])), "小卡手牌数在卡内 %s" % str(ms["count_rect"]))
	_check(float(ms["count_rect"].position.y) >= float(ms["name_rect"].position.y) + 18.0,
		"小卡两行不叠（名字顶 %.0f，手牌数顶 %.0f —— 12 号字墨高 17）"
			% [float(ms["name_rect"].position.y), float(ms["count_rect"].position.y)])
	_check(not bool(ms["pile_visible"]), "5~7 人的小卡不画牌背堆（13×16 只是噪点）")
	_check(float(ms["dot_r"]) >= 3.0, "小卡的行动圆点不小于 3px（实际 %.1f）" % ms["dot_r"])
	_check(_approx(float(mm["dot_r"]), 5.0 * 76.0 / 104.0, 0.01),
		"4 人卡的圆点按缩放走（%.1f）" % mm["dot_r"])
	# 徽章列（三枚竖排）整列落在卡内，且行距不小于字高（否则「冷 / 过 / 炸」会叠在一起）
	for m_pair in [[big, mb], [small, ms]]:
		var r: Rect2 = m_pair[0]
		var m: Dictionary = m_pair[1]
		var bh: float = maxf(float(m["badge_size"]), 15.0)
		var last: float = float(m["badge_y0"]) + float(m["badge_step"]) * 2.0 + bh
		_check(last <= r.end.y + 0.01,
			"三枚徽章整列落在卡内（底 %.1f ≤ %.1f）" % [last, r.end.y])
		_check(float(m["badge_step"]) >= bh - 0.01,
			"徽章行距 %.1f ≥ 字高 %.1f（不叠字）" % [m["badge_step"], bh])
	# 牌背堆（只在显示它的档位上量）：4 张按 step 错开，最右一张仍在卡内，
	# 而且堆顶必须让过「手牌 N」那一行文字（4 人档卡只有 76 高，最容易压上去）
	for m_pair in [[big, mb], [mid, mm]]:
		var r: Rect2 = m_pair[0]
		var m: Dictionary = m_pair[1]
		var step: float = m["pile_step"]
		var origin: Vector2 = m["pile_origin"]
		var card_size: Vector2 = m["pile_card"]
		var last_end: Vector2 = origin + Vector2(step * float(LayoutScript.SEAT_PILE_COUNT - 1), 0.0) + card_size
		_check(r.grow(0.01).has_point(last_end),
			"牌背堆最后一张右下角 %s 在卡内 %s" % [str(last_end), str(r)])
		var count_bottom: float = m["count_rect"].end.y
		_check(origin.y >= count_bottom + 2.0 - 0.01,
			"牌背堆顶 %.1f 让过手牌数行底 %.1f" % [origin.y, count_bottom])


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
	# 卡位与 Layout 一致（§3.8：3 个人机 + 无教程文本 → 三面围坐）
	var around: bool = scene.ui_seats.layout_around()
	_check(around, "3 个人机、没有教程文本 → 三面围坐（layout_around）")
	var rects: Array = LayoutScript.seat_rects(scene.ui_seats.card_count(), around)
	var placed_ok := true
	var upright := true
	for i in range(scene.ui_seats.card_count()):
		var card = scene.ui_seats.cards[i]
		if _rect(card) != Rect2(rects[i]):
			placed_ok = false
		if not _approx(card.rotation_degrees, 0.0) or card.pivot_offset != Vector2.ZERO:
			upright = false
	_check(placed_ok, "每张卡都落在 Layout.seat_rects(%d, %s) 上"
		% [rects.size(), "true" if around else "false"])
	_check(upright, "席位卡不旋转（rotation 0、pivot (0,0)：§3.7 弃倾斜）")
	var inner: Array = _card_inner_ok()
	_check(bool(inner[0]), "卡内文字 / 徽章的盒子都没探出卡沿（大卡）")
	_check(bool(inner[1]), "牌背堆顶让过「手牌 N」行（大卡）")


# 教程文本占着右栏上部（620..1125 × 186..284）时，右席没有落点 → 3 张卡整体退回顶部弧；
# 教程一结束要能自己搬回围坐位（排法进签名，否则内容没变就永远换不过去）。
func _test_tutorial_fallback() -> void:
	var tut: Label = scene.tutorial_label
	if tut == null:
		_check(false, "教程文本节点缺失，无法验证围坐回退")
		return
	scene.call("_update_seats")
	var n: int = scene.ui_seats.card_count()
	if n != 3:
		_check(false, "回退用例需要 3 个人机（实际 %d 张卡）" % n)
		return
	tut.text = "教程第 1 步：先看清桌面（临时文本）"
	tut.visible = true
	scene.call("_update_seats")
	_check(not scene.ui_seats.layout_around(),
		"教程文本在场 → 退回顶部弧（layout_around = false）")
	var arc: Array = LayoutScript.seat_rects(n)
	var on_arc := true
	for i in range(n):
		if not _same_rect(_rect(scene.ui_seats.cards[i]), arc[i]):
			on_arc = false
	_check(on_arc, "回退后 %d 张卡落在 seat_rects(%d) 的弧上（右席让开教程文本）" % [n, n])
	tut.text = ""
	tut.visible = false
	scene.call("_update_seats")
	_check(scene.ui_seats.layout_around(), "教程结束 → 自动搬回三面围坐")
	var around: Array = LayoutScript.seat_around_rects(n)
	var back_ok := true
	for i in range(scene.ui_seats.cards.size()):
		if not _same_rect(_rect(scene.ui_seats.cards[i]), around[i]):
			back_ok = false
	_check(back_ok, "搬回后 %d 张卡落在围坐位上（左 / 顶 / 右）" % n)
	# 单遍时序（§3.8）：教程文本由 `_update_tutorial_label()` 算出来，而排法与环的让位都读它。
	# 若 `_refresh_ui()` 把文本排在最后，同一遍里读到的还是**上一遍**的可见性 —— 教程第一次出字
	# 那一下右席会压在字上、环也不让位，得等下一次刷新才纠正。所以这里只调**一次** `_refresh_ui()`，
	# 就要求已经让位；再调一次就要求已经搬回。
	var gm = scene.game_manager
	if gm == null:
		return
	gm.tutorial_level0_phase = 3            # 第零关第 3 步 = 牌局练习，教程文本在场
	scene.call("_refresh_ui")
	_check(scene.tutorial_label.visible and not scene.ui_seats.layout_around(),
		"一遍 _refresh_ui 内完成让位：文本已出字 + 卡已退回顶部弧")
	var ring = scene.ui_ring
	_check(ring == null or ring.node == null or not ring.node.visible,
		"同一遍里方向环也已让位（环与教程文本占同一块区域）")
	gm.tutorial_level0_phase = 0
	scene.call("_refresh_ui")
	_check(not scene.tutorial_label.visible and scene.ui_seats.layout_around(),
		"教程结束的那一遍就搬回围坐（不用等第二次刷新）")


# 卡内 Label 的盒子是否都在卡里 / 牌背堆是否让过「手牌 N」行。
# 为什么要在实况里量：`Control` 只长不缩 —— size 若在 add_child 之前设，
# 会被「默认字号」的最小尺寸（约 16×23）撑住，小卡徽章就会漏出右沿 2px。
func _card_inner_ok() -> Array:
	var inside_ok := true
	var pile_ok := true
	for i in range(scene.ui_seats.card_count()):
		var card = scene.ui_seats.cards[i]
		for node_name in ["SeatName", "SeatCount", "SeatBadge0", "SeatBadge1", "SeatBadge2"]:
			var lbl = card.get_node_or_null(node_name)
			if lbl == null:
				continue
			var box := Rect2(lbl.position, lbl.size)
			if not Rect2(Vector2.ZERO, card.size).grow(0.01).encloses(box):
				inside_ok = false
		var cnt = card.get_node_or_null("SeatCount")
		var pile = card.get_node_or_null("SeatBack0")
		if cnt != null and pile != null and pile.position.y < cnt.position.y + cnt.size.y + 2.0 - 0.01:
			pile_ok = false
	return [inside_ok, pile_ok]


# 7 张（8 人局）是最挤的一档：满座 = 侧 4 张大卡 + 顶排 3 张小卡（混档），单独开一局量一遍
func _test_small_cards_live() -> void:
	var gm = scene.game_manager
	if gm == null:
		return
	gm.init_game(8, 7, 42)
	for _w in range(3):
		await process_frame
	scene.call("_update_seats")
	_check(scene.ui_seats.card_count() == 7,
		"8 人局画 7 张卡（实际 %d 张）" % scene.ui_seats.card_count())
	_check(scene.ui_seats.layout_around(), "8 人局（7 个人机）= 围坐满座（layout_around）")
	var rects: Array = LayoutScript.seat_rects(7, true)
	var placed_ok := true
	var tier_ok := true
	for i in range(scene.ui_seats.card_count()):
		var card = scene.ui_seats.cards[i]
		if not _same_rect(_rect(card), Rect2(rects[i])):
			placed_ok = false
		var m: Dictionary = LayoutScript.seat_metrics(rects[i])
		var backs: int = 0
		for k in range(LayoutScript.SEAT_PILE_COUNT):
			if card.get_node_or_null("SeatBack%d" % k) != null:
				backs += 1
		if bool(m["pile_visible"]) != (backs == LayoutScript.SEAT_PILE_COUNT):
			tier_ok = false
	_check(placed_ok, "满座 7 张卡都落在 seat_rects(7, true) 上（侧 4 张 + 顶 3 张）")
	_check(tier_ok, "牌背堆按卡档建：侧 4 张大卡有、顶排 3 张小卡没有（s = 0.5 < 0.6）")
	var inner: Array = _card_inner_ok()
	_check(bool(inner[0]), "卡内文字 / 徽章的盒子都没探出卡沿（满座混档）")
	# 切回 4 人局，后面的用例仍按 3 张卡走
	gm.init_game(4, 3, 42)
	for _w in range(3):
		await process_frame
	scene.call("_update_seats")


# 4~6 个人机（5 / 6 / 7 人局）也走围坐位：每档开一局量卡位，量完切回 4 人局
func _test_around_live() -> void:
	var gm = scene.game_manager
	if gm == null:
		return
	for pair in [[5, 4], [6, 5], [7, 6]]:
		var players: int = int(pair[0])
		var ai: int = int(pair[1])
		gm.init_game(players, ai, 42)
		for _w in range(3):
			await process_frame
		scene.call("_update_seats")
		var n: int = scene.ui_seats.card_count()
		var around: bool = scene.ui_seats.layout_around()
		_check(n == ai and around,
			"%d 人局（%d 个人机）→ 三面围坐（%d 张卡，实际 %s）"
				% [players, ai, n, "围坐" if around else "弧"])
		var rects: Array = LayoutScript.seat_rects(n, true)
		var placed_ok := true
		var distinct := {}
		for i in range(n):
			var card = scene.ui_seats.cards[i]
			if not _same_rect(_rect(card), Rect2(rects[i])):
				placed_ok = false
			distinct[Vector2i(int(rects[i].position.x), int(rects[i].position.y))] = true
		_check(placed_ok, "%d 人局：%d 张卡都落在 seat_rects(%d, true) 上" % [players, n, n])
		_check(distinct.size() == n, "%d 人局：%d 张卡各占一个槽位（没有两张叠在一起）"
			% [players, n])
		var inner: Array = _card_inner_ok()
		_check(bool(inner[0]), "%d 人局：卡内文字 / 徽章的盒子都没探出卡沿" % players)
		_check(bool(inner[1]), "%d 人局：牌背堆顶让过「手牌 N」行" % players)
	# 切回 4 人局，后面的用例仍按 3 张卡走
	gm.init_game(4, 3, 42)
	for _w in range(3):
		await process_frame
	scene.call("_update_seats")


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
	# §3.7：18 号牌型大字整块删除 —— 节点不在树里，字段也删了（所以只能 find_child）
	_check(scene.find_child("TableLabel", true, false) == null,
		"18 号牌型大字 TableLabel 已删除（§3.7：牌型名并入副标题）")
	_check(scene.get("table_label") == null,
		"GameUI.table_label 字段已删除（get 到 null，不是残留的失效引用）")
	# 原「桌面」四字小标题（TableTitleLabel，§1 起就隐藏）早就不在了
	_check(scene.find_child("TableTitleLabel", true, false) == null,
		"「桌面」四字小标题已退休（整棵树里不再有这个节点）")
	var sub: Label = scene.table_sub_label
	_check(sub != null and sub.visible, "桌面副标题 TableSubLabel 已建且可见（§3.7 唯一显示位）")
	if sub != null:
		var swant: Rect2 = LayoutScript.table_sub_rect()
		_check(_rect(sub) == swant,
			"桌面副标题在小卡行下方 %s（实际 %s）" % [str(swant), str(_rect(sub))])
		_check(sub.get_theme_font_size("font_size") == 10,
			"副标题 10 号字（实际 %d）" % sub.get_theme_font_size("font_size"))
	# 牌型名确实进了副标题首位（摆一手真牌来验）
	var gm = scene.game_manager
	if gm != null and gm.get_current_player() != null \
			and gm.get_current_player().get_hand_count() >= 1:
		var cp = gm.get_current_player()
		gm.table_cards = [cp.hand[0]]
		gm.table_player_index = gm.get_current_player_index()
		gm.table_pattern = CardPatternsScript.CardPattern.ELEMENT
		scene.call("_update_table_label")
		var pn: String = CardPatternsScript.get_pattern_name(CardPatternsScript.CardPattern.ELEMENT)
		_check(sub.text.begins_with(pn),
			"牌型名「%s」排在副标题最前（%s）" % [pn, sub.text])
		gm.table_cards = []
		gm.table_player_index = -1
		gm.table_pattern = -1
		scene.call("_update_table_label")
		_check(sub.text == "", "空桌副标题清空（空桌中央不留字，实际「%s」）" % sub.text)
	# 席位卡与教程文本带 / 日志抽屉最高形态都不相交（3 人局 = 2 个人机）
	for r in LayoutScript.seat_rects(2):
		_check(not r.intersects(LayoutScript.tutorial_band()),
			"席位卡 %s 不压教程文本带" % str(r))
	var drawer := Rect2(LayoutScript.LOG_LEFT, LayoutScript.LOG_TOP_MIN,
		LayoutScript.LOG_W, LayoutScript.LOG_BOTTOM - LayoutScript.LOG_TOP_MIN)
	for r in LayoutScript.seat_rects(2):
		_check(not r.intersects(drawer), "席位卡 %s 不与日志抽屉最高形态相交" % str(r))



