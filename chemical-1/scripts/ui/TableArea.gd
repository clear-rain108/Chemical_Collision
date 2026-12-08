# ============================================================
# scripts/ui/TableArea.gd
# 顶部状态栏（三行：回合·阶段 / 牌权 / 出牌方向）+ 桌面底板（§1：内层虚线框 / 周期表网格 /
# 中央内容：出牌槽 + 副标题 + 牌库堆 + 弃牌 chip）+ 桌面迷你卡槽。
# 状态（status_bar_label / table_sub_label / table_card_buttons / _table_sig）留在 root ——
# _refresh_ui 编排与 _update_info_label 都要读。
#
# 由 tools/move_funcs.gd 从 scripts/GameUI.gd 机械搬运（Slice 3，纯搬运）。
# M1 起「牌桌框」也归这里（_build_table_decor / _update_table_decor），
# §1 起它升级成铺满牌桌带的「桌面底板」。
# 约定：状态与常量留在 root，模块只经 _ui 读写；不缓存判定结果、不复制字段。
# ============================================================
extends RefCounted

# 几何唯一真源（无依赖，preload 不成环）
const LAYOUT = preload("res://scripts/ui/Layout.gd")
const TableInnerScript = preload("res://scripts/ui/TableInner.gd")
# 气态判定读 CardData 的 FORM_GAS 常量，不在这里另抄一份「气体」字符串
const CardDataScript = preload("res://scripts/CardData.gd")

# ---- 气态单质升空（出牌反馈 §E3）----
# 110px ≈ 一格小卡高：够看清「它往上飘走了」，又不至于飘进席位卡带里。
const GAS_RISE_PX := 110.0
const GAS_RISE_MS := 700
# 多张气态牌同帧离场时左右交替偏 10px，读起来是「散开」而不是整排平移。
const GAS_DRIFT_PX := 10.0

var _ui = null
var board = null          # TableInner：底板内层虚线框 + 周期表网格（纯绘制）


func _init(ui) -> void:
	_ui = ui


