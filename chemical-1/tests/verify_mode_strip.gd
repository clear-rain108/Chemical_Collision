# ============================================================
# tests/verify_mode_strip.gd
# 模式 / 补充规则窄条（§11）回归锁
#
# 背景：InfoLabel 从 §2 起整块隐藏，它最后两行（【特殊模式】差异摘要 /
# 【补充规则】四项）没了落点 —— 状态栏只给模式名，规则开关开了也看不见。
# 新增的是右栏 824..1136 × 186..222 的一条常驻窄条（36 高，12 号字两行）。
#
#   1) 几何：在牌桌带里、坐在桌面底板上，上让警告 toast（底 178）、下让中央内容（顶 290）
#      与操作面板列（顶下限 300），左沿与席位卡带右沿同一条竖线
#   2) 与教程文本带**确实相交** —— 所以教程局必须隐藏窄条（下面单独测互斥）
#   3) 节点：Panel + Label 都在 ContentLayer（不是 Overlay / Toast 层），不吃点击
#   4) 标准局 + 四条规则全关 → 隐藏，且一个字都不多（D24 口径）
#   5) 特殊模式 / 补充规则 / 两者并存 → 一行 / 一行 / 两行，文案用短名
#   6) 教程局（tutorial_level > 0 或 level0_phase >= 3）压过一切 → 隐藏
#   7) InfoLabel 契约不变：仍隐藏、仍写【特殊模式】长文案（verify_game_mode 在读）
#   8) 幂等：重复 build / update 不新增节点、不换文字
#
# 运行：godot --headless --path . --script tests/verify_mode_strip.gd
# ============================================================
extends SceneTree

const LayoutScript = preload("res://scripts/ui/Layout.gd")
const GameModesScript = preload("res://scripts/GameModes.gd")

const STANDARD = GameModesScript.Id.STANDARD
const SKELETON = GameModesScript.Id.SKELETON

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


func _approx(a: float, b: float) -> bool:
	return absf(a - b) < 0.01


# 每次改完 game_manager 都走这条：状态栏更新顺带刷窄条（与 _refresh_ui 的顺序一致）
func _sync() -> void:
	scene._update_status_bar()


func _strip_text() -> String:
	return scene.mode_strip_label.text if scene.mode_strip_label else ""


func _strip_visible() -> bool:
	return scene.mode_strip_panel != null and scene.mode_strip_panel.visible


# ============================================================
# A 段：纯几何（Layout 是唯一真源）
# ============================================================
func _test_geometry() -> void:
	var r: Rect2 = LayoutScript.mode_strip_rect()
	_check(_approx(r.position.x, 824.0) and _approx(r.position.y, 186.0)
		and _approx(r.size.x, 312.0) and _approx(r.size.y, 52.0),
		"窄条几何 = (824,186) 312×52（实际 %s）" % str(r))
	_check(LayoutScript.board_band().encloses(r), "窄条在牌桌带 62..470 内（%s）" % str(r))
	_check(r.position.y > LayoutScript.WARNING_TOAST_BOTTOM,
		"窄条顶 %.0f 让开警告 toast 底 %.0f" % [r.position.y, LayoutScript.WARNING_TOAST_BOTTOM])
	_check(LayoutScript.table_frame().encloses(r),
		"窄条落在桌面底板 %s 里（§1 起底板铺满牌桌带，窄条浮在板上）"
			% str(LayoutScript.table_frame()))
	_check(r.end.y < LayoutScript.TABLE_CONTENT_TOP,
		"窄条底 %.0f 让开中央内容顶 %.0f" % [r.end.y, LayoutScript.TABLE_CONTENT_TOP])
	_check(r.end.y < LayoutScript.ACTION_TOP_MIN,
		"窄条底 %.0f 远在操作面板列顶下限 %.0f 之上" % [r.end.y, LayoutScript.ACTION_TOP_MIN])
	_check(_approx(r.position.x, LayoutScript.SEAT_BAND_RIGHT),
		"窄条左沿与席位卡带右沿同一条竖线（%.0f）" % r.position.x)
	_check(_approx(r.end.x, LayoutScript.CANVAS_W - 16.0),
		"窄条右沿 = 画布 1152 - 16（实际 %.0f）" % r.end.x)
	# 这条不是「缺陷」而是前提：两者相交 → 教程局必须隐藏窄条（F 段测）
	_check(r.intersects(LayoutScript.tutorial_band()),
		"窄条与教程文本带相交（所以才要求教程局隐藏）")
	var v: Array = LayoutScript.band_violations()
	_check(v.is_empty(), "band_violations() 自洽（%s）" % ("空" if v.is_empty() else str(v)))


