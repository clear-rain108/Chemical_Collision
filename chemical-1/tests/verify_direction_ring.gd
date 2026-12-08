# ============================================================
# tests/verify_direction_ring.gd
# 出牌方向环（§7）回归锁
#
#   1) 几何自洽：环 = 桌沿 316..818 × 186..402（四条边各钉一个邻居、尺寸恒定，§3.8）、
#      圆心 / 半径与四条边自洽、两个极点（箭头所在处）夹在席位带底与提示条顶之间
#   2) 参数化：ring_point / ring_tangent 的角度语义（0° 正右、90° 正下；deg 增大 = 顺时针）
#   3) 箭头：顺时针时右极点朝下、左极点朝上；逆时针整支反转
#   4) 节点：DirectionRing 是 GamePage 的子节点、不吃点击、树序在牌桌框之上 / ContentLayer 之下
#   5) 方向反转（方向反转牌）后：环 ↔ 状态栏文字同源同步变色
#   5b) 反转过渡（§E2）：方向 / 状态栏立即生效，环色与箭头亮度 420ms 渐变，隐藏时不推进
#   6) 流动（§3.6-b）：tick 相位推进 / 360° 回绕 / 逆时针反向 / 隐藏时不推进 / 相位真的进了虚线
#   7) 教程文本占用同一块区域时环让位（不叠字）
#
# 运行：godot --headless --path . -s tests/verify_direction_ring.gd
# ============================================================
extends SceneTree