# -------- 搬运自 scripts/GameUI.gd 第 3185-3214 行 --------
# ============================================================
# 八之二·五、桌面底板（§1）：整张桌子 + 内层虚线框 + 周期表网格 + 牌库堆
# ============================================================
# 为什么要把底板插在 GamePage 的第 1 个位置（GameBackground 之后）：
#   底板是「桌面」，必须压在所有静态文字（InfoLabel / TableSubLabel / TutorialLabel）
#   与运行时小卡（ContentLayer）之下 —— 挂在 ContentLayer 里就会盖住教程文本，
#   挂在 GamePage 末尾会盖住状态栏。所以按树序插到背景之后、其余静态节点之前。
# mouse_filter = IGNORE：它只是一块底色，绝不能吃手牌 / 按钮的点击。
# 内层虚线框 / 网格是它的子节点（TableInner），几何同样出自 Layout。
func _build_table_decor() -> void:
	if _ui.game_page == null or not is_instance_valid(_ui.game_page):
		return
	if _ui.table_frame != null and is_instance_valid(_ui.table_frame):
		return
	var frame_rect: Rect2 = LAYOUT.table_frame()
	var frame := Panel.new()
	frame.name = "TableFrame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", _ui._make_panel_style("table_frame"))
	frame.position = frame_rect.position
	frame.size = frame_rect.size
	_ui.game_page.add_child(frame)
	# 背景之后、任何静态文字之前（GameBackground 是 index 0）
	_ui.game_page.move_child(frame, mini(1, _ui.game_page.get_child_count() - 1))
	_ui.table_frame = frame

	# 内层虚线框 + 周期表网格（§1）：底板的子节点，坐标相对底板左上角
	if board == null:
		board = TableInnerScript.new(_ui)
	board.build(frame)

	# §3.2 副标题：小卡行下面一行 10 号字（§3.7 起牌型名也在这一行最前）。
	# 原来三条信息（牌型 / 谁打出 / 几张）全挤在一行 13 号字里，越长越难扫。
	var sub_rect: Rect2 = LAYOUT.table_sub_rect()
	var sub := Label.new()
	sub.name = "TableSubLabel"
	sub.text = ""
	sub.add_theme_font_size_override("font_size", 10)
	sub.add_theme_color_override("font_color", _ui.TABLE_SUB_COLOR)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# 长句（化学式 + 免疫 + 投票认定 + 接炸中）宁可省略号，也不许折行顶到提示条
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub.clip_text = true
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub.position = sub_rect.position
	sub.size = sub_rect.size
	_ui._layer(0).add_child(sub)
	_ui.table_sub_label = sub

	# 牌库堆（§3.3）：三张错位的卡背叠成一摞 + 正下方「牌库 N」小标题。
	# 为什么从「一张卡背 + 数字压在中间」改成三叠：单张卡的观感像一个按钮，
	# 而牌库是有厚度的一摞；数字挪到卡背下面还能写成「牌库 12」——
	# 44 宽的卡背压 16 号白字，四位数就撑破了。
	var pile_rect: Rect2 = LAYOUT.deck_pile_rect()
	var pile := Panel.new()
	pile.name = "DeckPile"
	pile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pile.add_theme_stylebox_override("panel", _ui._make_panel_style("deck_pile_stack"))
	pile.tooltip_text = "牌库剩余张数"
	pile.position = pile_rect.position - frame_rect.position
	pile.size = pile_rect.size
	frame.add_child(pile)
	_ui.deck_pile = pile

	# 三张卡背按「最后面 → 最前面」的顺序 add_child：后加的画在上面，错位才看得出是几层
	for i in range(LAYOUT.TABLE_PILE_DEPTH):
		var layer_rect: Rect2 = LAYOUT.deck_pile_layer_rect(i)
		var back := Panel.new()
		back.name = "DeckPileBack%d" % i
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_theme_stylebox_override("panel", _ui._make_panel_style("deck_pile"))
		# 后两张压暗一档：三张同色同亮会糊成一整块，看不出厚度
		if i < LAYOUT.TABLE_PILE_DEPTH - 1:
			back.modulate = Color(1, 1, 1, 0.82)
		back.position = layer_rect.position - pile_rect.position
		back.size = layer_rect.size
		pile.add_child(back)

	# 「牌库 N」小标题：牌堆正下方一行 10 号字，与弃牌 chip / 本行右侧同列（右沿 870）。
	# 它是底板的子节点（和 chip 一样），不挂在牌堆里 —— 位置在牌堆外包框之外。
	var pile_text_rect: Rect2 = LAYOUT.deck_pile_text_rect()
	var cnt := Label.new()
	cnt.name = "DeckPileLabel"
	cnt.text = "牌库 —"
	cnt.add_theme_font_size_override("font_size", 10)
	cnt.add_theme_color_override("font_color", _ui.TABLE_SUB_COLOR)
	cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cnt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cnt.position = pile_text_rect.position - frame_rect.position
	cnt.size = pile_text_rect.size
	frame.add_child(cnt)
	# 尺寸必须在入树之后**再设一次**：Label 的最小高在字体解析出来之前是 23（默认 16 号字），
	# set_size 会被它钳住，而 Control 只长不缩 —— 先入树让 10 号字的主题生效，再设一次才落得下 16。
	cnt.position = pile_text_rect.position - frame_rect.position
	cnt.size = pile_text_rect.size
	_ui.deck_pile_label = cnt

	# §3.2 弃牌计数 chip：牌库堆正下方一行，只写张数、不画牌面 ——
	# 它统计的是「本局一共弃了几张」，属于展示数据，不算规则状态（不进 state_hash）。
	var chip_rect: Rect2 = LAYOUT.table_chip_rect()
	var chip := Panel.new()
	chip.name = "DiscardChip"
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", _ui._make_panel_style("discard_chip"))
	chip.tooltip_text = "本局累计弃牌张数"
	chip.position = chip_rect.position - frame_rect.position
	chip.size = chip_rect.size
	frame.add_child(chip)
	_ui.discard_chip = chip

	var chip_lbl := Label.new()
	chip_lbl.name = "DiscardChipLabel"
	chip_lbl.text = "弃牌 0"
	chip_lbl.add_theme_font_size_override("font_size", 10)
	chip_lbl.add_theme_color_override("font_color", _ui.TABLE_SUB_COLOR)
	chip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_lbl.position = Vector2.ZERO
	chip_lbl.size = chip_rect.size
	chip.add_child(chip_lbl)
	_ui.discard_chip_label = chip_lbl


# 每帧刷新只改两个数字：牌库堆 / 弃牌 chip —— 都是常驻节点，不参与重建
func _update_table_decor() -> void:
	if _ui.deck_pile_label == null or not is_instance_valid(_ui.deck_pile_label):
		return
	var n: int = 0
	var db = _ui.game_manager.get_database() if _ui.game_manager != null else null
	if db != null:
		n = int(db.get_remaining_count())
	_ui.deck_pile_label.text = "牌库 %d" % n
	# 牌库抽空：整叠压暗一档 + 文案归零，避免「0 张还在抽」的错觉
	if _ui.deck_pile != null and is_instance_valid(_ui.deck_pile):
		_ui.deck_pile.modulate = Color(1, 1, 1, 1) if n > 0 else Color(1, 1, 1, 0.45)
	if _ui.deck_pile_label != null and is_instance_valid(_ui.deck_pile_label):
		_ui.deck_pile_label.modulate = Color(1, 1, 1, 1) if n > 0 else Color(1, 1, 1, 0.45)
	# §3.2 弃牌 chip：0 张时压暗（开局整块白 chip 会跟牌库堆抢注意力）
	if _ui.discard_chip_label != null and is_instance_valid(_ui.discard_chip_label):
		var dc: int = int(_ui.game_manager.get_discard_count()) if _ui.game_manager != null else 0
		_ui.discard_chip_label.text = "弃牌 %d" % dc
		if _ui.discard_chip != null and is_instance_valid(_ui.discard_chip):
			_ui.discard_chip.modulate = Color(1, 1, 1, 1) if dc > 0 else Color(1, 1, 1, 0.6)


