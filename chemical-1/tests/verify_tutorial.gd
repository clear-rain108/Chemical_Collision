# 验证「教程关卡」初始化与进度推进（原先是 assert 空壳：0 条 PASS，跑器照样判绿）
#   1) 第一关：3 人、禁族炸、预设手牌张数、第 1 步引导
#   2) 第二关：4 人、放开族炸、第 1 步引导讲族炸
#   3) 第零关：3 人、AI 不抽牌、不按关卡号判教程（靠 phase 区分）、
#      牌库只剩前 18 号元素、phase 3 才出练习引导
#   4) 进度推进：只有人类出对应牌型才 +1 步（AI 出牌不算）
#   5) 非法关卡：返回 false 且不进入对局阶段
#
# 下面几条已被别的套件锁定，这里**不重复**，改动它们时去对应套件看：
#   教程局强制标准局            → verify_game_mode.gd（M5）
#   教程局禁卤族互化            → verify_halogen.gd
#   教程局关元素限制            → verify_element_limit.gd
#   第零关 phase 3 不禁族炸     → verify_tutorial_layout.gd / verify_hint.gd
#   第零关练习引导文案          → verify_tutorial_layout.gd
# 运行：Godot --headless --path . -s tests/verify_tutorial.gd
extends SceneTree

const GameManagerScript = preload("res://scripts/GameManager.gd")
const CardPatternsScript = preload("res://scripts/CardPatterns.gd")

const ELEMENT = CardPatternsScript.CardPattern.ELEMENT
const CLAN_BOMB = CardPatternsScript.CardPattern.CLAN_BOMB

# 第零关牌库白名单（TutorialController._init_level0_deck 的 first18）
const LEVEL0_SYMBOLS = ["H", "He", "Li", "Be", "B", "C", "N", "O", "F", "Ne",
	"Na", "Mg", "Al", "Si", "P", "S", "Cl", "Ar"]

var fails: int = 0


func _init():
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


func _finish() -> void:
	if fails == 0:
		print("ALL TUTORIAL TESTS PASSED")
	else:
		print("%d TUTORIAL TESTS FAILED" % fails)
	quit(1 if fails > 0 else 0)


# 从手牌取真实实例（play_cards → remove_cards 按对象身份匹配）
func _take(gm, seat: int, syms: Array) -> Array:
	var out: Array = []
	var p = gm.players[seat]
	for s in syms:
		for i in range(p.hand.size()):
			if p.hand[i].symbol == s:
				out.append(p.hand[i])
				break
	return out


# ============================================================
# 一、第一关：禁族炸 + 预设手牌 + 强制标准局
# ============================================================
func _test_level1() -> void:
	var gm = GameManagerScript.new()
	var ok: bool = gm.init_tutorial(1)
	_check(ok, "第一关：init_tutorial(1) 成功")
	_check(gm.players.size() == 3, "第一关：3 名玩家（实际 %d）" % gm.players.size())
	_check(gm.tutorial_level == 1, "第一关：tutorial_level = 1（实际 %d）" % gm.tutorial_level)
	_check(gm.tutorial_step == 1, "第一关：从第 1 步开始（实际 %d）" % gm.tutorial_step)
	_check(gm.clan_bomb_disabled, "第一关：族炸被禁用")
	_check(gm.tutorial_controller != null, "第一关：教程控制器已创建")
	_check(gm.players[0].get_hand_count() == 10,
		"第一关：玩家预设 10 张手牌（实际 %d）" % gm.players[0].get_hand_count())
	_check(gm.players[1].get_hand_count() == 8 and gm.players[2].get_hand_count() == 8,
		"第一关：两名 AI 各 8 张（实际 %d / %d）"
		% [gm.players[1].get_hand_count(), gm.players[2].get_hand_count()])
	_check(gm.tutorial_guidance.contains("第1步"),
		"第一关：引导停在第 1 步（实际 %s）" % gm.tutorial_guidance.substr(0, 12))
	_check(gm.get_tutorial_display().contains(gm.tutorial_guidance),
		"教程显示文本包含当前引导")
	_check(gm.phase == 1, "教程局进入对局阶段（phase=%d）" % gm.phase)


# ============================================================
# 二、第二关：教族炸
# ============================================================
func _test_level2() -> void:
	var gm = GameManagerScript.new()
	var ok: bool = gm.init_tutorial(2)
	_check(ok, "第二关：init_tutorial(2) 成功")
	_check(gm.players.size() == 4, "第二关：4 名玩家（实际 %d）" % gm.players.size())
	_check(gm.tutorial_level == 2, "第二关：tutorial_level = 2（实际 %d）" % gm.tutorial_level)
	_check(not gm.clan_bomb_disabled, "第二关：族炸可用（本关就是教族炸）")
	_check(gm.tutorial_step == 1, "第二关：从第 1 步开始（实际 %d）" % gm.tutorial_step)
	_check(gm.tutorial_guidance.contains("族炸"),
		"第二关：第 1 步引导讲族炸（实际 %s）" % gm.tutorial_guidance.substr(0, 12))


