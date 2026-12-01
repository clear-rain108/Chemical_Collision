# ============================================================
# scripts/ui/DirectionRing.gd
# 出牌方向环（§7）：牌桌外圈的椭圆虚线 + 两个箭头，逆时针时整环变橙。
#
# 为什么单独立一个模块：环是纯绘制（一个 Control + draw 信号），不参与交互、
# 不吃点击、不持有任何状态 —— 方向的唯一真源仍是
# game_manager.direction_clockwise（方向反转牌会翻它），这里每次刷新只读一次。
# 几何全部来自 Layout.ring_*（M4 起所有 _draw 类装饰都独立成模块，
# TableArea 不再既管牌桌框又管绘制）。
# ============================================================
extends RefCounted

const LayoutScript = preload("res://scripts/ui/Layout.gd")

const RING_DASH_COUNT := 56              # 一圈 56 段虚线（够密，又不会每帧重算太多点）
const RING_LINE_W := 2.0
const RING_COLOR_CW := Color(0.68, 0.76, 0.85, 0.95)   # 顺时针：淡蓝灰
const RING_COLOR_CCW := Color(0.91, 0.55, 0.16, 0.95)  # 逆时针：橙（与警告同色系）
const RING_ARROW_ANGLES := [0.0, 180.0]                # 右极点 / 左极点
const RING_ARC_STEP_DEG := 3.0           # 椭圆弧的折线步长

var _ui = null
var node: Control = null
var _clockwise: bool = true
var _sig: String = ""                    # 上次画的方向（同向不重画）


func _init(ui) -> void:
	_ui = ui


# 幂等：重复调用不重复建节点
func build() -> Control:
	if node != null and is_instance_valid(node):
		return node
	if _ui.game_page == null:
		return null
	var r: Rect2 = LayoutScript.ring_rect()
	var c := Control.new()
	c.name = "DirectionRing"
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.position = r.position
	c.size = r.size
	c.draw.connect(_on_draw)
	_ui.game_page.add_child(c)
	# 树序：背景 → 牌桌框 → 方向环 → 静态文字 / ContentLayer
	# 环必须在框之上（否则下半圈被框底色吃掉），又必须在 ContentLayer 之下
	# （小卡与日志抽屉要能盖住压过来的那一小段弧）。
	var idx: int = _ui.game_page.get_child_count() - 1
	if _ui.table_frame != null and is_instance_valid(_ui.table_frame):
		idx = _ui.table_frame.get_index() + 1
	_ui.game_page.move_child(c, clampi(idx, 0, _ui.game_page.get_child_count() - 1))
	node = c
	return c


# 每帧只读方向 + 决定要不要让位；几何不变，只有颜色与箭头会变
func refresh() -> void:
	if node == null or not is_instance_valid(node):
		return
	var cw := _direction_of(_ui.game_manager)
	# 教程文本占用的正是环的上半圈 —— 教程期间环让位（与日志×规则提醒同一条规矩：
	# 同区域只留一个信息源，别叠字）。
	var tut = _ui.tutorial_label
	var tutorial_busy: bool = tut != null and tut.visible and String(tut.text) != ""
	node.visible = not tutorial_busy
	var sig: String = ("cw" if cw else "ccw") + ("_hidden" if tutorial_busy else "")
	if sig == _sig:
		return
	_sig = sig
	_clockwise = cw
	node.queue_redraw()


# 状态栏那行字与环同源，绝不各写一份（改口径只改这里）
func status_text(gm) -> String:
	return "出牌方向 · 顺时针 →" if _direction_of(gm) else "出牌方向 · 逆时针 ←"


func status_color(gm) -> Color:
	return RING_COLOR_CW if _direction_of(gm) else RING_COLOR_CCW


# 测试用：环当前画的方向（refresh 之后与 game_manager 一致）
func is_clockwise() -> bool:
	return _clockwise


func _direction_of(gm) -> bool:
	if gm == null:
		return true
	return bool(gm.get_direction_clockwise())


# -------- 绘制 --------
func _on_draw() -> void:
	if node == null or not is_instance_valid(node):
		return
	var col: Color = RING_COLOR_CW if _clockwise else RING_COLOR_CCW
	var origin: Vector2 = node.position
	for span in LayoutScript.ring_dash_spans(RING_DASH_COUNT):
		_draw_arc(origin, span.x, span.y, col)
	for deg in RING_ARROW_ANGLES:
		var tri: PackedVector2Array = LayoutScript.ring_arrow(float(deg), _clockwise)
		var local := PackedVector2Array()
		for v in tri:
			local.append(v - origin)
		node.draw_colored_polygon(local, col)


# 椭圆弧用折线近似（CanvasItem 只有圆形的 draw_arc）
func _draw_arc(origin: Vector2, deg0: float, deg1: float, col: Color) -> void:
	var steps: int = maxi(2, int(ceil((deg1 - deg0) / RING_ARC_STEP_DEG)))
	var prev: Vector2 = LayoutScript.ring_point(deg0) - origin
	for i in range(1, steps + 1):
		var deg: float = deg0 + (deg1 - deg0) * float(i) / float(steps)
		var cur: Vector2 = LayoutScript.ring_point(deg) - origin
		node.draw_line(prev, cur, col, RING_LINE_W, true)
		prev = cur
