# ============================================================
# scripts/ui/Seats.gd
# 席位卡（§2）：每个对手一张卡 —— 头像 / 名字 / 手牌数 / 一小摞牌背 /
# 状态徽章（冷却「冷」· 已过「过」· 接炸中「炸」）/ 当前行动者的绿描边。
#
# 为什么单独立一个模块：以前这些信息是 `TableArea._format_player_status()` 拼出来的
# 两行纯文字（「● 玩家 1 ←→ ● 人机 1(人机) → …」+「手牌: 人机 1: 8张 | …」），
# 玩家要把文字对到人身上才能看出「谁快没牌了」。现在信息落在卡上，文字链整块退休
# （InfoLabel 直接 visible = false，与 TitleLabel / DeckCountLabel 同样处理）。
#
# 三条铁律：
#   1) **只读**：数据源是 game_manager.get_players() 的 name / is_ai / get_hand_count()
#      + clan_bomb_cooling / has_passed / clan_bomb_owner —— 一个字段都不回写，
#      更不许进 state_hash / 快照（席位卡是纯表现层）。
#   2) **按内容签名复用**：签名 = 名字|手牌数|徽章|是否行动者。AI 每手都会走
#      _refresh_ui()，不去重的话每回合都要重建一堆节点（牌背 ×4 + 徽章 ×3）。
#   3) **几何只有一处真源**：卡位 Layout.seat_rects()（§3.7 的弧上等分：卡心沿一道
#      上凸弧等分、三档尺寸按人机数切换；§3.8 起 1~3 个人机改成三面围坐：左 / 上 / 右），
#      卡内 Layout.seat_metrics()。
#
# 玩家自己不出卡（手牌带 + 「我的手牌:」小标题已经是「我」的显示位）；
# 单机固定坐 0 号，联机取 net_session.my_seat（观战 = -1 → 全场都画）。
# ============================================================
extends RefCounted

const LayoutScript = preload("res://scripts/ui/Layout.gd")

const BADGE_MAX := 3                     # 徽章列最多三个（冷却 / 已过 / 接炸中）
# §3.6：符号 → 单字。emoji 是彩色位图字形（font_color 覆盖不了、跨平台会变形），
# 而「炸」比 ⚠ 直白（「接炸中」不是警告）；无底 → 不再是一块 20px 实心圆。
const BADGE_TEXTS := ["冷", "过", "炸"]
const BADGE_COLORS := [
	Color(0.902, 0.494, 0.133, 1.0),   # 冷：#E67E22（族炸冷却中）
	Color(0.498, 0.549, 0.553, 1.0),   # 过：#7F8C8D（本回合已过牌）
	Color(0.753, 0.224, 0.169, 1.0),   # 炸：#C0392B（接炸中的族炸主人）
]

var _ui = null
var node: Control = null                 # 席位层（GamePage 的直接子节点）
var cards: Array = []                    # 每张卡的根 Panel
var _seats: Array = []                   # 本次渲染的座位号（cards[i] ↔ _seats[i]）
var _sig: String = ""                    # 上次渲染的内容签名
var _around: bool = false                # 本次渲染是不是三面围坐（§3.8）


func _init(ui) -> void:
	_ui = ui


# 幂等：重复调用不重复建节点
func build() -> Control:
	if node != null and is_instance_valid(node):
		return node
	if _ui.game_page == null:
		return null
	var c := Control.new()
	c.name = "SeatLayer"
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.position = Vector2.ZERO
	c.size = Vector2(LayoutScript.CANVAS_W, LayoutScript.CANVAS_H)
	_ui.game_page.add_child(c)
	# 树序：牌桌框 / 方向环之后（§3.8 起环 = 桌沿 316..818 × 186..402，席位卡围坐在环外，
	# 两者几何上已不相交；这条顺序保留是为了换布局时「谁盖谁」不反过来），
	# ContentLayer 之前（日志抽屉 / 桌面小卡 / 手牌都在 ContentLayer 里，
	# 抽屉一展开要能盖住席位卡）。
	var idx: int = _ui.game_page.get_child_count() - 1
	var cl = _ui._layer(0)
	if cl != null and is_instance_valid(cl):
		idx = cl.get_index()
	_ui.game_page.move_child(c, clampi(idx, 0, _ui.game_page.get_child_count() - 1))
	node = c
	return c