# ============================================================
# B 段：节点构建（面板 / 文字 / 所在层 / 不吃点击）
# ============================================================
func _test_build() -> void:
	var panel = scene.mode_strip_panel
	var lbl = scene.mode_strip_label
	_check(panel != null and is_instance_valid(panel), "ModeStripPanel 已建")
	_check(lbl != null and is_instance_valid(lbl), "ModeStripLabel 已建")
	if panel == null or lbl == null:
		return
	var r: Rect2 = LayoutScript.mode_strip_rect()
	_check(_approx(panel.position.x, r.position.x) and _approx(panel.position.y, r.position.y)
		and _approx(panel.size.x, r.size.x) and _approx(panel.size.y, r.size.y),
		"面板位置 / 尺寸 == Layout.mode_strip_rect()（实际 %s）" % str(Rect2(panel.position, panel.size)))
	_check(panel.get_parent() == scene.content_layer,
		"面板挂在 ContentLayer（不是 Overlay / Toast 层）")
	_check(panel.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and lbl.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"面板与文字都不吃点击（IGNORE）")
	_check(lbl.get_theme_font_size("font_size") == 12, "字号 12（右栏次要信息档）")
	_check(lbl.max_lines_visible == LayoutScript.MODE_STRIP_MAX_LINES,
		"最多 %d 行（模式摘要最多 2 行 + 规则 1 行）" % LayoutScript.MODE_STRIP_MAX_LINES)
	_check(lbl.clip_text and lbl.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART,
		"自动换行 + 裁切（超长文案不会漏出面板）")
	_check(_approx(lbl.size.x, r.size.x - LayoutScript.MODE_STRIP_PAD * 2.0),
		"文字左右各内缩 %.0f（宽 %.0f）" % [LayoutScript.MODE_STRIP_PAD, lbl.size.x])


# ============================================================
# C 段：标准局 + 四条规则全关 → 整块隐藏（老玩家零感知）
# ============================================================
func _test_standard_hidden() -> void:
	scene._on_start_game()
	await process_frame
	_check(scene.game_manager != null, "标准局开局成功")
	if scene.game_manager == null:
		return
	var gm = scene.game_manager
	_sync()
	_check(not _strip_visible(), "标准局：窄条隐藏")
	_check(_strip_text() == "", "标准局：文字为空（不多一个字，实际「%s」）" % _strip_text())
	gm.game_mode = SKELETON
	_sync()
	_check(_strip_visible(), "切成特殊模式后窄条出现")
	var t := _strip_text()
	_check(t.find("【特殊模式】") == 0, "第一行以【特殊模式】开头（实际「%s」）" % t)
	_check(t.find("族炸无冷却") >= 0, "特殊模式写出差异摘要（族炸无冷却）")
	_check(t.find("【补充规则】") < 0, "规则全关时没有【补充规则】段")
	gm.game_mode = STANDARD
	_sync()
	_check(not _strip_visible(), "切回标准局：窄条重新隐藏")


# ============================================================
# D 段：补充规则（单条 → 四条 + 元素种数）
# ============================================================
func _test_rules_only() -> void:
	var gm = scene.game_manager
	if gm == null:
		return
	gm.game_mode = STANDARD
	gm.organic_rules_enabled = true
	_sync()
	_check(_strip_visible(), "开「有机物胜利」→ 窄条出现（标准局也出现）")
	_check(_strip_text() == "【补充规则】有机物",
		"单条规则：整行就是【补充规则】有机物（实际「%s」）" % _strip_text())
	gm.sequence_rules_enabled = true
	gm.halogen_exchange_allowed = true
	_sync()
	var t := _strip_text()
	_check(t.find("顺序") >= 0, "追加「顺序」（实际「%s」）" % t)
	_check(t.find("互化") >= 0, "追加「互化」（实际「%s」）" % t)
	_check(t.find("·") >= 0, "多条规则用点号分隔（省 312px 的宽度）")
	gm.element_limit_enabled = true
	gm.allowed_extra_elements = []
	_sync()
	t = _strip_text()
	_check(t.find("元素限制") >= 0 and t.find("元素限制+") < 0,
		"元素限制没有额外元素时不带 +N（实际「%s」）" % t)
	gm.allowed_extra_elements = ["Fe", "Cu"]
	_sync()
	_check(_strip_text().find("元素限制+2") >= 0,
		"元素限制 +2 个额外元素（实际「%s」）" % _strip_text())