const LayoutScript = preload("res://scripts/ui/Layout.gd")
const RingScript = preload("res://scripts/ui/DirectionRing.gd")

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
	await _test_flip_mix()
	_test_flow()
	_test_tutorial_yield()

	if fails == 0:
		print("ALL DIRECTION RING TESTS PASSED")
	else:
		print("%d DIRECTION RING TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)


# ---------------- 1. 几何自洽 ----------------
func _test_geometry() -> void:
	var ring: Rect2 = LayoutScript.ring_rect()
	# §3.8：环 = 桌沿（316..818 × 186..402），四条边各自钉住一个邻居、尺寸恒定，
	# 不再随中央内容尺寸浮动（§3.6-c 的「取景环」已退休）
	_check(_approx(ring.position.x, 316.0) and _approx(ring.position.y, 186.0)
			and _approx(ring.end.x, 818.0) and _approx(ring.end.y, 402.0),
		"桌沿 = 316..818 × 186..402（实际 %s）" % str(ring))
	_check(_approx(ring.size.x, 502.0) and _approx(ring.size.y, 216.0),
		"桌沿 502×216（实际 %.0f×%.0f）" % [ring.size.x, ring.size.y])
	# 四条边各自让开一个硬邻居（改任何一条都必须同时看邻居，见 Layout 常量注释）
	_check(ring.position.x > LayoutScript.LOG_LEFT + LayoutScript.LOG_W,
		"桌沿左 %.0f 在日志抽屉右 %.0f 之外"
			% [ring.position.x, LayoutScript.LOG_LEFT + LayoutScript.LOG_W])
	_check(ring.end.x < LayoutScript.MODE_STRIP_LEFT,
		"桌沿右 %.0f 在警告 toast / 模式窄条左 %.0f 之内"
			% [ring.end.x, LayoutScript.MODE_STRIP_LEFT])
	_check(_approx(ring.position.y, LayoutScript.SEAT_BAND_BOTTOM),
		"桌沿顶 %.0f = 席位卡带底 %.0f（对手的卡坐在桌沿上）"
			% [ring.position.y, LayoutScript.SEAT_BAND_BOTTOM])
	var sub: Rect2 = LayoutScript.table_sub_rect()
	var hint: Rect2 = LayoutScript.hint_strip()
	_check(ring.end.y > sub.end.y and ring.end.y < hint.position.y,
		"桌沿底 %.0f 在副标题底 %.0f 之下、提示条顶 %.0f 之上"
			% [ring.end.y, sub.end.y, hint.position.y])
	# 中央内容（出牌行 ∪ 副标题）整块落在桌面上：一手牌是「摆在桌上的牌」
	var slot: Rect2 = LayoutScript.table_slot_area()
	var content: Rect2 = slot.merge(sub)
	_check(ring.encloses(content), "中央内容 %s 整块落在桌面 %s 里"
		% [str(content), str(ring)])
	_check(ring.size.x > slot.size.x
			and ring.size.y > LayoutScript.table_content_rect().size.y,
		"桌面 %.0f×%.0f 比一手牌（宽 %.0f × 内容高 %.0f）大"
			% [ring.size.x, ring.size.y, slot.size.x,
				LayoutScript.table_content_rect().size.y])
	_check(_approx(ring.get_center().x, slot.get_center().x),
		"桌沿中线 x %.1f = 出牌行中心 %.1f（一手牌正对玩家）"
			% [ring.get_center().x, slot.get_center().x])
	_check(_approx(ring.get_center().x, LayoutScript.RING_CENTER.x)
			and _approx(ring.get_center().y, LayoutScript.RING_CENTER.y),
		"圆心 %.1f,%.1f = RING_CENTER（改四条边必须同步圆心）"
			% [ring.get_center().x, ring.get_center().y])
	_check(_approx(ring.size.x * 0.5, LayoutScript.RING_RX)
			and _approx(ring.size.y * 0.5, LayoutScript.RING_RY),
		"半径 rx %.1f / ry %.1f = 桌沿半宽 / 半高（改边必须同步半径）"
			% [LayoutScript.RING_RX, LayoutScript.RING_RY])
	# 箭头所在的左右两个极点：夹在席位卡带底 186 与提示条顶 426 之间
	for deg in [0.0, 180.0]:
		var p: Vector2 = LayoutScript.ring_point(deg)
		_check(p.y >= LayoutScript.SEAT_BAND_BOTTOM and p.y <= hint.position.y,
			"极点(%.0f°) y %.0f 夹在席位带底 %.0f 与提示条顶 %.0f 之间"
				% [deg, p.y, LayoutScript.SEAT_BAND_BOTTOM, hint.position.y])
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


# ---------------- 5b. 方向反转的颜色过渡（出牌反馈 §E2） ----------------
# 口径：方向本身仍然「立刻」生效（相位符号、状态栏文字、is_clockwise 都是瞬时的），
# 只有「环的颜色 + 箭头亮」走 420ms 过渡 —— 信息优先，动画只是修辞。
func _test_flip_mix() -> void:
	var ring = scene.ui_ring
	var gm = scene.game_manager
	ring.tick(0.5)   # 上一组复位到顺时针时触发的过渡先跑完
	_check(not ring.is_flipping(), "同向刷新后不处于过渡态")
	_check(_approx(ring.mix(), 0.0, 0.01), "顺时针落位 mix = 0（实际 %.2f）" % ring.mix())
	_check(ring.ring_color().is_equal_approx(RingScript.RING_COLOR_CW), "顺时针环色 = 顺时针色")

	# 反转：refresh 之后立刻进过渡，但颜色还没跳过去
	gm.direction_clockwise = false
	scene.call("_update_direction_ring")
	_check(not ring.is_clockwise(), "反转后方向立即生效（信息优先）")
	_check(ring.is_flipping(), "反转后进入过渡态")
	_check(_approx(ring.mix(), 0.0, 0.01), "反转首帧颜色不瞬跳（mix 仍 ≈ 0，实际 %.2f）" % ring.mix())
	_check(ring.status_color(gm).is_equal_approx(RingScript.RING_COLOR_CCW),
		"状态栏颜色立刻变橙（不等过渡）")

	# 过渡中：mix 介于两端；420ms 后收敛
	ring.tick(0.21)
	var mid: float = ring.mix()
	_check(mid > 0.05 and mid < 0.95, "过渡中点颜色介于两端之间（mix=%.2f）" % mid)
	ring.tick(0.21)
	_check(_approx(ring.mix(), 1.0, 0.01), "420ms 后收敛到逆时针色（mix=%.2f）" % ring.mix())
	_check(not ring.is_flipping(), "收敛后退出过渡态")
	_check(ring.ring_color().is_equal_approx(RingScript.RING_COLOR_CCW), "收敛后环色 = 逆时针色")

	# 同向刷新不重启过渡
	scene.call("_update_direction_ring")
	_check(not ring.is_flipping(), "同向刷新不重启过渡")

	# 环隐藏（教程让位 / 非游戏页）时 tick 不推进过渡：省掉看不见的动画
	gm.direction_clockwise = true
	scene.call("_update_direction_ring")
	_check(ring.is_flipping(), "切回顺时针也走过渡（不是只单向渐变）")
	var before: float = ring.mix()
	ring.node.visible = false
	ring.tick(1.0)
	_check(ring.is_flipping() and _approx(ring.mix(), before, 0.001),
		"环隐藏时过渡不推进（mix 保持 %.2f）" % ring.mix())
	ring.node.visible = true
	ring.tick(0.5)
	_check(_approx(ring.mix(), 0.0, 0.01), "复出后继续推进并收敛到顺时针色（mix=%.2f）" % ring.mix())

# ---------------- 6. 流动（§3.6-b） ----------------
func _test_flow() -> void:
	var ring = scene.ui_ring
	# 相位推进：顺时针 26°/s → tick(0.5) = 13°
	ring.set_phase_deg(0.0)
	ring.tick(0.5)
	_check(_approx(ring.phase_deg(), 13.0, 0.5),
		"顺时针：tick(0.5) 相位前进 13°（26°/s，实际 %.1f）" % ring.phase_deg())
	# 回绕：一直加也只落在 [0,360)
	ring.tick(100.0)
	var p: float = ring.phase_deg()
	_check(p >= 0.0 and p < 360.0, "相位始终回绕在 [0,360)（%.1f）" % p)
	# 逆时针：相位反向（用环形差量判，避开 0° 回绕）
	scene.game_manager.direction_clockwise = false
	scene.call("_update_direction_ring")
	_check(not ring.is_clockwise(), "逆时针：环已按逆时针画")
	ring.set_phase_deg(180.0)
	ring.tick(0.5)
	var back: float = fposmod(180.0 - ring.phase_deg(), 360.0)
	_check(_approx(back, 13.0, 0.5), "逆时针：tick(0.5) 相位后退 13°（实际 %.1f）" % back)
	scene.game_manager.direction_clockwise = true
	scene.call("_update_direction_ring")
	# 呼吸与转速解耦（§3.7）：亮度只跟 _elapsed 走，摆相位不动它
	ring.set_elapsed_sec(0.0)
	ring.set_phase_deg(0.0)
	var pulse0: float = ring.arrow_pulse()
	ring.set_phase_deg(180.0)
	_check(_approx(ring.arrow_pulse(), pulse0, 0.001),
		"箭头呼吸与相位无关（相位 0 → 180 亮度不变 %.3f）" % pulse0)
	ring.set_elapsed_sec(0.85)     # 3.4s 的四分之一周期
	_check(ring.arrow_pulse() > pulse0 + 0.1,
		"呼吸按自己的 3.4s 周期走（1/4 周期后 %.3f > %.3f）"
			% [ring.arrow_pulse(), pulse0])
	_check(_approx(pulse0, 1.0 - ring.RING_ARROW_PULSE, 0.001),
		"呼吸谷值 = 1 − RING_ARROW_PULSE（%.2f）" % pulse0)
	ring.node.visible = false
	var before: float = ring.phase_deg()
	ring.tick(1.0)
	_check(_approx(ring.phase_deg(), before), "环隐藏时 tick 不推进（%.1f 保持不变）" % before)
	ring.node.visible = true
	# 相位真的进了虚线：起点角度 = 相位，段数不变
	var shifted: Array = LayoutScript.ring_dash_spans(56, 0.55, 90.0)
	_check(shifted.size() == 56, "带相位的虚线仍是 56 段（实际 %d）" % shifted.size())
	_check(_approx(float(shifted[0].x), 90.0, 0.01),
		"相位 90° → 第一段从 90° 起笔（实际 %.1f）" % float(shifted[0].x))
	_check(not _approx(float(shifted[0].x),
			float(LayoutScript.ring_dash_spans(56)[0].x)),
		"相位改变虚线起点（phase 0 vs 90）")
	_check(LayoutScript.ring_dash_spans(56) == LayoutScript.ring_dash_spans(56, 0.55, 0.0),
		"默认参数 = phase 0（旧断言不受影响）")
	# 光点数量固定（绘制里不随帧增删）
	_check(ring.dot_count() == 10, "流动光点 10 个（实际 %d）" % ring.dot_count())
	# 光点流向与虚线同向（旧实现把 dir 乘了两次，逆时针时光点会倒着流）
	ring.set_phase_deg(100.0)
	_check(_approx(ring.dot_head_deg(), 100.0),
		"顺时针：光点头 = 相位 100（实际 %.1f）" % ring.dot_head_deg())
	_check(_approx(ring.dot_tail_deg(1), 93.0),
		"顺时针：尾巴退到 93（100 − 7，落在行进方向反面）")
	scene.game_manager.direction_clockwise = false
	scene.call("_update_direction_ring")
	ring.set_phase_deg(100.0)
	_check(_approx(ring.dot_head_deg(), 100.0),
		"逆时针：光点头仍是相位 100（不是 −100，方向没被乘两次）")
	_check(_approx(ring.dot_tail_deg(1), 107.0),
		"逆时针：尾巴在 107（100 + 7，与虚线同向后退）")
	scene.game_manager.direction_clockwise = true
	scene.call("_update_direction_ring")


# ---------------- 7. 教程期间让位 ----------------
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
