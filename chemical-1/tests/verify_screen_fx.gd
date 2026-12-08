# ============================================================
# tests/verify_screen_fx.gd
# 屏幕级反馈（出牌反馈 §E1）：族炸整页位移 + 移动端振动的接线与收尾
#
#   1) 装配：ui_fx 在 GameUI 上、默认 enabled、初始不活跃
#   2) 触发：只有族炸抖（化合物 / 单质 / 空桌都不抖），且经 _handle_result(0) 全链路也抖
#   3) 手感：抖动中 position 偏离基准、幅度不超过 6px、260ms 后精确归零
#   4) 重入：连击时后一手被忽略（不会两条补间抢同一个 position）
#   5) 边界：游戏页不可见不抖 / 关掉后不抖且立刻归零 / reset 幂等
#   6) 收尾：进结算页与回主页都会 reset（位置是布局真值，不允许残留偏移）
#   7) 开关：--no-shake 纯函数解析（与 --net-trace 同款）
#
# 运行：Godot --headless --path . -s tests/verify_screen_fx.gd
# ============================================================
extends SceneTree

const CardPatternsScript = preload("res://scripts/CardPatterns.gd")
const GameUIScript = preload("res://scripts/GameUI.gd")

var fails: int = 0
var total: int = 0
var scene = null
var fx = null


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	total += 1
	if cond:
		print("PASS: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


func _run() -> void:
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	fx = scene.ui_fx
	_check(fx != null, "GameUI 上装配了 ui_fx 模块")
	if fx == null:
		quit(1)
		return
	_check(fx.is_enabled(), "默认开启屏幕反馈")
	_check(not fx.is_active(), "初始没有正在跑的抖动")
	_check(fx.shake_count() == 0, "初始抖动计数为 0")

	# 走真实入口：_on_start_game 会开局 + 切到游戏页（ui_fx 只在游戏页可见时抖）
	scene.call("_on_start_game")
	for _w in range(5):
		await process_frame
	_check(scene.game_manager != null, "对局已开局")
	_check(scene.game_page != null and scene.game_page.visible, "游戏页可见（抖动才有意义）")

	await _test_trigger()
	await _test_amplitude_and_settle()
	await _test_reentry()
	await _test_guards()
	_test_flag_parse()
	await _test_page_reset()

	fx.set_enabled(true)
	fx.reset()
	scene.queue_free()
	for _i in range(3):
		await process_frame

	if fails == 0:
		print("ALL SCREEN FX TESTS PASSED（%d 条）" % total)
	else:
		print("%d/%d SCREEN FX TESTS FAILED" % [fails, total])
	quit(1 if fails > 0 else 0)


# ---------------- 2. 只有族炸抖 ----------------
func _test_trigger() -> void:
	var gm = scene.game_manager
	var base: Vector2 = scene.game_page.position
	_check(not fx.is_active() and scene.game_page.position == base, "开局时游戏页在布局基准位置")

	var Pat = CardPatternsScript.CardPattern
	var before: int = fx.shake_count()

	gm.table_pattern = Pat.COMPOUND
	scene._play_pattern_sound()
	_check(fx.shake_count() == before, "化合物不抖")
	gm.table_pattern = Pat.ELEMENT
	scene._play_pattern_sound()
	_check(fx.shake_count() == before, "单质不抖")
	gm.table_pattern = -1
	scene._play_pattern_sound()
	_check(fx.shake_count() == before, "空桌不抖")


	gm.table_pattern = Pat.CLAN_BOMB
	scene._play_pattern_sound()
	_check(fx.shake_count() == before + 1, "族炸抖一次（计数 %d → %d）" % [before, fx.shake_count()])
	_check(fx.is_active(), "族炸后补间处于活跃状态")

	# 全链路：音效收口同时也是抖动收口 —— 玩家 / AI / 联机三路都走 _handle_result
	await _wait_done()
	before = fx.shake_count()
	scene.call("_handle_result", 0)
	_check(fx.shake_count() == before + 1, "经 _handle_result(0) 全链路也会抖")
	gm.table_pattern = -1
	await _wait_done()



# ---------------- 3. 幅度与收尾 ----------------
func _test_amplitude_and_settle() -> void:
	var base: Vector2 = scene.game_page.position
	fx.shake()
	var peak: float = 0.0
	var moved: bool = false
	for _i in range(8):
		await process_frame
		var off: Vector2 = scene.game_page.position - base
		peak = maxf(peak, off.length())
		if off != Vector2.ZERO:
			moved = true
	_check(moved, "抖动过程中确实发生了位移")
	_check(peak > 0.5, "位移肉眼可见（峰值 %.2f px）" % peak)
	_check(peak <= fx.SHAKE_AMP + 0.01, "位移幅度不超过 %.0f px（峰值 %.2f）" % [fx.SHAKE_AMP, peak])
	await _wait_done()
	_check(scene.game_page.position == base, "抖动结束后精确回到基准位置")
	_check(not fx.is_active(), "结束后补间句柄已释放")


# ---------------- 4. 重入 ----------------
func _test_reentry() -> void:
	var base: Vector2 = scene.game_page.position
	var before: int = fx.shake_count()
	fx.shake()
	await process_frame
	fx.shake()
	fx.shake()
	_check(fx.shake_count() == before + 1, "连击时只有第一手生效（计数只 +1）")
	var off: Vector2 = scene.game_page.position - base
	_check(off.length() <= fx.SHAKE_AMP + 0.01, "连击不叠加振幅（当前偏移 %.2f px）" % off.length())
	await _wait_done()
	_check(scene.game_page.position == base, "连击结束后仍回到基准位置")


# ---------------- 5. 边界 ----------------
func _test_guards() -> void:
	var before: int = fx.shake_count()
	scene.game_page.visible = false
	fx.shake()
	_check(fx.shake_count() == before, "游戏页不可见时不抖")
	scene.game_page.visible = true

	fx.set_enabled(false)
	_check(not fx.is_enabled(), "set_enabled(false) 生效")
	fx.shake()
	_check(fx.shake_count() == before, "关掉后 shake 是 no-op")
	fx.set_enabled(true)
	fx.shake()
	_check(fx.shake_count() == before + 1, "重新开启后恢复抖动")

	# 抖到一半关掉：必须立刻归零，不能停在偏移上
	var base: Vector2 = scene.game_page.position
	await process_frame
	fx.set_enabled(false)
	_check(scene.game_page.position == base, "中途关闭会立刻归零")
	fx.set_enabled(true)

	# reset 幂等：连续调用不抛、位置不变
	fx.reset()
	fx.reset()
	fx.reset()
	_check(scene.game_page.position == base and not fx.is_active(), "reset() 连调 3 次仍幂等")

	# 非移动端振动是 no-op：不报错、不动画面
	fx.vibrate()
	await process_frame
	_check(scene.game_page.position == base, "桌面平台 vibrate 不动画面")


# ---------------- 7. --no-shake ----------------
func _test_flag_parse() -> void:
	_check(GameUIScript.no_shake_requested(["--no-shake"]), "--no-shake 被识别")
	_check(not GameUIScript.no_shake_requested(["--touch-ui"]), "无关参数不误伤")
	_check(not GameUIScript.no_shake_requested([]), "空参数默认不关")


# ---------------- 6. 切页收尾 ----------------
func _test_page_reset() -> void:
	var base: Vector2 = scene.game_page.position
	fx.shake()
	await process_frame
	scene.call("_on_quit_game")
	await process_frame
	_check(scene.game_page.position == base, "进结算页前抖动归零（不把偏移带进结算页）")
	_check(scene.end_page != null and scene.end_page.visible, "确实进了结算页")

	scene.call("_show_start_page")
	await process_frame
	_check(scene.game_page.position == base, "回主页也保持基准位置")
	_check(not fx.is_active(), "切页后没有遗留的补间")


func _wait_done(max_frames: int = 180) -> void:
	for _i in range(max_frames):
		if not fx.is_active():
			return
		await process_frame