# ============================================================
# E 段：两种都开 → 两段各占一行（模式摘要在窄条里自己折行）
# ============================================================
func _test_both_parts() -> void:
	var gm = scene.game_manager
	if gm == null:
		return
	gm.game_mode = SKELETON
	_sync()
	var lines: PackedStringArray = _strip_text().split("\n")
	_check(lines.size() == 2, "模式 + 规则 = 两段（\\n 分隔，实际 %d 段）" % lines.size())
	if lines.size() == 2:
		_check(lines[0].find("【特殊模式】") == 0 and lines[1].find("【补充规则】") == 0,
			"顺序是「模式在前、规则在后」（实际「%s」）" % str(lines))


# ============================================================
# F 段：教程局隐藏（教程文本带 620..1125 × 186..284 与窄条相交）
# ============================================================
func _test_tutorial_hidden() -> void:
	var gm = scene.game_manager
	if gm == null:
		return
	# 此刻模式 + 四条规则全开 → 这是「最想显示」的时刻，教程仍然优先
	gm.tutorial_level = 1
	_sync()
	_check(not _strip_visible(), "教程局（tutorial_level=1）：模式 + 规则全开也隐藏")
	gm.tutorial_level = 0
	gm.tutorial_level0_phase = 3
	_sync()
	_check(not _strip_visible(), "第零关 phase 3（教程文本可见）：同样隐藏")
	gm.tutorial_level0_phase = 0
	_sync()
	_check(_strip_visible(), "退出教程：窄条回来（没有状态残留）")


# ============================================================
# G 段：InfoLabel 契约不变（窄条是加出来的，不是把旧节点搬回去）
# ============================================================
# InfoLabel 的 4 行预算（INFO_LABEL_MAX_LINES）没变：特殊模式行会挤掉补充规则行，
# 所以两段分别测 —— 先标准局（只剩补充规则），再特殊模式（只剩特殊模式）。
func _test_info_label_contract() -> void:
	var gm = scene.game_manager
	var info = scene.info_label
	_check(info != null and not info.visible, "InfoLabel 仍然 visible = false（窄条不复活它）")
	if gm == null or info == null:
		return
	gm.game_mode = STANDARD
	scene._update_info_label()
	_check(info.text.find("【补充规则】") >= 0,
		"标准局：InfoLabel 仍写长文案【补充规则】（实际「%s」）" % info.text.replace("\n", " / "))
	gm.game_mode = SKELETON
	scene._update_info_label()
	_check(info.text.find("【特殊模式】") >= 0,
		"特殊模式：InfoLabel 仍写长文案【特殊模式】（verify_game_mode 在读）")
	_check(info.text.split("\n").size() <= scene.INFO_LABEL_MAX_LINES,
		"InfoLabel 行数仍 ≤ %d（窄条没有偷偷加行）" % scene.INFO_LABEL_MAX_LINES)


# ============================================================
# H 段：幂等（重复 build / update 不新增节点、不换文字）
# ============================================================
func _test_idempotent() -> void:
	var n: int = scene.content_layer.get_child_count()
	scene._build_mode_strip()
	scene._build_mode_strip()
	_check(scene.content_layer.get_child_count() == n, "重复 _build_mode_strip() 不新增节点")
	_check(scene.content_layer.get_node_or_null("ModeStripPanel") != null,
		"ContentLayer 里只有一个 ModeStripPanel")
	var t: String = _strip_text()
	_sync()
	_sync()
	_check(_strip_text() == t, "重复 _update_mode_strip() 文字不变（实际「%s」）" % _strip_text())


# ============================================================
# 入口
# ============================================================
func _run():
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	_test_geometry()
	_test_build()
	await _test_standard_hidden()
	await _test_rules_only()
	await _test_both_parts()
	await _test_tutorial_hidden()
	_test_info_label_contract()
	_test_idempotent()

	scene.queue_free()
	await process_frame

	if fails == 0:
		print("ALL MODE STRIP TESTS PASSED")
	else:
		print("%d MODE STRIP TEST(S) FAILED" % fails)
	quit(1 if fails > 0 else 0)