# ============================================================
# 八之二、顶部状态栏（三行：回合·阶段 / 牌权 / 出牌方向）
# ============================================================
# §9 去重：旧状态栏是一条 16 号字长句「▶ 玩家1 手牌 8/16 ｜ 牌库 150 ｜ 桌面: 空」，
# 这三样在画面上都另有显示位（手牌小标题带张数 / 牌库堆卡背写数字 / 桌面大标题），
# 抄在状态栏里只是重复占地方，还会随牌局变长把按钮挤走。现在只留不重复且必须
# 随时看到的三件事，几何全部来自 Layout.status_*（三块互不交叠、都在按钮簇左侧）。
# 字号比目标稿放大一档（15/13/13）：我们的状态栏是 60px 高，目标稿只有 44px。
func _build_status_bar() -> void:
	if not _ui.game_page or _ui.status_bar_label != null:
		return
	# 深蓝灰背景条（60px，覆盖顶部）
	var bar = ColorRect.new()
	bar.name = "StatusBar"
	bar.color = Color(0.173, 0.243, 0.314, 1.0)   # #2C3E50
	bar.position = Vector2(0, 0)
	bar.size = Vector2(1152, 60)
	_ui._layer(0).add_child(bar)

	# 第一行：第 N 回合 · 出牌阶段（+ 非标准局模式名）
	var lbl = Label.new()
	lbl.name = "StatusTurnLabel"
	lbl.position = LAYOUT.status_turn_rect().position
	lbl.size = LAYOUT.status_turn_rect().size
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ui._layer(0).add_child(lbl)
	_ui.status_bar_label = lbl

	# 第二行左：牌权（当前行动者 + 人机 / 冷却❄ / 已过⏸ 徽标）
	var owner = Label.new()
	owner.name = "StatusOwnerLabel"
	owner.position = LAYOUT.status_owner_rect().position
	owner.size = LAYOUT.status_owner_rect().size
	owner.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	owner.add_theme_font_size_override("font_size", 13)
	owner.add_theme_color_override("font_color", Color(0.72, 0.78, 0.85, 1.0))   # #B8C6D6
	owner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ui._layer(0).add_child(owner)
	_ui.status_owner_label = owner

	# 第二行中：出牌方向（与方向环同源，逆时针时一起变橙）
	var dir_lbl = Label.new()
	dir_lbl.name = "StatusDirLabel"
	dir_lbl.position = LAYOUT.status_dir_rect().position
	dir_lbl.size = LAYOUT.status_dir_rect().size
	dir_lbl.add_theme_font_size_override("font_size", 13)
	dir_lbl.add_theme_color_override("font_color", Color(0.79, 0.84, 0.90, 1.0))  # #C9D6E6
	dir_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ui._layer(0).add_child(dir_lbl)
	_ui.status_dir_label = dir_lbl

	# 状态栏已整合信息，隐藏被遮挡/冗余的旧标签
	var title = _ui.game_page.get_node_or_null("TitleLabel")
	if title: title.visible = false
	var deck = _ui.game_page.get_node_or_null("DeckCountLabel")
	if deck: deck.visible = false
	# §2：玩家链 / 人机手牌改成席位卡（Seats.gd）—— 这块文字整块退休，InfoLabel 从此不上屏。
	# 节点仍留着（_update_info_label 照常写文本，verify_game_mode 读它做纯数据断言），
	# 只是不可见：卡上已有名字 / 手牌数 / 徽章，文字链再抄一遍就是重复。
	# 已知取舍：这条 Label 里原本还挂着「【特殊模式】摘要 / 【补充规则】」两行 ——
	# §11 已把它们安置到右栏窄条（_build_mode_strip / _update_mode_strip），
	# InfoLabel 从此只作为纯数据源保留（长文案照写，verify_game_mode 在读）。
	var info = _ui.game_page.get_node_or_null("InfoLabel")
	if info: info.visible = false
	# 下方标签的纵向坐标已直接写在 Main.tscn 中（不再运行时下移，避免与桌面牌重叠）
	_build_mode_strip()


