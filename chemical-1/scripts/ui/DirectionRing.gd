# ============================================================
# scripts/ui/DirectionRing.gd
# 出牌方向环（§7）：桌沿椭圆虚线 + 两个箭头，逆时针时整环变橙。
#
# §3.8：环的语义是**桌面**（316..818 × 186..402，圆心 (567,294)）——
# 四条边各钉一个邻居（左让日志抽屉、右让 toast / 模式窄条、上贴席位卡带底、下让提示条），
# 中央的一手牌落在桌面下半；1~3 人局的对手坐在环外的左 / 上 / 右（Seats 的三面围坐）。
# 环本身仍是纯装饰：几何全部来自 Layout.ring_* / Layout.ring_point()。
#
# 为什么单独立一个模块：环是纯绘制（一个 Control + draw 信号），不参与交互、
# 不吃点击、不持有任何游戏状态 —— 方向的唯一真源仍是
# game_manager.direction_clockwise（方向反转牌会翻它），这里每次刷新只读一次。
#
# §3.6-b 起它会**流动**：相位角随 tick(delta) 推进，虚线整体旋转 + 头点拖一串渐隐光点，
# 顺时针往右走、逆时针往左走 —— 「往哪边走」不再只靠颜色和状态栏那行字。
# 相位只是个渲染量（不写快照、不进 state_hash），方向变了它是跟着 tick 的符号反过来。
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

# ---- 流动（§3.6-b；§3.7 降速）----
# 55°/s（一圈 6.5s）读起来像「加载中」的转圈，注意力被虚线本身吃掉；
# 26°/s（一圈 13.8s）只是缓慢地「推着走」，看一眼就知道方向、又不会一直牵着眼睛。
const RING_FLOW_DEG_PER_SEC := 26.0      # 相位角速度：一圈 ≈ 13.8s
const RING_DOT_COUNT := 10               # 沿环流动的光点数（含头点）
const RING_DOT_R := 3.5                  # 头点半径（尾迹按索引递减）
const RING_DOT_FADE := 0.72              # 尾巴每格亮度衰减系数
const RING_TAIL_STEP_DEG := 7.0          # 相邻光点的角度间隔（10 个点跨 63°）
const RING_ARROW_PULSE := 0.25           # 箭头亮度呼吸幅度（0.75 .. 1.0）
# 呼吸周期单独计时：以前是 sin(相位 × 2)，相位一降速呼吸就跟着从 3.3s 拖到 6.9s，
# 箭头会「僵」在那儿；现在它按自己的秒表走，与转速无关（§3.7）。
const RING_ARROW_PERIOD := 3.4           # 箭头亮度一轮呼吸的秒数
# ---- 方向反转过渡（出牌反馈 §E2）----
# 以前方向反转是「啪」一下整环换色 + 箭头瞬间掉头，读起来像闪了一下；
# 现在颜色与箭头用 420ms 交叉过渡，相位符号仍然立刻反号（信息优先，动画只是修辞）。
const RING_FLIP_MS := 420.0
const RING_FLIP_MIN := 0.12              # 翻转中段箭头最低亮度（0.12 ≈ 快看不见）

