# 验证「AI / 人类手牌达上限时的跳过差异」（原先是 assert 空壳：0 条 PASS，跑器照样判绿）
#   1) AI 达上限跳过 → 自动弃 1 张（计入 discard_count）+ 日志写明
#   2) 人类达上限跳过 → 不进自动弃牌（由 UI 的弃牌模式处理），手牌不变
#   3) 接炸链中达上限 → 日志说「不接炸」而不是「跳过」
# 运行：Godot --headless --path . -s tests/verify_ai_discard.gd
extends SceneTree

const GameManagerScript = preload("res://scripts/GameManager.gd")
const PlayerManagerScript = preload("res://scripts/PlayerManager.gd")
const CardPatternsScript = preload("res://scripts/CardPatterns.gd")

const CLAN_BOMB = CardPatternsScript.CardPattern.CLAN_BOMB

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
		print("ALL AI DISCARD TESTS PASSED")
	else:
		print("%d AI DISCARD TESTS FAILED" % fails)
	quit(1 if fails > 0 else 0)


# 抽牌填到上限；抽完为止（牌库不够时返回实际张数）
func _fill_to_limit(gm, seat: int) -> int:
	var limit: int = PlayerManagerScript.get_hand_limit(gm.players.size())
	var p = gm.players[seat]
	var db = gm.get_database()
	while p.get_hand_count() < limit:
		var cards = db.draw_cards(1)
		if cards.is_empty():
			break
		p.add_card(cards[0])
	return p.get_hand_count()


func _has_log(gm, needle: String) -> bool:
	for line in gm.flush_logs():
		if str(line).contains(needle):
			return true
	return false


# ============================================================
# 一、AI 达上限跳过：自动弃 1 张
# ============================================================
func _test_ai_auto_discard() -> void:
	var gm = GameManagerScript.new()
	_check(gm.init_game(4, 3), "4 人局 init_game 成功")
	_check(PlayerManagerScript.get_hand_limit(4) == 16,
		"4 人局手牌上限 = 16（实际 %d）" % PlayerManagerScript.get_hand_limit(4))

	var ai = gm.players[1]
	_check(ai.is_ai, "玩家 1 是 AI")
	var filled := _fill_to_limit(gm, 1)
	_check(filled == 16, "AI 手牌补到上限 16（实际 %d）" % filled)

	var before: int = ai.get_hand_count()
	var discards_before: int = gm.discard_count
	gm.player_pass(1)
	_check(ai.get_hand_count() == before - 1,
		"AI 达上限跳过 → 自动弃 1 张（%d → %d）" % [before, ai.get_hand_count()])
	_check(gm.discard_count == discards_before + 1,
		"弃牌计入 discard_count（%d → %d）" % [discards_before, gm.discard_count])
	_check(_has_log(gm, "自动弃置"), "日志写明 AI 自动弃置")


# ============================================================
# 二、人类达上限：不自动弃牌，交给 UI 弃牌模式
# ============================================================
func _test_human_no_auto_discard() -> void:
	var gm = GameManagerScript.new()
	gm.init_game(4, 3)
	var human = gm.players[0]
	_check(not human.is_ai, "玩家 0 是人类")
	var filled := _fill_to_limit(gm, 0)
	_check(filled == 16, "人类手牌补到上限 16（实际 %d）" % filled)

	var before: int = human.get_hand_count()
	var discards_before: int = gm.discard_count
	gm.player_pass(0)
	_check(human.get_hand_count() == before,
		"人类达上限跳过 → 不自动弃牌（仍 %d 张）" % human.get_hand_count())
	_check(gm.discard_count == discards_before,
		"人类跳过不增加 discard_count（仍 %d）" % gm.discard_count)
	_check(_has_log(gm, "手牌达上限，跳过"), "日志写明人类「手牌达上限，跳过」")


# ============================================================
# 三、接炸链中达上限：文案说「不接炸」
# ============================================================
func _test_chain_limit_wording() -> void:
	var gm = GameManagerScript.new()
	gm.init_game(4, 3)
	# P1 拿 2 张同族牌 → 族炸 → 链路拉起来（顺时针，第一个问 P2）
	var p1 = gm.players[1]
	p1.hand.clear()
	var db = gm.get_database()
	var h: Array = []
	for card in db.deck:
		if card.symbol == "H" or card.symbol == "Li":
			h.append(card)
			if h.size() == 2:
				break
	for card in h:
		db.deck.erase(card)
		p1.add_card(card)
	_check(h.size() == 2, "布置：找到 H + Li 两张牌（实际 %d）" % h.size())
	# 再给 P1 留一张垫底牌，否则出完 2 张即获胜，接炸链根本不会拉开
	var filler = db.draw_cards(1)
	_check(filler.size() == 1, "布置：给 P1 补 1 张垫底牌")
	if filler.size() == 1:
		p1.add_card(filler[0])
	var r: int = gm.play_cards(1, h, {}, CLAN_BOMB)
	_check(r == 0 and gm.clan_bomb_chain_active,
		"布置：P1 打出族炸、接炸链激活（返回 %d，链 %s）" % [r, str(gm.clan_bomb_chain_active)])

	var filled := _fill_to_limit(gm, 0)
	_check(filled == 16, "人类手牌补到上限 16（实际 %d）" % filled)
	var before: int = gm.players[0].get_hand_count()
	gm.player_pass(0)
	_check(gm.players[0].get_hand_count() == before,
		"接炸链中人类达上限跳过不弃牌（仍 %d 张）" % gm.players[0].get_hand_count())
	_check(_has_log(gm, "不接炸"), "链中达上限的日志写「不接炸」")


func _run() -> void:
	_test_ai_auto_discard()
	_test_human_no_auto_discard()
	_test_chain_limit_wording()
	_finish()