# -------- §11：模式 / 补充规则窄条（InfoLabel 退休后那两行的落点）--------
# InfoLabel 从 §2 起整块隐藏，它最后两行（【特殊模式】差异摘要 / 【补充规则】四项）
# 就此没了落点：状态栏只给模式名（D24），四条规则开关开了也看不见。右栏 824..1136
# 在警告 toast（62..178）与牌桌框（顶 290）之间正好空着，用 52 高常驻一条
# （12 号字三行：模式摘要最多折两行 + 规则一行；几何见 Layout.mode_strip_rect）。
#
# 三条约束：
#   1) 标准局 + 四条规则全关 → visible = false（标准局一个字都不多，D24 口径）；
#   2) 教程局一律隐藏 —— 教程文本带 620..1125 × 186..284 与窄条横向重叠，而
#      TutorialLabel 的可见条件正是 tutorial_level > 0 / level0_phase >= 3，
#      这里用同一条件，两者永不同屏（Layout.band_violations 的前提）；
#   3) 文案用短名（「有机物·顺序·互化·元素限制+N」，点号分隔省字符）：312px 只
#      放得下 24 个 12 号汉字，全名会被省略号吃掉后半句。InfoLabel 里的长文案保持原样
#      （verify_game_mode 读它做数据断言），这里只是另一份更短的表述。
func _build_mode_strip() -> void:
	if _ui.game_page == null or not is_instance_valid(_ui.game_page):
		return
	if _ui.mode_strip_panel != null and is_instance_valid(_ui.mode_strip_panel):
		return
	var r: Rect2 = LAYOUT.mode_strip_rect()
	var panel := Panel.new()
	panel.name = "ModeStripPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _ui._make_panel_style("mode_strip"))
	panel.position = r.position
	panel.size = r.size
	panel.visible = false
	# 与牌桌框同在 ContentLayer，靠树序压在静态节点之上；不吃点击
	_ui._layer(0).add_child(panel)
	_ui.mode_strip_panel = panel

	var lbl := Label.new()
	lbl.name = "ModeStripLabel"
	lbl.position = Vector2(LAYOUT.MODE_STRIP_PAD, 0.0)
	lbl.size = Vector2(r.size.x - LAYOUT.MODE_STRIP_PAD * 2.0, r.size.y)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.32, 0.36, 0.42, 1.0))   # #525C6B
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.max_lines_visible = LAYOUT.MODE_STRIP_MAX_LINES
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)
	_ui.mode_strip_label = lbl


# -------- 搬运自 scripts/GameUI.gd 第 3216-3243 行（M5 改写成三行）--------
func _update_status_bar() -> void:
	_update_mode_strip()
	if not _ui.status_bar_label or not _ui.game_manager:
		return
	var cp = _ui.game_manager.get_current_player()
	if cp == null:
		_ui.status_bar_label.text = "等待游戏初始化..."
		if _ui.status_owner_label: _ui.status_owner_label.text = ""
		if _ui.status_dir_label: _ui.status_dir_label.text = ""
		return
	var ai_tag = "(人机)" if cp.is_ai else ""
	var cooling = "❄" if cp.clan_bomb_cooling else ""
	var pass_tag = "⏸" if cp.has_passed else ""
	# D24：非标准局在第一行末尾挂模式名 —— 玩家得随时看到「族炸为什么不用冷却了」。
	# 为什么挂第一行而不是别处：模式是全局属性，和回合/阶段同一层级；
	# 牌权 / 方向是「谁的回合」，混在一起反而更难扫读。
	var mode_txt := ""
	if not _ui.game_manager.is_standard_game_mode():
		mode_txt = "  ｜  模式 %s" % _ui.game_manager.get_game_mode_name()
	_ui.status_bar_label.text = "第 %d 回合 · %s%s" % [
		int(_ui.game_manager.turn_count) + 1, _phase_text(), mode_txt]
	if _ui.status_owner_label:
		_ui.status_owner_label.text = "牌权：%s%s%s%s" % [cp.player_name, ai_tag, cooling, pass_tag]
	if _ui.status_dir_label:
		_ui.status_dir_label.text = _ui.ui_ring.status_text(_ui.game_manager)
		_ui.status_dir_label.add_theme_color_override("font_color",
			_ui.ui_ring.status_color(_ui.game_manager))


