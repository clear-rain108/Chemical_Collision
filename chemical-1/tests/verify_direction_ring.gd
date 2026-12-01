# ============================================================
# tests/verify_direction_ring.gd
# 出牌方向环（§7）回归锁
#
#   1) 几何自洽：环在牌桌带里、与牌桌框同心、四邻（日志抽屉 / 操作面板 / 提示条）让开，
#      两个极点（箭头所在处）停在牌桌框顶之上 —— 否则箭头会被框底色盖掉
#   2) 参数化：ring_point / ring_tangent 的角度语义（0° 正右、90° 正下；deg 增大 = 顺时针）
#   3) 箭头：顺时针时右极点朝下、左极点朝上；逆时针整支反转
#   4) 节点：DirectionRing 是 GamePage 的子节点、不吃点击、树序在牌桌框之上 / ContentLayer 之下
#   5) 方向反转（方向反转牌）后：环 ↔ 状态栏文字同源同步变色
#   6) 教程文本占用同一块区域时环让位（不叠字）
#
# 运行：godot --headless --path . -s tests/verify_direction_ring.gd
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


func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_geometry()
	_test_param_semantics()
	_test_arrows()
	_test_node()
	await _test_direction_flip()
	_test_tutorial_yield()

	if fails == 0:
		print("ALL DIRECTION RING TESTS PASSED")
	else:
		print("%d DIRECTION RING TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. 几何自洽 ----------------
func _test_geometry() -> void:
	var ring: Rect2 = LayoutScript.ring_rect()
	var band: Rect2 = LayoutScript.board_band()
	_check(band.encloses(ring), "方向环 %s 落在牌桌带 %s 内" % [str(ring), str(band)])
	_check(_approx(ring.get_center().x, LayoutScript.table_frame().get_center().x),
		"方向环与牌桌框同心（%.1f vs %.1f）"
			% [ring.get_center().x, LayoutScript.table_frame().get_center().x])
	_check(ring.position.x >= LayoutScript.LOG_LEFT + LayoutScript.LOG_W,
		"方向环左 %.0f 在日志抽屉右 %.0f 之外"
			% [ring.position.x, LayoutScript.LOG_LEFT + LayoutScript.LOG_W])
	_check(ring.end.x <= LayoutScript.ACTION_LEFT,
		"方向环右 %.0f 不压操作面板列左 %.0f" % [ring.end.x, LayoutScript.ACTION_LEFT])
	_check(ring.end.y <= LayoutScript.HINT_BOTTOM - LayoutScript.HINT_H,
		"方向环底 %.0f 不压提示条顶 %.0f"
			% [ring.end.y, LayoutScript.HINT_BOTTOM - LayoutScript.HINT_H])
	# 箭头所在的上下两个极点：都在牌桌框顶之上
	for deg in [0.0, 180.0]:
		var p: Vector2 = LayoutScript.ring_point(deg)
		_check(p.y <= LayoutScript.TABLE_TOP,
			"极点(%.0f°) y %.0f 停在牌桌框顶 %.0f 之上（箭头不会被框盖住）"
				% [deg, p.y, LayoutScript.TABLE_TOP])
	var bad: Array = LayoutScript.band_violations()
	_check(bad.is_empty(), "Layout.band_violations() 为空（%s）"
		% (" / ".join(bad) if not bad.is_empty() else "无冲突"))


# ---------------- 2. 参数语义 ----------------
func _test_param_semantics() -> void:
	var c: Vector2 = LayoutScript.RING_CENTER
	var right: Vector2 = LayoutScript.ring_point(0.0)
	var bottom: Vector2 = LayoutScript.ring_point(90.0)
	var left: Vector2 = LayoutScript.ring_point(180.0)
	_check(right.is_equal_approx(c + Vector2(LayoutScript.RING_RX, 0)),
		"0° → 正右极点 %s" % str(right))
	_check(bottom.is_equal_approx(c + Vector2(0, LayoutScript.RING_RY)),
		"90° → 正下极点 %s（画布 y 向下）" % str(bottom))
	_check(left.is_equal_approx(c + Vector2(-LayoutScript.RING_RX, 0)),
		"180° → 正左极点 %s" % str(left))
	# 0° 处切线朝下 = 屏幕上顺时针；180° 处切线朝上
	_check(LayoutScript.ring_tangent(0.0).is_equal_approx(Vector2(0, 1)),
		"0° 切线朝下 %s（deg 增大 = 顺时针）" % str(LayoutScript.ring_tangent(0.0)))
	_check(LayoutScript.ring_tangent(180.0).is_equal_approx(Vector2(0, -1)),
		"180° 切线朝上 %s" % str(LayoutScript.ring_tangent(180.0)))
	# 虚线：段数正确、每段都在 [0,360)、落笔比例一致
	var spans: Array = LayoutScript.ring_dash_spans(56)
	_check(spans.size() == 56, "虚线 56 段（实际 %d）" % spans.size())
	var bad := 0
	for s in spans:
		if s.x < 0.0 or s.y > 360.01 or s.y <= s.x:
			bad += 1
	_check(bad == 0, "每段虚线都在 [0,360) 内且非空（异常 %d 段）" % bad)
	_check(LayoutScript.ring_dash_spans(0).is_empty(), "0 段 → 不画（空数组）")


# ---------------- 3. 箭头 ----------------
func _test_arrows() -> void:
	# 顺时针：右极点朝下（tip.y > 圆心 y）、左极点朝上
	var cw_right: PackedVector2Array = LayoutScript.ring_arrow(0.0, true)
	var cw_left: PackedVector2Array = LayoutScript.ring_arrow(180.0, true)
	_check(cw_right.size() == 3, "箭头是三角形（3 个顶点）")
	_check(cw_right[0].y > LayoutScript.RING_CENTER.y,
		"顺时针：右极点箭头尖端朝下（tip y %.1f > 圆心 %.1f）"
			% [cw_right[0].y, LayoutScript.RING_CENTER.y])
	_check(cw_left[0].y < LayoutScript.RING_CENTER.y,
		"顺时针：左极点箭头尖端朝上（tip y %.1f < 圆心 %.1f）"
			% [cw_left[0].y, LayoutScript.RING_CENTER.y])
	# 逆时针：整支反转
	var ccw_right: PackedVector2Array = LayoutScript.ring_arrow(0.0, false)
	_check(ccw_right[0].y < LayoutScript.RING_CENTER.y,
		"逆时针：右极点箭头尖端朝上（tip y %.1f）" % ccw_right[0].y)
	# 三角形高 = RING_ARROW_LEN（尖端到两底角中点）、底边宽 = 2 × HALF_W
	var tip: Vector2 = cw_right[0]
	var b1: Vector2 = cw_right[1]
	var b2: Vector2 = cw_right[2]
	_check(_approx(tip.distance_to((b1 + b2) * 0.5), LayoutScript.RING_ARROW_LEN),
		"箭头高 = RING_ARROW_LEN（实际 %.1f）" % tip.distance_to((b1 + b2) * 0.5))
	_check(_approx(b1.distance_to(b2), LayoutScript.RING_ARROW_HALF_W * 2.0),
		"箭头底边宽 = 2×HALF_W（实际 %.1f）" % b1.distance_to(b2))


# ---------------- 4. 节点 ----------------
func _test_node() -> void:
	var gp = scene.get_node_or_null("GamePage")
	_check(gp != null, "GamePage 存在")
	var node: Control = scene.ui_ring.node
	_check(node != null and is_instance_valid(node), "方向环节点已建（_build_direction_ring）")
	if node == null or not is_instance_valid(node):
		return
	_check(node.name == "DirectionRing", "节点名 DirectionRing（实际 %s）" % node.name)
	_check(node.get_parent() == gp, "挂在 GamePage 上（跟随页面显隐）")
	_check(node.mouse_filter == Control.MOUSE_FILTER_IGNORE, "不吃点击（IGNORE）")
	_check(Rect2(node.position, node.size) == LayoutScript.ring_rect(),
		"节点矩形 = Layout.ring_rect() %s（实际 %s）"
			% [str(LayoutScript.ring_rect()), str(Rect2(node.position, node.size))])
	# 树序：牌桌框之后、ContentLayer 之前
	var frame: Control = scene.table_frame
	_check(frame != null and is_instance_valid(frame) and node.get_index() > frame.get_index(),
		"画在牌桌框之上（index %d > %d）" % [node.get_index(), frame.get_index()])
	var cl = scene._layer(0)
	_check(cl != null and node.get_index() < cl.get_index(),
		"画在 ContentLayer 之下（index %d < %d）—— 小卡 / 日志抽屉能盖住压过来的弧"
			% [node.get_index(), cl.get_index()])
	# 幂等
	var before: int = gp.get_child_count()
	scene.call("_build_direction_ring")
	_check(gp.get_child_count() == before, "重复 _build_direction_ring() 不重复建节点")


# ---------------- 5. 方向反转 ----------------
func _test_direction_flip() -> void:
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	var gm = scene.game_manager
	_check(gm != null, "开局后 game_manager 就绪")
	if gm == null:
		return
	gm.direction_clockwise = true
	scene.call("_update_direction_ring")
	scene.call("_update_status_bar")
	var dir_lbl: Label = scene.status_dir_label
	_check(dir_lbl != null and dir_lbl.text.contains("顺时针"),
		"顺时针：状态栏方向行「%s」" % (dir_lbl.text if dir_lbl else "无"))
	_check(dir_lbl != null and dir_lbl.text.contains("→"), "顺时针：箭头朝右 →")
	_check(scene.ui_ring.is_clockwise(), "顺时针：环按顺时针画")
	var cw_color: Color = scene.ui_ring.status_color(gm)

	gm.direction_clockwise = false
	scene.call("_update_direction_ring")
	scene.call("_update_status_bar")
	_check(dir_lbl != null and dir_lbl.text.contains("逆时针"),
		"逆时针：状态栏方向行「%s」" % (dir_lbl.text if dir_lbl else "无"))
	_check(dir_lbl != null and dir_lbl.text.contains("←"), "逆时针：箭头朝左 ←")
	_check(not scene.ui_ring.is_clockwise(), "逆时针：环整支反转")
	var ccw_color: Color = scene.ui_ring.status_color(gm)
	_check(not cw_color.is_equal_approx(ccw_color),
		"顺 / 逆时针环色不同（%s vs %s）" % [str(cw_color), str(ccw_color)])
	_check(gm.get_direction_clockwise() == false, "方向真源在 game_manager（环只读）")
	# 复位，免得影响后面的断言
	gm.direction_clockwise = true
	scene.call("_update_direction_ring")
	scene.call("_update_status_bar")


# ---------------- 6. 教程期间让位 ----------------
func _test_tutorial_yield() -> void:
	var tut: Label = scene.tutorial_label
	var node: Control = scene.ui_ring.node
	if tut == null or node == null:
		_check(false, "教程文本 / 环节点缺失，无法验证让位")
		return
	tut.text = "教程第 1 步：先看清桌面（临时文本）"
	tut.visible = true
	scene.call("_update_direction_ring")
	_check(not node.visible, "教程文本在场 → 方向环让位（visible=false）")
	tut.text = ""
	tut.visible = false
	scene.call("_update_direction_ring")
	_check(node.visible, "教程结束 → 方向环恢复显示")