var _ui = null
var node: Control = null
var _clockwise: bool = true
var _phase: float = 0.0                  # 流动相位（度，始终 0..360；纯渲染量）
var _elapsed: float = 0.0                # 箭头呼吸的独立计时（秒，只增不回绕）
var _sig: String = ""                    # 上次画的方向（同向不重画）
var _inited: bool = false                # 是否已经画过一次（首帧不播「反转」过渡）
var _mix: float = 0.0                    # 环色混合：0 = 顺时针蓝，1 = 逆时针橙
var _flip_from: float = 0.0              # 本次过渡的起点混合值
var _flip_t: float = 1.0                 # 过渡进度 0..1（1 = 已收敛）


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
	# 树序：背景 → 牌桌框 → 方向环 → 席位卡 → 静态文字 / ContentLayer
	# 环必须在框之上（否则下半圈被框底色吃掉），又必须在 ContentLayer 之下
	# （日志抽屉 / 桌面小卡 / 手牌要能盖住压过来的一段桌沿）。
	# §3.8 起环 = 桌沿，席位卡坐在环外，两者不再相交；这条顺序仍要保留 ——
	# 换布局时「谁盖谁」不能反过来。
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
	var first: bool = not _inited
	var dir_changed: bool = _inited and cw != _clockwise
	_inited = true
	_clockwise = cw
	if first or not dir_changed:
		# 首次建环 / 只是教程让位后复出：直接落位，不播「反转」动画
		# （开局先翻一下会让人以为方向被谁改了）
		_mix = 0.0 if cw else 1.0
		_flip_from = _mix
		_flip_t = 1.0
	else:
		# 方向真反转：颜色与箭头渐变过去；相位符号仍立刻反号（信息优先）
		_flip_from = _mix
		_flip_t = 0.0
	node.queue_redraw()


# 逐帧推进（§3.6-b）：由 GameUI._process 在「游戏页可见 + 环可见」时调用。
# 相位符号跟着方向走 —— 顺时针加、逆时针减，与状态栏那一行字同源；
# 环隐藏（教程期占用同一块区域 / 非游戏页）时直接返回：不推进、不重画，零开销。
func tick(delta: float) -> void:
	if node == null or not is_instance_valid(node) or not node.visible:
		return
	var dir: float = 1.0 if _clockwise else -1.0
	_phase = fposmod(_phase + delta * RING_FLOW_DEG_PER_SEC * dir, 360.0)
	_elapsed = maxf(0.0, _elapsed + delta)
	# 反转过渡：只推进颜色 / 箭头亮度，不碰相位（相位跟着方向立即反号）
	if _flip_t < 1.0:
		_flip_t = minf(1.0, _flip_t + delta * 1000.0 / RING_FLIP_MS)
		_mix = lerpf(_flip_from, 0.0 if _clockwise else 1.0, _smoothstep(_flip_t))
	node.queue_redraw()


# 平滑起停（smoothstep）：线性插值在两端会有「顿一下」的观感
func _smoothstep(x: float) -> float:
	var t: float = clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# 测试用：当前相位（0..360）
func phase_deg() -> float:
	return _phase


# 箭头亮度呼吸（0.75 .. 1.0）：只跟 _elapsed 走，与相位 / 转速解耦
func arrow_pulse() -> float:
	return (1.0 - RING_ARROW_PULSE) \
		+ RING_ARROW_PULSE * sin(TAU * _elapsed / RING_ARROW_PERIOD)


# 测试用：把呼吸摆到指定秒数（不重画）
func set_elapsed_sec(sec: float) -> void:
	_elapsed = maxf(0.0, sec)


# 测试用：流动光点数（绘制里不随帧增删）
func dot_count() -> int:
	return RING_DOT_COUNT


# 光点头部角度 = 相位本身：逆时针时 tick 让 _phase 减小，光点自然跟着往回走。
# （旧写法 `head = _phase * dir` 把方向乘了两次 —— 逆时针时光点与虚线反向流动。）
func dot_head_deg() -> float:
	return _phase


# 尾迹第 k 个点的角度：落在「行进方向的反面」（顺时针往小角度退、逆时针往大角度退）
func dot_tail_deg(k: int) -> float:
	var dir: float = 1.0 if _clockwise else -1.0
	return _phase - dir * RING_TAIL_STEP_DEG * float(k)


# 测试用：把相位摆到指定角度（不重画，便于断言与截图）
func set_phase_deg(deg: float) -> void:
	_phase = fposmod(deg, 360.0)