# 窄条内容：模式摘要 + 补充规则（\n 分隔；52 高最多三行，模式摘要「名字：差异1 · 差异2」
# 自己会折成两行，规则行跟在后面）。
# 与 _format_player_status() 的关系：那边是 InfoLabel 的完整文案（长名 + 元素清单，
# 测试在读），这里只求「一眼知道这局改了什么」，所以名字取短、元素限制只给 +N。
func _update_mode_strip() -> void:
	if _ui.mode_strip_panel == null or not is_instance_valid(_ui.mode_strip_panel):
		return
	var gm = _ui.game_manager
	if gm == null:
		_ui.mode_strip_panel.visible = false
		return
	# 教程局：与 TutorialLabel 同口径（教程文本带与窄条横向重叠，必须互斥）
	if gm.tutorial_level > 0 or gm.tutorial_level0_phase >= 3:
		_ui.mode_strip_panel.visible = false
		return
	var parts: Array = []
	if not gm.is_standard_game_mode():
		var diff: String = gm.get_game_mode_summary()
		parts.append("【特殊模式】%s" % (diff if diff != "" else gm.get_game_mode_name()))
	var rules: Array = []
	if gm.get_organic_rules_enabled(): rules.append("有机物")
	if gm.get_sequence_rules_enabled(): rules.append("顺序")
	if gm.get_halogen_exchange_allowed(): rules.append("互化")
	if gm.get_element_limit_enabled():
		var extras: Array = gm.get_allowed_extra_elements()
		rules.append("元素限制" if extras.is_empty() else "元素限制+%d" % extras.size())
	if not rules.is_empty():
		parts.append("【补充规则】" + "·".join(rules))
	_ui.mode_strip_panel.visible = not parts.is_empty()
	if _ui.mode_strip_label != null and is_instance_valid(_ui.mode_strip_label):
		_ui.mode_strip_label.text = "\n".join(parts)



# 阶段：弃牌（手牌达上限时点）单独说，其余都是出牌阶段。
# 不读 game_manager 的内部状态机 —— UI 只在 step_mode 上看得懂「这一手在干什么」。
func _phase_text() -> String:
	return "弃牌阶段" if int(_ui.step_mode) == 3 else "出牌阶段"



# -------- 搬运自 scripts/GameUI.gd 第 3245-3297 行 --------
func _format_player_status() -> String:
	if _ui.game_manager == null or _ui.game_manager.get_player_count() == 0:
		return "等待游戏初始化..."
	var n: int = int(_ui.game_manager.get_player_count())
	var cp_idx = _ui.game_manager.get_current_player_index()
	# 名字链：每 PLAYER_STATUS_PER_LINE 人一行（3~4 人仍是 1 行，6~8 人才换行）
	var chain_lines: Array = []
	var row: Array = []
	for i in range(n):
		var p = _ui.game_manager.get_players()[i]
		var is_current = (i == cp_idx)
		var ai_tag = "(人机)" if p.is_ai else ""
		var cooling = "❄" if p.clan_bomb_cooling else ""
		var pass_tag = "⏸" if p.has_passed else ""
		var highlight = " ◄" if is_current else ""
		row.append("%s %s%s%s%s" % [p.player_name, ai_tag, cooling, pass_tag, highlight])
		if row.size() >= _ui.PLAYER_STATUS_PER_LINE or i == n - 1:
			chain_lines.append("● " + " → ● ".join(row))
			row = []
	if chain_lines.is_empty():
		return "等待游戏初始化..."
	var lines: Array = chain_lines
	# AI 手牌：自己的手牌数已在顶部状态栏显示，这里只列 AI 的，避免信息重复
	var counts: Array = []
	for i in range(n):
		var pl = _ui.game_manager.get_players()[i]
		if not pl.is_ai:
			continue
		counts.append("%s: %d张" % [pl.player_name, pl.get_hand_count()])
	var ci := 0
	while ci < counts.size():
		var seg: Array = counts.slice(ci, mini(ci + _ui.PLAYER_STATUS_PER_LINE, counts.size()))
		lines.append(("手牌: " if ci == 0 else "　　　") + " | ".join(seg))
		ci += _ui.PLAYER_STATUS_PER_LINE
	# 补充规则 / 方向：只在还留得下行数时追加（8 座位时这两行会被挤掉）
	# D24：特殊模式优先于补充规则抢行 —— 不知道自己在骷髅局里比不知道
	# 「有机物胜利开着」更容易打出争议牌。标准局这一行不存在（零噪音）。
	if not _ui.game_manager.is_standard_game_mode() and lines.size() < _ui.INFO_LABEL_MAX_LINES - 1:
		var mode_diff: String = _ui.game_manager.get_game_mode_summary()
		lines.append("【特殊模式】%s" % (mode_diff if mode_diff != "" else _ui.game_manager.get_game_mode_name()))
	var has_rules: bool = _ui.game_manager.get_organic_rules_enabled() \
		or _ui.game_manager.get_sequence_rules_enabled() \
		or _ui.game_manager.get_halogen_exchange_allowed() \
		or _ui.game_manager.get_element_limit_enabled()
	if has_rules and lines.size() < _ui.INFO_LABEL_MAX_LINES - 1:
		var rules_list: Array = []
		if _ui.game_manager.get_organic_rules_enabled(): rules_list.append("有机物胜利")
		if _ui.game_manager.get_sequence_rules_enabled(): rules_list.append("顺序牌型")
		if _ui.game_manager.get_halogen_exchange_allowed(): rules_list.append("允许卤族互化")
		if _ui.game_manager.get_element_limit_enabled():
			var extras: Array = _ui.game_manager.get_allowed_extra_elements()
			var extra_txt := "无额外元素" if extras.is_empty() else "/".join(extras)
			rules_list.append("元素限制（前20号 + %s）" % extra_txt)
		lines.append("【补充规则】" + " + ".join(rules_list))
	if lines.size() < _ui.INFO_LABEL_MAX_LINES and not _ui.game_manager.get_direction_clockwise():
		lines.append("方向: ← 逆时针")
	return "\n".join(lines)



