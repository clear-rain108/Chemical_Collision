# ============================================================
# scripts/ui/TableInner.gd
# 桌面底板的内层装饰（§1）：1px 虚线内框 + 8 列周期表网格。
#
# 为什么单独立一个模块：和 DirectionRing 同一条规矩 —— 纯 draw 的装饰不进 TableArea
# 的状态机。它是底板 Panel 的子节点，坐标相对底板，只在建的时候画一次（几何不变）。
#
# 依赖的几何全部来自 Layout：table_inner()（内框矩形）/ table_grid_x()（7 条竖线的 x）。
# 颜色 / 线宽是本模块自己的「装饰参数」（不改配色规范，也不吃 UITheme 的 kind）。
# ============================================================
extends RefCounted

const LayoutScript = preload("res://scripts/ui/Layout.gd")

const DASH_ON := 9.0                              # 虚线：画 9
const DASH_OFF := 8.0                             #       停 8
const DASH_W := 1.0
const DASH_COLOR := Color(0.765, 0.820, 0.886, 1.0)   # #C3D1E2
const GRID_W := 1.0
const GRID_COLOR := Color(0.906, 0.933, 0.973, 1.0)   # #E7EEF8（比虚线再淡一档）

var _ui = null
var node: Control = null


func _init(ui) -> void:
	_ui = ui


# 幂等：重复调用不重复建节点。parent 必须是 TableFrame（坐标按底板左上角算）。
func build(parent: Control) -> Control:
	if node != null and is_instance_valid(node):
		return node
	if parent == null or not is_instance_valid(parent):
		return null
	var r: Rect2 = LayoutScript.table_inner()
	var origin: Vector2 = LayoutScript.table_frame().position
	var c := Control.new()
	c.name = "TableInner"
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.position = r.position - origin
	c.size = r.size
	c.draw.connect(_on_draw)
	parent.add_child(c)
	node = c
	return c


func _on_draw() -> void:
	if node == null or not is_instance_valid(node):
		return
	var sz: Vector2 = node.size
	# 周期表网格先画（在最底下），虚线框压在上面
	for x in LayoutScript.table_grid_x():
		var lx: float = float(x) - LayoutScript.table_inner().position.x
		node.draw_line(Vector2(lx, 0.0), Vector2(lx, sz.y), GRID_COLOR, GRID_W)
	_dashed_rect(sz)


# 四条边各按「画 9 / 停 8」铺一遍；起点固定，所以四个拐角都是实线（不会缺角）
func _dashed_rect(sz: Vector2) -> void:
	_dash_edge(Vector2(0.0, 0.0), Vector2(sz.x, 0.0))
	_dash_edge(Vector2(sz.x, 0.0), sz)
	_dash_edge(sz, Vector2(0.0, sz.y))
	_dash_edge(Vector2(0.0, sz.y), Vector2(0.0, 0.0))


func _dash_edge(a: Vector2, b: Vector2) -> void:
	var total: float = a.distance_to(b)
	if total <= 0.0:
		return
	var dir: Vector2 = (b - a) / total
	var t: float = 0.0
	while t < total:
		var t2: float = minf(t + DASH_ON, total)
		node.draw_line(a + dir * t, a + dir * t2, DASH_COLOR, DASH_W)
		t += DASH_ON + DASH_OFF