# 状态栏那行字与环同源，绝不各写一份（改口径只改这里）
func status_text(gm) -> String:
	return "出牌方向 · 顺时针 →" if _direction_of(gm) else "出牌方向 · 逆时针 ←"


func status_color(gm) -> Color:
	return RING_COLOR_CW if _direction_of(gm) else RING_COLOR_CCW


# 测试用：环当前画的方向（refresh 之后与 game_manager 一致）
func is_clockwise() -> bool:
	return _clockwise


# 环当前颜色（0 = 顺时针蓝 → 1 = 逆时针橙；过渡中取中间值）。
# 状态栏那行字仍然用 status_color() 立刻换色 —— 信息优先，动画只是修辞。
func ring_color() -> Color:
	return RING_COLOR_CW.lerp(RING_COLOR_CCW, _mix)


# 测试用：颜色混合值（0 / 1 = 已落位，中间 = 正在过渡）
func mix() -> float:
	return _mix


func is_flipping() -> bool:
	return _flip_t < 1.0


func _direction_of(gm) -> bool:
	if gm == null:
		return true
	return bool(gm.get_direction_clockwise())


# -------- 绘制 --------
func _on_draw() -> void:
	if node == null or not is_instance_valid(node):
		return
	var col: Color = ring_color()
	var origin: Vector2 = node.position
	# 虚线整体按相位旋转 —— 相位一动，整圈虚线就在往前爬
	for span in LayoutScript.ring_dash_spans(RING_DASH_COUNT, 0.55, _phase):
		_draw_arc(origin, span.x, span.y, col)
	# 流动光点（§3.6-b）：头点在相位处，尾迹落在「行进方向的反面」，逐格变暗变小。
	# 有这一串点，「往哪边走」不用读状态栏那一行字。流向只由相位决定（相位自己带符号），
	# 这里绝不能再乘一次 dir，否则逆时针时光点会与虚线反向。
	for k in range(RING_DOT_COUNT):
		var deg: float = dot_tail_deg(k)
		var fade: float = pow(RING_DOT_FADE, float(k))
		var r: float = RING_DOT_R * (1.0 - 0.6 * float(k) / float(maxi(1, RING_DOT_COUNT - 1)))
		node.draw_circle(LayoutScript.ring_point(deg) - origin, r,
			Color(col.r, col.g, col.b, col.a * fade))
	# 箭头亮度呼吸（每 RING_ARROW_PERIOD = 3.4s 一轮）：让「方向」这一层的注意力略高于虚线。
	# 周期走自己的秒表，不跟相位绑 —— 相位降速后呼吸仍是 3.4s 一轮，箭头不会僵住。
	var pulse: float = arrow_pulse()
	# 反转中段箭头淡出再淡入（RING_FLIP_MIN）：视觉上读作「箭头掉了个头」
	var arrow_fade: float = 1.0 - (1.0 - RING_FLIP_MIN) * sin(PI * clampf(_flip_t, 0.0, 1.0))
	for deg in RING_ARROW_ANGLES:
		var tri: PackedVector2Array = LayoutScript.ring_arrow(float(deg), _clockwise)
		var local := PackedVector2Array()
		for v in tri:
			local.append(v - origin)
		node.draw_colored_polygon(local, Color(col.r, col.g, col.b, col.a * pulse * arrow_fade))


# 椭圆弧用折线近似（CanvasItem 只有圆形的 draw_arc）
func _draw_arc(origin: Vector2, deg0: float, deg1: float, col: Color) -> void:
	var steps: int = maxi(2, int(ceil((deg1 - deg0) / RING_ARC_STEP_DEG)))
	var prev: Vector2 = LayoutScript.ring_point(deg0) - origin
	for i in range(1, steps + 1):
		var deg: float = deg0 + (deg1 - deg0) * float(i) / float(steps)
		var cur: Vector2 = LayoutScript.ring_point(deg) - origin
		node.draw_line(prev, cur, col, RING_LINE_W, true)
		prev = cur