# -------- 搬运自 scripts/GameUI.gd 第 3301-3415 行 --------
# §3.7：18 号牌型大字已删除，牌型名并入副标题首位（本函数名保留 —— GameUI 门面
# 与多份测试都在调 _update_table_label()，改名的收益为零）。
func _update_table_label() -> void:
	if not _ui.table_sub_label or not _ui.game_manager: return

	if _ui.game_manager.get_table_player_index() >= 0:
		var p = _ui.game_manager.get_players()[_ui.game_manager.get_table_player_index()]
		var cards = _ui.game_manager.get_table_cards()
		# 同 _update_status_bar：桌面牌型一律取 table_pattern（打出时的真相）
		var pat = _ui.game_manager.get_table_pattern()
		if pat < 0:
			pat = _ui.CardPatternsScript.detect_pattern(cards)
		var pn = _ui.CardPatternsScript.get_pattern_name(pat)
		var en = _ui.CardPatternsScript.get_element_display(cards)

		# 副标题（10 号）：牌型名 · 谁打出 · 几张 · 元素串 / 化学式 · 各种标记
		# 牌型名排第一 —— 它是「这一手是什么」，只是不再单独占一行大字。
		var sub: Array = []
		sub.append(pn)
		sub.append("%s 打出" % p.player_name)
		sub.append("%d 张" % cards.size())
		if en != "": sub.append(en)
		if pat == _ui.CardPatternsScript.CardPattern.COMPOUND:
			var table_cv = _ui.game_manager.get_table_custom_valences()
			var fi = _ui.CompoundSolverScript.get_compound_formula(cards, table_cv)
			if not fi.is_empty():
				var formula = fi.get("formula", "")
				if formula != "":
					var comp_name = _ui.CompoundSolverScript.get_compound_name(cards, table_cv)
					sub.append(formula if comp_name == "" else "%s（%s）" % [formula, comp_name])
		if _ui.game_manager.is_compound_immune(): sub.append("免疫")
		# D22：这一手的合法性来自「其他玩家投票认定」，不是引擎配平 ——
		# 必须写在桌面上，否则后来的人（含观战 / 重连）会以为是引擎算出来的。
		if _ui.game_manager.is_compound_legalized(cards) \
				and pat == _ui.CardPatternsScript.CardPattern.COMPOUND: sub.append("（投票认定）")
		if _ui.game_manager.is_clan_bomb_chain_active(): sub.append("⚠接炸中")
		_set_table_sub_text(" · ".join(sub), pat)

		# 为桌面迷你卡牌计算每个元素的化合价
		var card_valences: Dictionary = {}
		if pat == _ui.CardPatternsScript.CardPattern.ELEMENT:
			for i in range(cards.size()):
				card_valences[i] = 0
		elif pat == _ui.CardPatternsScript.CardPattern.COMPOUND:
			var fi2 = _ui.CompoundSolverScript.get_compound_formula(cards, _ui.game_manager.get_table_custom_valences())
			if not fi2.is_empty():
				# 按化学式的标准顺序（正电性在前，负电性在后，同内按电负性递增）重排卡牌
				# 这样桌面小卡牌的物理顺序与化学式字符串一致
				var pos_list2: Array = fi2.get("pos_list", [])
				var neg_list2: Array = fi2.get("neg_list", [])
				var ordered_cards: Array = []
				for e in pos_list2:
					for _ei in range(e.count):
						for c in cards:
							if c.symbol == e.symbol and c not in ordered_cards:
								ordered_cards.append(c)
								break
				for e in neg_list2:
					for _ei in range(e.count):
						for c in cards:
							if c.symbol == e.symbol and c not in ordered_cards:
								ordered_cards.append(c)
								break
				if ordered_cards.size() == cards.size():
					cards = ordered_cards
				# 计算每个元素的化合价（按重排后的索引）
				# 混合价态（Fe₃O₄）按「每张牌一个价」显示：Fe 三张分别是 +3 / +3 / +2，
				# 而不是把平均值或其中一个价重复三遍。
				for e in pos_list2 + neg_list2:
					var plan: Array = e.get("plan", [])
					var k := 0
					for i in range(cards.size()):
						if cards[i].symbol == e.symbol:
							if bool(e.get("mixed", false)) and k < plan.size():
								card_valences[i] = int(plan[k])
							else:
								card_valences[i] = e.ox_state
							k += 1
		elif pat == _ui.CardPatternsScript.CardPattern.SEQUENCE:
			# 顺序牌按原子序数升序显示（与玩家选择顺序无关，体现连续序列）
			var sorted_cards: Array = cards.duplicate()
			sorted_cards.sort_custom(func(a, b): return a.atomic_number < b.atomic_number)
			cards = sorted_cards
			for i in range(cards.size()):
				card_valences[i] = 0

		# 内容签名：同一批牌（uid）+ 同一牌型 → 不重播入场动画。
		# AI 每次行动都会走 _refresh_ui 整块重建小卡，不去重的话桌面会一直闪。
		var new_sig := "%d|" % pat
		for c in cards:
			new_sig += "%s%d," % [c.symbol, c.uid]
		var replay: bool = new_sig != _ui._table_sig
		_ui._table_sig = new_sig

		# 桌面牌槽位："桌面: …"文字下方的那一行，多张时自动压缩并水平居中
		# 出牌槽位：牌桌框内、标题行下方那一行，多张时自动压缩并水平居中。
		# M1 起几何只在 Layout.table_slot_rects() 里算 —— 原来写死的 (20, 186) / 580 宽
		# 和日志抽屉（能长到 y=186、右沿 312）重叠：抽屉一展开就压掉最左那张牌。
		var slot_rects: Array = LAYOUT.table_slot_rects(cards.size())
		# 同一批牌 + 同一牌型 → 复用现有小卡：只重算槽位，不销毁 / 不重建 / 不重播动画。
		# 槽位本身必须重算：「桌面: …」文字换行后高度会变，小卡得跟着下移。
		if not replay and _reuse_mini_cards(cards.size()):
			for i in range(cards.size()):
				_ui.table_card_buttons[i].position = slot_rects[i].position
			return
		# 换桌之前先让气态牌升空（§E3）：清桌那一刻牌型与小卡都会没，
		# 动效必须在 _clear_mini_cards() 之前用副本接管
		_retire_gas_mini_cards()
		_clear_mini_cards()
		for i in range(cards.size()):
			var cv = null
			if card_valences.has(i):
				cv = card_valences[i]
			var mini_btn = _ui._build_mini_card_button(cards[i], cv)
			mini_btn.position = slot_rects[i].position
			# 牌型刻在节点上：小卡被清掉那一刻，game_manager 的桌面牌型通常已经重置，
			# 离场动效只能读节点自己的记录（§E3）
			mini_btn.set_meta("table_pattern", pat)
			_ui._layer(0).add_child(mini_btn)
			_ui.table_card_buttons.append(mini_btn)
			if replay:
				# 气态单质额外带上浮，入场就能看出「这张是气体」
				if _is_gas_card(cards[i]):
					_ui._animate_gas_card_in(mini_btn, i)
				else:
					_ui._animate_mini_card_in(mini_btn, i)
	else:
		# 桌面被清空（收牌 / 新一轮）：同样是离场，气态牌照升
		_retire_gas_mini_cards()
		_clear_mini_cards()
		_ui._table_sig = ""
		# 空桌：副标题整行清空（§3.7 —— 原来那句「桌面: 空」已经没有了；
		# 空桌本来就不需要中央有任何字）
		_set_table_sub_text("", -1)



