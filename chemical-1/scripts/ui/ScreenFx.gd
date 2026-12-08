# ============================================================
# scripts/ui/ScreenFx.gd
# 屏幕级反馈（出牌反馈 §E1）：族炸「整页位移」+ 移动端振动。
#
# 为什么动 game_page 而不是加 Camera2D / 截图：GamePage 是整棵游戏画面的父节点，
# 底板 / 席位卡 / 桌面 / 方向环 / 手牌全在它下面 —— 动它一次，全部一起抖，
# 而且不会和「幽灵牌飞行 / 小卡入场」抢同一批节点（那些动的是子节点自己的 position）。
#
# 三条不变量：
#   1. 只写表现量：position 是布局结果，抖完必须归零；绝不进快照 / state_hash；
#   2. 同一时刻只有一条补间：族炸连击时后一手直接放弃，否则两条补间同写 position，
#      收尾很容易停在非零偏移上（页面从此整体歪掉）；
#   3. 音效与位移解耦：声音仍由 Sfx 播，这里只负责「画面怎么动」，
#      --no-shake 可以单独关掉画面反馈而不影响任何音频。
# ============================================================
extends RefCounted

# 6px 是「看得出被炸了一下、又不至于看不清牌面」的折中：
# 手牌宽 95px，6px 位移 ≈ 牌宽的 6%，再大就会让指针落点漂移。
const SHAKE_AMP := 6.0
const SHAKE_MS := 260.0
# 纵向振幅按比例小一些：屏幕上横向可用空间比纵向多，纵向抖大了会撞到状态栏。
const SHAKE_AMP_Y_RATIO := 0.55
# 横向 3 个来回、纵向 4 个来回：两条不同频率的正弦叠加，读起来像震动而不是左右摇晃。
const SHAKE_CYCLES_X := 3.0
const SHAKE_CYCLES_Y := 4.0
const SHAKE_Y_PHASE := 1.2
# Android / iOS 的短振（45ms）：与 HandView 选牌反馈同一量级，不刺手。
const VIBRATE_MS := 45

var _ui = null
var _tween: Tween = null
var _base: Vector2 = Vector2.ZERO        # game_page 的布局基准位置（首次抖动时记录）
var _base_ready: bool = false
var _enabled: bool = true                # --no-shake / 无障碍时关掉
var _count: int = 0                      # 实际抖动次数（测试直读）


func _init(ui) -> void:
	_ui = ui


# 开关（--no-shake）：关掉时立刻归零，避免"关的时候正抖到一半"停在偏移上
func set_enabled(on: bool) -> void:
	_enabled = on
	if not on:
		reset()


func is_enabled() -> bool:
	return _enabled


# 测试用：实际抖动次数（被忽略的调用不计）
func shake_count() -> int:
	return _count


func is_active() -> bool:
	return _tween != null and _tween.is_valid()


# 族炸：整页沿衰减正弦抖一下。
# 参数带默认值而不是常量直读，是为了将来「小炸 / 大炸」能分级（测试也方便传小时长）。
func shake(amp: float = SHAKE_AMP, ms: float = SHAKE_MS) -> void:
	if not _enabled:
		return
	var page: Control = _ui.game_page
	# 结算页 / 开始页期间族炸音照响，但画面不动（那里没有"游戏画面"可抖）
	if page == null or not is_instance_valid(page) or not page.visible:
		return
	if is_active():
		return
	if not _base_ready:
		_base = page.position
		_base_ready = true
	else:
		page.position = _base      # 上一次若被外部改过，先拉回基准再抖
	_count += 1
	var dur: float = maxf(0.01, ms / 1000.0)
	var tw: Tween = _ui.create_tween()
	# 用 tween_method 采样而不是 tween_property 链：
	# 正弦衰减（1-p）比线性来回更像"挨了一下"，也省掉 4 段补间的收尾对不齐。
	tw.tween_method(func(p: float) -> void: _apply_shake(p, amp), 0.0, 1.0, dur)
	tw.tween_callback(_finish_shake)
	_tween = tw


# p = 0..1 的归一化进度：振幅按 (1-p) 衰减，到 1.0 时偏移正好为 0
func _apply_shake(p: float, amp: float) -> void:
	var page: Control = _ui.game_page
	if page == null or not is_instance_valid(page):
		return
	var decay: float = maxf(0.0, 1.0 - p)
	var off := Vector2(
		sin(p * TAU * SHAKE_CYCLES_X) * amp * decay,
		sin(p * TAU * SHAKE_CYCLES_Y + SHAKE_Y_PHASE) * amp * SHAKE_AMP_Y_RATIO * decay)
	page.position = _base + off


# 补间自然结束时只清句柄：此时 p 已到 1、偏移已经是 0，
# 不能在补间自己的回调里 kill 自己（Godot 会警告且可能留下半途状态）。
func _finish_shake() -> void:
	_tween = null


# 移动端短振：桌面平台直接返回（no-op），音效 / 画面都不受影响
func vibrate(ms: int = VIBRATE_MS) -> void:
	if not _enabled:
		return
	if not OS.has_feature("mobile"):
		return
	Input.vibrate_handheld(ms)


# 归零（幂等）：停掉正在跑的补间 + 位置回到基准。
# 切页 / 结算 / 重开一局都调它 —— 页面位置是布局真值，任何残留偏移都会让后续截图对不上。
func reset() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	if not _base_ready:
		return
	var page: Control = _ui.game_page
	if page != null and is_instance_valid(page):
		page.position = _base