# ============================================================
# 三、第零关：靠 phase 区分教程 / 自由模式
# ============================================================
func _test_level0() -> void:
	var gm = GameManagerScript.new()
	var ok: bool = gm.init_tutorial(0)
	_check(ok, "第零关：init_tutorial(0) 成功")
	_check(gm.players.size() == 3, "第零关：3 名玩家（实际 %d）" % gm.players.size())
	_check(gm.tutorial_level == 0, "第零关：tutorial_level = 0（与自由模式同值）")
	_check(gm.tutorial_level0_phase == 0,
		"第零关：初始 phase = 0（实际 %d）" % gm.tutorial_level0_phase)
	_check(gm.ai_no_draw, "第零关：AI 不抽牌")
	_check(gm.tutorial_controller != null, "第零关：教程控制器存在")
	_check(gm.tutorial_guidance == "", "第零关：phase 0 没有引导文本")

	# 牌库只保留前 18 号元素、每种 3 张 = 54；扣掉起手 24 张后应剩 30
	var only_allowed := true
	for card in gm.database.deck:
		if not LEVEL0_SYMBOLS.has(card.symbol):
			only_allowed = false
			break
	_check(only_allowed, "第零关：牌库只含前 18 号元素")
	_check(gm.database.deck.size() == 30,
		"第零关：牌库剩 30 张（54 − 起手 24，实际 %d）" % gm.database.deck.size())

	gm.set_tutorial_level0_phase(3)
	_check(gm.tutorial_level0_phase == 3,
		"第零关：可切到牌局练习阶段 3（实际 %d）" % gm.tutorial_level0_phase)
	_check(gm.tutorial_guidance != "",
		"第零关：练习阶段才有引导文本（文案本身由 verify_tutorial_layout 锁）")


# ============================================================
# 四、进度推进：只认人类玩家 + 对应牌型
# ============================================================
func _test_progress() -> void:
	# AI 出牌不推进教程步骤
	var gmai = GameManagerScript.new()
	gmai.init_tutorial(1)
	var ai_card = gmai.players[1].hand[0]
	gmai.play_cards(1, [ai_card], {}, ELEMENT)
	_check(gmai.tutorial_step == 1,
		"AI 出单质不推进教程（仍在第 1 步，实际 %d）" % gmai.tutorial_step)

	# 人类出单质 → 第 1 步完成，进第 2 步
	var gmh = GameManagerScript.new()
	gmh.init_tutorial(1)
	var human_card = gmh.players[0].hand[0]
	var r: int = gmh.play_cards(0, [human_card], {}, ELEMENT)
	_check(r == 0, "第一关：人类打出单质成功（实际 %d）" % r)
	_check(gmh.tutorial_step == 2,
		"第一关：人类出单质 → 进第 2 步（实际 %d）" % gmh.tutorial_step)
	_check(gmh.tutorial_success.contains("单质"),
		"第一关：成功文案点名单质（实际 %s）" % gmh.tutorial_success)
	_check(gmh.tutorial_guidance.contains("第2步"),
		"第一关：引导切到第 2 步（实际 %s）" % gmh.tutorial_guidance.substr(0, 12))

	# 第二关：人类打出族炸 → 第 1 步完成，进第 2 步（讲冷却）
	var gm2 = GameManagerScript.new()
	gm2.init_tutorial(2)
	var bomb = _take(gm2, 0, ["H", "Li"])
	_check(bomb.size() == 2, "第二关：预设手牌里有 H + Li（实际 %d 张）" % bomb.size())
	var r2: int = gm2.play_cards(0, bomb, {}, CLAN_BOMB)
	_check(r2 == 0, "第二关：人类打出族炸成功（实际 %d）" % r2)
	_check(gm2.tutorial_step == 2,
		"第二关：族炸 → 进第 2 步（实际 %d）" % gm2.tutorial_step)
	_check(gm2.tutorial_guidance.contains("冷却"),
		"第二关：第 2 步引导讲解除冷却（实际 %s）" % gm2.tutorial_guidance.substr(0, 12))


# ============================================================
# 五、非法关卡
# ============================================================
func _test_invalid_level() -> void:
	var gm = GameManagerScript.new()
	_check(gm.init_tutorial(99) == false, "非法关卡：init_tutorial(99) 返回 false")
	_check(gm.phase != 1, "非法关卡：不进入对局阶段（phase=%d）" % gm.phase)


func _run() -> void:
	_test_level1()
	_test_level2()
	_test_level0()
	_test_progress()
	_test_invalid_level()
	_finish()