# -------- 搬运自 scripts/GameUI.gd 第 3417-3451 行 --------
# -------- 桌面「桌面: …」文本：按牌型上色 + 换行淡入（A2） --------
# 以前无论打出什么牌型都是同一行深灰小字，玩家要读完整句才知道发生了什么；
# 牌型色让「化合物 / 族炸 / 顺序」一眼可辨（族炸还会额外带 ⚠ 文案）。
func _table_type_color(pat: int) -> Color:
	match pat:
		_ui.CardPatternsScript.CardPattern.COMPOUND: return Color(0.11, 0.45, 0.29, 1.0)   # 深绿
		_ui.CardPatternsScript.CardPattern.CLAN_BOMB: return Color(0.69, 0.23, 0.18, 1.0)  # 深红
		_ui.CardPatternsScript.CardPattern.ORGANIC: return Color(0.55, 0.36, 0.10, 1.0)    # 琥珀
		_ui.CardPatternsScript.CardPattern.SEQUENCE: return Color(0.40, 0.29, 0.62, 1.0)   # 深紫
	return _ui.TABLE_TEXT_COLOR                                                          # 单质 / 空桌


# 副标题（§3.7）：整行 10 号，颜色跟牌型走（空桌 / 单质 = 灰）。
# 换字时淡入 —— 桌面是全场视线焦点，"啪"一下换掉容易被当成误刷。
func _set_table_sub_text(txt: String, pat: int = -1) -> void:
	if _ui.table_sub_label == null or not is_instance_valid(_ui.table_sub_label):
		return
	var changed: bool = _ui.table_sub_label.text != txt
	_ui.table_sub_label.text = txt
	_ui.table_sub_label.add_theme_color_override("font_color",
		_ui.TABLE_SUB_COLOR if pat < 0 else _table_type_color(pat))
	if not changed:
		return
	var old = _ui.table_sub_label.get_meta("reveal_tween", false)
	if old is Tween and old.is_valid():
		old.kill()
	_ui.table_sub_label.modulate = Color(1, 1, 1, 0.15)
	var tw = _ui.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_ui.table_sub_label, "modulate:a", 1.0, _ui.TABLE_REVEAL_MS / 1000.0)
	_ui.table_sub_label.set_meta("reveal_tween", tw)