# 每帧刷新：内容签名没变就一个节点都不碰
func refresh() -> void:
	if node == null or not is_instance_valid(node):
		return
	var gm = _ui.game_manager
	if gm == null or int(gm.get_player_count()) == 0:
		if not cards.is_empty() or _sig != "":
			_clear()
		return
	var seats: Array = _seat_indices(gm)
	# §3.8：1~7 个人机时三面围坐（8 人局满座 = 侧 4 张大卡 + 顶 3 张小卡）；
	# 教程文本占着右栏上部（620..1125 × 186..284）时右席没有落点，
	# 退回顶部弧 —— 口径与 DirectionRing 的「环让位」完全一致（同一块区域只留一个信息源）。
	# 排法本身进签名：教程文本出现 / 消失时要把卡搬到另一套位置上，否则内容没变就永远换不过去。
	var around: bool = _around_ok(seats.size())
	var sig: String = _signature(gm, seats) + ("|around" if around else "|arc")
	if sig == _sig and cards.size() == seats.size() and around == _around:
		return
	# 张数变了 / 换了排法才重建节点；张数没变只改文字 / 徽章 / 描边（AI 每手都会走这里）
	if cards.size() != seats.size() or around != _around:
		_clear()
		_around = around
		var rects: Array = LayoutScript.seat_rects(seats.size(), around)
		for i in range(seats.size()):
			cards.append(_build_card(rects[i]))
	_seats = seats
	_sig = sig
	for i in range(cards.size()):
		_paint_card(cards[i], _seats[i], gm)


# 三面围坐能不能用（§3.8）：1~7 个人机（= 最多 8 人局的满座），且教程文本不在场。
# 教程文本（Level0Overlay 的右栏上部 620..1125 × 186..284）与围坐的右席正面相撞，
# 而右席又无处可挪（右有画布边、下有牌库堆），所以教程期整体退回顶部弧位。
# 判据与 DirectionRing.refresh() 的 tutorial_busy 一致：visible 且有字。
func _around_ok(n: int) -> bool:
	if n <= 0 or n > LayoutScript.SEAT_AROUND_MAX:
		return false
	var tut = _ui.tutorial_label
	if tut == null or not is_instance_valid(tut):
		return true
	return not (tut.visible and String(tut.text) != "")


# 测试用：现在画了几张卡 / 第 i 张对应的座位号 / 本次用的是三面围坐还是顶部弧
func card_count() -> int:
	return cards.size()


func layout_around() -> bool:
	return _around

func seat_of(i: int) -> int:
	return int(_seats[i]) if i >= 0 and i < _seats.size() else -1


# 座位卡数量应当 = 玩家数 - 1（不含自己）
func expected_count(gm) -> int:
	return maxi(0, int(gm.get_player_count()) - 1) if gm != null else 0


# -------- 数据 --------

# 本地视角座位：联机读 net_session.my_seat（观战 -1）；单机取第一个非人机座位
func _local_seat(gm) -> int:
	if _ui.net_session != null:
		return int(_ui.net_session.my_seat)
	var players: Array = gm.get_players()
	for i in range(players.size()):
		if not players[i].is_ai:
			return i
	return -1


func _seat_indices(gm) -> Array:
	var me: int = _local_seat(gm)
	var out: Array = []
	var players: Array = gm.get_players()
	for i in range(players.size()):
		if i == me:
			continue
		out.append(i)
	return out