# ============================================================
# 桌面小卡：复用判定 / 清空（Slice 6 性能片，本轮唯一改行为处）
# ============================================================
# 为什么在这里判而不是靠 _table_sig：sig 只说「内容是同一批牌」，还得确认
# 那批节点确实还活着（结算页 / 换页时可能被别处清掉），两个条件都满足才复用。
func _reuse_mini_cards(n: int) -> bool:
	if _ui.table_card_buttons.size() != n:
		return false
	for btn in _ui.table_card_buttons:
		if not is_instance_valid(btn) or btn.is_queued_for_deletion():
			return false
	return true


# ============================================================
# 气态单质升空（出牌反馈 §E3）
# ============================================================
# 为什么只动「离场」：气态是单质的物理形态（H₂ / O₂ / N₂ / Cl₂ / 稀有气体…），
# 它压不住桌面上别的牌 —— 小卡被换掉 / 清空时让它飘走，天然解释了「气没了」。
# 入场只加 6px 上浮（CardMotion._animate_gas_card_in），两个方向都不改布局真值：
# 动画结束位置必须回到 Layout.table_slot_rects() 那一格。
func _is_gas_card(card) -> bool:
	return card != null and String(card.single_form) == CardDataScript.FORM_GAS


# 清桌 / 换桌之前的「气态离场」：只对气态单质生效，其余牌照旧直接消失。
# 必须在 _clear_mini_cards() 之前调用 —— 之后按钮已经 queue_free，拿不到位置。
func _retire_gas_mini_cards() -> void:
	if _ui.table_card_buttons.is_empty():
		return
	for i in range(_ui.table_card_buttons.size()):
		var btn = _ui.table_card_buttons[i]
		if not is_instance_valid(btn) or btn.is_queued_for_deletion() or not btn.visible:
			continue
		if not _is_gas_card(btn.get_meta("card", null)):
			continue
		_float_gas_ghost(btn, i)


# 副本升空：duplicate 挂在 layer 0（不随 table_card_buttons 清空而消失），
# 原按钮立刻隐藏，避免同一帧看到「两张一样的牌」。
func _float_gas_ghost(btn: Control, i: int) -> void:
	var ghost := btn.duplicate() as Control
	if ghost == null:
		return
	ghost.name = "GasRiseGhost"
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 只升空、不缩放：缩放会让牌面变形，读起来像「另一张牌」
	ghost.scale = Vector2.ONE
	_ui._layer(0).add_child(ghost)
	ghost.global_position = btn.global_position
	ghost.modulate = btn.modulate
	btn.visible = false
	var drift: float = -GAS_DRIFT_PX if i % 2 == 0 else GAS_DRIFT_PX
	var dur: float = float(GAS_RISE_MS) / 1000.0
	var to: Vector2 = ghost.global_position + Vector2(drift, -GAS_RISE_PX)
	var tw: Tween = _ui.create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(ghost, "global_position", to, dur)
	tw.tween_property(ghost, "modulate:a", 0.0, dur)
	tw.chain().tween_callback(ghost.queue_free)
	ghost.set_meta("gas_rise_tween", tw)


# 清空只做 queue_free：同一帧里新按钮照常 add_child（行数计算会跳过待删节点），
# 与旧实现的时序完全一致，调用方无须关心帧边界。
func _clear_mini_cards() -> void:
	for btn in _ui.table_card_buttons:
		if is_instance_valid(btn) and not btn.is_queued_for_deletion():
			_kill_card_tweens(btn)
			btn.queue_free()
	_ui.table_card_buttons.clear()


# 小卡被清掉前必须先停掉挂在它身上的补间：Tween 只持有对象引用，
# 对象 queue_free 之后它下一帧照样写 position（报 "Lambda capture … was freed" 并刷错误）。
func _kill_card_tweens(btn) -> void:
	for key in ["gas_bob_tween", "mini_in_tween"]:
		var tw = btn.get_meta(key, false)
		if tw is Tween and tw.is_valid():
			tw.kill()