# 内容签名：名字 | 手牌数 | 徽章 | 是否行动者。任何一格变了才重画。
func _signature(gm, seats: Array) -> String:
	var cp: int = int(gm.get_current_player_index())
	var parts: Array = []
	var players: Array = gm.get_players()
	for seat in seats:
		var p = players[seat]
		var badges: Array = _badge_indices(gm, seat)
		parts.append("%d:%s|%d|%s|%s" % [int(seat), p.player_name,
			int(p.get_hand_count()), str(badges), "1" if int(seat) == cp else "0"])
	return ";".join(parts)


# 该座位该亮的徽章（下标对应 BADGE_* 三个常量）
func _badge_indices(gm, seat: int) -> Array:
	var out: Array = []
	var p = gm.get_players()[seat]
	if bool(p.clan_bomb_cooling):
		out.append(0)
	if bool(p.has_passed):
		out.append(1)
	# 接炸中只标「族炸的主人」——链激活时所有座位都在等，全标反而没有信息量
	if bool(gm.is_clan_bomb_chain_active()) and int(gm.clan_bomb_owner) == seat:
		out.append(2)
	return out


# -------- 建卡 --------
# 注意顺序：`Control` 只长不缩 —— size 必须在 `add_child()` **之后**设。
# 建节点时还是「默认字号」，最小尺寸按默认字体算（约 16×23）；先设 size 再挂树，
# 就会被那个临时最小尺寸撑住不放（手牌数压到牌背堆、小卡徽章探出卡右边 2px）。
func _build_card(r: Rect2) -> Panel:
	var card := Panel.new()
	card.name = "SeatCard"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", _ui._panel_style_template("seat_card"))
	card.position = r.position
	card.size = r.size
	# §3.7 起卡不再旋转（弧靠「高度差」表达，见 Layout.seat_rects()）：
	# 不做 pivot_offset / rotation_degrees，子节点直接用「未变换」的局部坐标摆。
	node.add_child(card)
	var m: Dictionary = LayoutScript.seat_metrics(r)

	# 头像：圆底 + 「AI」（尺寸随卡缩放，圆角 = 半径）
	var av: Vector2 = m["avatar_center"]
	var ar: float = m["avatar_r"]
	var avatar := Panel.new()
	avatar.name = "SeatAvatar"
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar.add_theme_stylebox_override("panel", _avatar_style(ar, false))
	card.add_child(avatar)
	avatar.position = av - Vector2(ar, ar) - card.position
	avatar.size = Vector2(ar, ar) * 2.0
	var av_lbl := Label.new()
	av_lbl.name = "SeatAvatarLabel"
	av_lbl.text = "AI"
	av_lbl.add_theme_font_size_override("font_size", int(m["avatar_font"]))
	av_lbl.add_theme_color_override("font_color", Color(0.29, 0.38, 0.48, 1.0))
	av_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	av_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	av_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar.add_child(av_lbl)
	av_lbl.position = Vector2.ZERO
	av_lbl.size = avatar.size

	# 名字 / 手牌数
	var name_lbl := Label.new()
	name_lbl.name = "SeatName"
	name_lbl.add_theme_font_size_override("font_size", int(m["name_font"]))
	name_lbl.add_theme_color_override("font_color", Color(0.13, 0.17, 0.22, 1.0))
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(name_lbl)
	var name_rect: Rect2 = m["name_rect"]
	name_lbl.position = name_rect.position - card.position
	name_lbl.size = name_rect.size

	var cnt := Label.new()
	cnt.name = "SeatCount"
	cnt.add_theme_font_size_override("font_size", int(m["count_font"]))
	cnt.add_theme_color_override("font_color", Color(0.42, 0.45, 0.50, 1.0))   # #6B7280
	cnt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(cnt)
	var cnt_rect: Rect2 = m["count_rect"]
	cnt.position = cnt_rect.position - card.position
	cnt.size = cnt_rect.size

	# 一小摞牌背（4 张，按 step 错开）—— 5~7 人的小卡上不画（见 Layout.SEAT_PILE_VISIBLE_MIN_SCALE）
	if bool(m["pile_visible"]):
		var pile_card: Vector2 = m["pile_card"]
		var pile_origin: Vector2 = m["pile_origin"] - card.position
		for k in range(LayoutScript.SEAT_PILE_COUNT):
			var back := Panel.new()
			back.name = "SeatBack%d" % k
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			back.add_theme_stylebox_override("panel", _ui._panel_style_template("seat_card_back"))
			back.position = pile_origin + Vector2(float(m["pile_step"]) * float(k), 0.0)
			back.size = pile_card
			card.add_child(back)

	# 徽章列（最多三个，默认隐藏，刷新时按状态亮）—— §3.6：单个 Label，没有圆底
	var bs: float = m["badge_size"]
	for k in range(BADGE_MAX):
		var badge := Label.new()
		badge.name = "SeatBadge%d" % k
		badge.text = BADGE_TEXTS[k]
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_font_size_override("font_size", int(m["badge_font"]))
		badge.add_theme_color_override("font_color", BADGE_COLORS[k])
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.position = Vector2(float(m["badge_x"]), float(m["badge_y0"])
			+ float(m["badge_step"]) * float(k)) - card.position
		badge.visible = false
		card.add_child(badge)
		badge.size = Vector2(bs, bs)

	# 「轮到它」小实心圆（右下角）
	var dot_r: float = m["dot_r"]
	var dot: Vector2 = m["dot_center"] - card.position
	var dot_node := Panel.new()
	dot_node.name = "SeatActiveDot"
	dot_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot_node.add_theme_stylebox_override("panel", _round_style("seat_active_dot", dot_r))
	dot_node.visible = false
	card.add_child(dot_node)
	dot_node.position = dot - Vector2(dot_r, dot_r)
	dot_node.size = Vector2(dot_r, dot_r) * 2.0
	return card


# 圆形 StyleBox（半径 = 像素半径；圆角在样式里是 int，按尺寸现算一份新实例）
func _avatar_style(r: float, active: bool) -> StyleBoxFlat:
	var sb: StyleBoxFlat = _ui._make_panel_style("seat_avatar_active" if active else "seat_avatar")
	sb.set_corner_radius_all(int(round(r)))
	return sb


func _round_style(kind: String, r: float) -> StyleBoxFlat:
	var sb: StyleBoxFlat = _ui._make_panel_style(kind)
	sb.set_corner_radius_all(int(round(r)))
	return sb


# -------- 刷内容（复用现成节点，不重建）--------

func _paint_card(card: Panel, seat: int, gm) -> void:
	if card == null or not is_instance_valid(card):
		return
	var players: Array = gm.get_players()
	if seat < 0 or seat >= players.size():
		return
	var p = players[seat]
	var active: bool = seat == int(gm.get_current_player_index())
	# 当前行动者：卡描边 2px 绿 + 头像绿圈 + 右下小圆点
	card.add_theme_stylebox_override("panel",
		_ui._panel_style_template("seat_card_active" if active else "seat_card"))
	var name_lbl = card.get_node_or_null("SeatName")
	if name_lbl != null:
		name_lbl.text = String(p.player_name)
	var cnt = card.get_node_or_null("SeatCount")
	if cnt != null:
		cnt.text = "手牌 %d" % int(p.get_hand_count())
	var avatar = card.get_node_or_null("SeatAvatar")
	if avatar != null:
		avatar.add_theme_stylebox_override("panel",
			_avatar_style(avatar.size.x * 0.5, active))
	var lit: Array = _badge_indices(gm, seat)
	for k in range(BADGE_MAX):
		var badge = card.get_node_or_null("SeatBadge%d" % k)
		if badge != null:
			badge.visible = lit.has(k)
	var dot = card.get_node_or_null("SeatActiveDot")
	if dot != null:
		dot.visible = active


func _clear() -> void:
	for card in cards:
		if is_instance_valid(card) and not card.is_queued_for_deletion():
			card.queue_free()
	cards.clear()
	_seats.clear()
	_sig = ""
	_around = false


