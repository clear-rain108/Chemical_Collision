# 音效层（SFX）实现说明 — D25 / D25.1

> 对应设计：`audio-sfx/SFX_DESIGN.md`（素材侧规范，本仓库外）
> 对应代码：`scripts/ui/Sfx.gd`（音频层）、`scripts/pages/AudioPage.gd`（设置页）、`audio/sfx/*.wav`
> 对应测试：`tests/verify_sfx.gd`（130 条）、`tests/verify_sfx_hooks.gd`（77 条）

---

## 1. 一句话

D25 之前工程是 **100% 静音**（`project.godot` 没有 `[audio]` 段，全工程 0 个 `AudioStreamPlayer`）。
这一版把 8 个程序合成音效接进 UI 层：三条运行时创建的总线、9 个 `AudioStreamPlayer`、
13 处事件钩子、一个开始页小页（静音 / 两条推子 / 试听）、`M` 键快捷静音、`user://settings.cfg` 持久化。

**引擎层零改动**：`GameManager.gd` / `NetSession.gd` / `NetProtocol.gd` / `ActionRouter.gd` 里没有任何音频符号
（`verify_sfx_hooks` S11 会扫源码，往里塞一行 `Sfx` 立刻红）。

---

## 2. 素材

`audio/sfx/` 下 8 个 16-bit PCM / 48 kHz / **单声道** WAV，共 166,432 字节。
全部程序合成，无第三方采样（无版权风险）；参数化生成器在工程外（`audio-sfx/gen_sfx.py`）。

| 文件 | 事件 | 时长 | 峰值 | 总线 | 用法 |
|---|---|---|---|---|---|
| `sfx_click.wav` | 按钮点击 | 0.10s | −3.0 dBFS | UI | 所有走 `_on_button_press_scale` 的按钮；选牌时压 6 dB / 音高 0.92 |
| `sfx_hover.wav` | 悬停 | 0.08s | −9.0 | UI | 按钮 + 手牌共用，60ms 限流 + ±6% 抖动 |
| `sfx_play.wav` | 出牌落桌 | 0.15s | −3.0 | SFX | 幽灵牌起飞同拍 |
| `sfx_compound.wav` | 化合物合成 | 0.20s | −3.0 | SFX | 桌面牌型 = `COMPOUND` |
| `sfx_blast.wav` | 族炸 | 0.80s | −1.5 | SFX | 桌面牌型 = `CLAN_BOMB`；连击走 A/B 抢占 |
| `sfx_turn.wav` | 回合 / 切页 | 0.10s | −8.0 | UI | `note_turn()`；切页再压 6 dB / 音高 0.94 |
| `sfx_error.wav` | 错误操作 | 0.20s | −5.0 | UI | 所有负返回码 / 联机被拒 |
| `sfx_draw.wav` | 抽牌 / 发牌 / 弃牌 | 0.10s | −7.0 | SFX | 抽牌 1.0；弃牌 0.9（往回缩） |

**音量已经烘进素材峰值**（`hover −9 / turn −8 / draw −7 / error −5 / blast −1.5`），
所以代码侧播放器一律 `volume_db = 0`，只在少数地方做「相对压低」（选牌 −6、切页 −6、推子反馈 −12）。
不要在代码里再乘一遍整体音量 —— 否则族炸没气势、悬停会盖过它。

### 2.1 导入设置

导入参数**逐个文件固定为 `compress/mode=0`（PCM）**，不是 Godot 4.7 的默认 QOA：

- 峰值要逐字节可控（音效音量是设计的一部分，不接受有损压缩漂移）；
- headless 测试里不引入 QOA 解码变量；
- 8 个音效共 166 KB，压缩收益（约 40 KB）毫无意义。

`.gitattributes` 里加了 `*.wav binary`，避免 Git 把音频当文本做 EOL 清洗。

> 新增 / 重新生成 wav 后必须跑一次：`godot --headless --path . --import`。
> 少了这一步，`Sfx.gd` 里的 `preload()` 会直接失败（启动即崩，全量测试全红）。

---

## 3. 架构

```
GameUI (_init)
 └─ ui_sfx = SfxScript.new(self)        ← 不引入 autoload：模块只经 _ui 调别的模块
GameUI (_ready)
 └─ ui_sfx.setup()
      ├─ Master + AudioEffectLimiter(ceiling −1 dB)
      ├─ SFX / UI / Music 三条总线（按名字建，幂等）
      ├─ SfxRoot 下 9 个 AudioStreamPlayer
      └─ 读 user://settings.cfg → 三条总线音量 + 静音
```

> **D25.1 起状态归模块**：`_muted` / `_sfx_pct` / `_music_pct` / `_turn_gm|_turn_seat|_turn_count`
> 都在 `Sfx` 自己身上（原本声明在 `GameUI`，但 root 一个都不读写，实机 review 把它们当成了未使用变量）；
> 小页节点 `_page` 同理搬进 `AudioPage`（对外只暴露 `page()`）。
> root 现在只剩 `ui_sfx` / `ui_audio` 两个句柄，`AudioPage` 取值走 `ui_sfx.is_muted()` /
> `sfx_volume()` / `music_volume()`。

**为什么不用 autoload**：工程既有约定是「模块在 `GameUI._init` 里 new、状态留 root」；
autoload 会在 headless 测试里多一份常驻节点、还要额外清理，收益为零。
`verify_sfx_hooks` 会断言 `autoload/Sfx`、`autoload/Audio` 等都不存在。

**为什么不写 `default_bus_layout.tres`**：总线在 `_ensure_bus()` 里按名字创建（`add_bus` + `set_bus_name`
+ `send=Master`），重复调用不新增。好处是：测试进程里反复 `setup()` 不会叠加总线；
也避免资源文件与代码两处定义音量。

### 3.1 总线与电平

| 总线 | 音量公式 | 说明 |
|---|---|---|
| `Master` | 0 dB + Limiter(−1 dB) | 族炸连击不削波 |
| `SFX` | `linear_to_db(sfx_volume)` | 出牌 / 化合物 / 族炸 / 抽牌 |
| `UI` | `linear_to_db(sfx_volume) − 3` | 点击 / 悬停 / 回合 / 错误；单独一条，嫌吵时一推子压掉整层 |
| `Music` | `linear_to_db(music_volume) − 8` | BGM 预留（本期无 BGM，推子在页面上禁用） |

`sfx_volume` / `music_volume` ∈ [0, 1]，默认 0.8 / 0.7，越界值在 `set_*_volume()` 里 clamp。

### 3.2 播放器池

9 个播放器 = 8 个事件 id + 1 个族炸备用道（`blast_b`）。

- 每个 id 一个 `AudioStreamPlayer`，`max_polyphony = 2`（`blast` / `blast_b` 为 1）。
- **族炸抢占**：同一个播放器上没法「一边淡出旧声一边起新声」（`play()` 会直接掐断）。
  所以族炸走 A/B 两条道：新炸来时，旧道 `volume_db → −60 dB`（60ms，`TRANS_QUAD/EASE_IN`）后 `stop()`，
  新炸在另一条道上完整播放。听起来是「叠着炸开」而不是「前一声被掐断」。


---

## 4. 事件映射（13 个钩子）

音频**不撒进 40 个回调**：只在「状态真的变了」的那几行加 1~2 行。

| # | 位置 | 触发 | 播什么 |
|---|---|---|---|
| 1 | `ui/ActionPanel._on_button_hover_scale(btn, entered)` | 按钮悬停进入 | `play_hover()`（开始页与操作面板共用同一个 root 方法，一处接入覆盖全部按钮） |
| 2 | `ui/ActionPanel._on_button_press_scale(btn, down)` | 按钮按下 | `play_click()`（挂 `button_down`：按下就有反馈，不等 `pressed` 回调跑完） |
| 3 | `ui/HandView._set_hover_index(idx)` | 手牌切到某张（`idx >= 0` 且 `_hover_sound_allowed()`） | `play_hover()` |
| 4 | `ui/HandView._on_hand_card_hover(btn, hovered)` | 外部 / 测试注入的悬停入口（同一条守卫） | `play_hover()` |
| 5 | `ui/HandView._apply_card_selection(index)` | 选中 / 取消选中 | `play("click", {gain_db:-6, pitch:0.92})` |
| 6 | `ui/CardMotion._capture_play_fly_in()` | 幽灵牌起飞（`snaps` 非空） | `play_play()` |
| 7 | `ui/CardMotion._fly_discarded_card()` | 弃牌 | `play_draw(0.9)` |
| 8 | `ui/CardMotion._animate_new_hand_cards()` | 整批新牌（`order > 0`） | `play_draw()`（**一次**，不是每张一次） |
| 9 | `game/GameFlow._handle_result(0)` → `GameUI._play_pattern_sound()` | 玩家出牌成功 | 桌面牌型 = `CLAN_BOMB` → `play_blast()`；`COMPOUND` → `play_compound()`；其它不加音 |
| 9b | `game/GameFlow._ai_auto_play()` → `GameUI._play_table_sound()` | **单机 AI 把牌打上桌**（`auto_play()` 收据 `type=="play" and code==0`） | `play_play()` + 牌型音（D25.1 补） |
| 9c | `net/OnlineUI._note_net_event(ev)` → `GameUI._play_table_sound()` | 联机权威事件（每台机器各一次） | `play_play()` + 牌型音 |
| 10 | `game/GameFlow._handle_result(result)` → `result < 0` | 所有负码（−1/−2/−3/−4/−6/−7/−8） | `play_error()` |
| 10b | `GameUI._refuse(msg)`（UI 层 16 处日常拒绝，见 §4.3） | 没选牌 / 牌型不对 / 弃牌张数不对… | `play_error()` + `_show_info(msg)` |
| 11 | `net/OnlineUI._dispatch_result(code)` → 负码尾巴 | 主机当场拒绝 | `play_error()` |
| 12 | `net/OnlineUI._online_on_intent_rejected(seq, code)` | 客人被主机拒绝 | `play_error()` |
| 13 | `ui/PageRouter._fade_in_page(page)` | 页面切换 | `play("turn", {gain_db:-6, pitch:0.94})`；**首个淡入（开机）不出声** |
| 14 | `GameUI._refresh_ui()` 首行 | 换手 | `note_turn(game_manager)`（见 §4.2） |

> 表里 14 行是因为 `_refresh_ui` 那条服务「回合切换」；其余 13 条是单点钩子。

### 4.1 悬停限流 + 抖动

手牌 8 张、鼠标一扫就是 8 次 `mouse_entered` —— 不限流会像卡带。

- **限流键统一是 `"hover"`**：按钮悬停与手牌悬停共用一个键。鼠标从左扫到右时两者是连续事件，
  分两个键就会「按钮响一下、牌再响一下」。
- 窗口 `THROTTLE_MS = 60ms`，按 `Time.get_ticks_msec()` 判（不是帧数：headless 帧率不受限）。
- 每次播放 ±6% 随机音高（`PITCH_JITTER`），避免机械重复。
- 被挡下的次数记在 `stats["throttled"]`，测试直接读。
- **D25.1：点牌不许双响**。悬停是 60ms 轮询状态机（`_update_hand_hover`），按住超过 60ms
  就先把牌抬起并响 `hover`，松手时 `pressed` 再响 `click` —— 实机听感就是「点一张牌响两下」。
  守卫收在 `HandView._hover_sound_allowed()`：触屏档一律不响悬停音（悬停只存在于按住期间，
  而按住本身就是选这张牌）；桌面档只关「按住左键期间」的悬停音。按钮悬停不受影响。

### 4.2 回合切换为什么不用 `turn_count` 单键

`note_turn(gm)` 的令牌是 **(GameManager 实例, `current_player_index`, `turn_count`)**：

- **GM 实例变了**（开新局）→ 只记令牌不出声。开局已有发牌声，不需要再「叮」一下。
- **三者都没变** → 不响。`_refresh_ui` 是热点（AI 连打时每手都调、弹窗关闭也调），
  放 `GameFlow._step_reset` 会变成「点一次按钮叮一下」（那个函数每一手都调）。
- 为什么不用 `turn_count` 单键：`_finish_clan_bomb_chain()` 换手时漏过一次 `turn_count += 1`
  （D23 的坑），单键会漏响；加上行动者双键，至少还能靠换人响一次。

---

### 4.3 错误音什么时候响（D25.1 语义）

实机反馈③「错误音几乎听不到」的根因不是音量，是**触发面太窄**：D25 只在引擎拒绝
（`_handle_result` 负码 / 联机拒绝）时响，而玩家日常踩的是 **UI 层先挡下**的操作。

现在的口径：**点了没成功就响一声**，收口在 `GameUI._refuse(msg)` = `play_error()` + `_show_info(msg)`。

| 会响（`_refuse`，UI 层 16 处） | 不响（刻意的） |
|---|---|
| 没选牌就出牌 / 化合物 | 只读牌的点按（`_hand_read_only`：看牌不是操作） |
| 牌型预检不通过（单质 / 顺序 / 族炸 / 有机物 / 卤族互化 / 化合物价态、张数、Σ≠0） | 引擎返回「需要选牌型」（`result == 1`，这是请玩家继续选，不是失败） |
| 手牌已达上限 / 弃牌张数不对 | 有机物的第二处「打出失败」：它紧跟 `_dispatch_result(result)`，错误音由 `_handle_result` 负责（改 `_refuse` 就双响） |
| 联机：主机拒绝 / 客人被拒 | 自动流程（AI 跳过、轮转、罚抽）—— 那不是玩家的失误 |

`verify_sfx_hooks.gd` S17 会静态扫描这两份源码：这 16 条文案里只要有一条退回裸
`_show_info()` 就红。

---

## 5. 音量 / 静音 / 持久化

| 操作 | 入口 | 落盘 |
|---|---|---|
| 静音 | 开始页「音效 ▸」页内开关、`M` 键（任何页面） | 立刻 |
| 音效音量 | 页内 SpinBox 0~100（step 5） | 关闭页面时统一写 |
| 音乐音量 | 页内 SpinBox（**禁用**，BGM 未接入） | 同上 |

> **D25.1：改完必须回刷小页**。`toggle_mute()` 只改 Sfx 的状态，不动 UI；所以
> `GameUI._toggle_mute_with_hint()` 与 `set_sfx_muted/sfx_volume/music_volume` 三条转发
> 改完都调一次 `_sync_audio_page()`。否则游戏页按 M 静音后，开始页小页的开关 / 提示行 /
> 入口文案还停在旧状态（实机反馈②）。`AudioPage._syncing` 挡住「sync → 回调 → sync」递归。

`user://settings.cfg`：

```ini
[audio]
muted=false
sfx_volume=0.8
music_volume=0.7
```

**只存这三项**。触控开关 / 补充规则 / 对局模式仍然是「活到退出为止」——
那些是开局参数，跟着 `user://` 走反而会出现「上次开了元素限制，这次以为没开」。

读盘容错（`Sfx.load_settings()`）与 `GameManager.set_game_mode_safe` 同口径：

- 文件不存在 / 没有 `[audio]` 段 → 三项全默认，**不报错**；
- `sfx_volume` 不是数字、或不在 0~1 → 退默认 0.8（`5.0` 不会把总线推到 +14 dB）；
- `music_volume` 是字符串 → 退默认 0.7；
- `muted` 不是 bool（比如 `7`）→ 退默认 `false`；
- `set_*_volume()` 内部 `clampf(pct, 0, 1)`；静音走 `AudioServer.set_bus_mute()`，三条总线一起。

---

## 6. UI

**游戏页一律不动**：状态栏 60px、工具行三按钮的几何被 5 套测试锁死。
音频的常驻入口只有两个：

1. **开始页「音效 ▸」**（`AudioEntryBtn`，`(700,598) 170×34`，与「退出程序」同一行右侧 24px 间距，
   已登记进 `START_INTRO_ORDER`）。点开是 `AudioPage`（盖在开始页之上，默认隐藏）：
   - 静音开关（`AudioCard/AudioMuteToggle`）+ 一行随状态改写的说明；
   - 音效推子（`SfxVolumeSpin`）+「试听」按钮（`AudioTestBtn`：点击音 + 化合物钟）；
   - 音乐推子（禁用）+「BGM 未接入」提示；
   - 底部提示行写两条总线的百分比与存档路径。
   入口文案跟着静音走：静音时是「音效 · 静音 ▸」。
2. **`M` 键**（`GameUI._unhandled_input`）：游戏页用 toast 提示，开始页用设置卡下方那行提示。
   用 `_unhandled_input` 而不是 `_input`：`LineEdit` / `SpinBox` 抢到焦点时不会触发，
   正在输入房间端口按 M 不会误静音。

触屏档：`AudioEntryBtn` 与页面内控件都走 `TouchMetrics._apply_touch_sizing()`（补到 48 高、字号 +2），
小页节点（`ui_audio.page()`）已加入该函数的页面白名单。

---

## 7. 联机

**每台机器各响一次，不双响**：

| 局面 | 声音从哪来 |
|---|---|
| 单机出牌 | `GameFlow._handle_result(0)` → `_capture_play_fly_in`（落桌）+ `_play_pattern_sound()`（牌型） |
| 单机 AI 出牌 | `GameFlow._ai_auto_play()` → `_play_table_sound()`（落桌 + 牌型）—— D25.1 补 |
| 主机联机出牌 | `ActionRouter.submit()` 当场落子 → `state_applied` → `OnlineUI._note_net_event()` |
| 客人出牌 / 远端动作 | 收包重放 → `state_applied` → 同一条 `_note_net_event()` |
| 客人被拒 | `intent_rejected` → `play_error()` |
| 任何人换手 | `_refresh_ui` → `note_turn()` |

`NetSession` / `ActionRouter` 里**没有一行播放代码** —— 音频只搭在权威事件的**回调**上，
所以「主机代打 AI」不会在客人机上炸两遍：客人只收到一次 `state_applied`。

`_note_net_event(ev)` 只看事件类型与落子后的桌面牌型：

- `type == "play"` → 落桌音 + `CLAN_BOMB`/`COMPOUND` 补音；
- `type == "compound_ruling"` 且 `approved` → 同上（投票认定也是真落子）；
- `approved == false`（驳回 / 超时）→ 不响，罚抽的纸声由「手牌新增」自然触发。


---

## 8. 测试

| 套 | 条数 | 覆盖 |
|---|---|---|
| `verify_sfx.gd` | 130 | S0 素材（存在 / 16-bit PCM / 48 kHz / 单声道 / 时长对表）；S1 总线 + Limiter + 幂等 + 音量映射 + 9 个播放器归属；S2 播放入口与记账；S3 悬停限流 + 抖动；S4 族炸 A/B 抢占；S5 静音与推子（含越界 clamp） |
| `verify_sfx_hooks.gd` | 118 | S6 按钮（含「开始按钮真的接在信号上」）；S7 手牌悬停 / 选牌；S8 出牌 / 抽牌 / 弃牌 / 族炸 / 化合物 / 错误；S9 切页；S12 音效小页（入口几何 / 开关 / 推子 / 试听 / 关闭落盘）；S10 持久化（往返 + 脏值 + 还原玩家文件）；S11 边界（引擎零音频符号 / `state_hash` 不变 / 快照无音频字段 / 无 autoload）；**S13 AI 结果音；S14 M 键与小页同步；S15 一次点牌一声；S16 `_refuse()`；S17 拒绝文案静态扫描** |

跑法：

```bash
godot --headless --path . --script tools/run_tests.gd -- verify_sfx verify_sfx_hooks
godot --headless --path . --script tools/run_tests.gd          # 全量 56 套
```

### 8.1 负向自检（跑完立刻还原）

| 改什么 | 应该红在哪 |
|---|---|
| `Sfx.THROTTLE_MS` 改 `0` | `verify_sfx` S3「60ms 内第二次悬停被限流」 |
| 删掉 `GameFlow._handle_result` 里的 `play_error()` | `verify_sfx_hooks` S8「非法出牌 → 错误音一声」 |
| 往 `GameManager.gd` 里塞一行含 `Sfx` 的代码 | `verify_sfx_hooks` S11「GameManager.gd 不含音频符号」 |
| `HandView._hover_sound_allowed()` 直接 `return true` | `verify_sfx_hooks` S15「触屏按住抬牌不响悬停」（实测 plays=1） |
| 删掉 `GameFlow._ai_auto_play()` 里的 `_play_table_sound()` | `verify_sfx_hooks` S13「AI 出牌 → 落桌 / 牌型音」（实测只剩 refresh 的 turn） |
| `_toggle_mute_with_hint()` 去掉 `_sync_audio_page()` | `verify_sfx_hooks` S14「M 键 → 小页开关同步」 |
| 任意一条拒绝文案改回 `_show_info()` | `verify_sfx_hooks` S17 对应那条 |

---

## 9. 本期没做（明确记录，不是遗漏）

- **BGM**：`Music` 总线与推子已经预留（`linear_to_db(music_volume) − 8 dB`），但没有曲目。
  设计文档建议用免版权曲库 + 手动找循环点，程序合成做不到「有旋律可循环」。
- **变体轮换**：每个事件目前单版本。给 出牌 / 点击 / 抽牌 各出 3 个变体随机播会更耐听，
  生成器加种子参数就能批量出。
- **结算 / 获胜 / 接炸链专属音**：设计文档表里没有，值得补，但需要新的素材。
- **按钮音的覆盖面**：只覆盖「连到 `_on_button_hover_scale` / `_on_button_press_scale`」的按钮
  （开始页 + 操作面板）。房间页 / 帮助页 Tab / 投票遮罩的按钮是自定义样式、没走这两个入口；
  要补就在各自 `_mkb` 里加一行 `play_click()`。
- **`_show_end_page` 刻意不接音**：它每帧都会被 `_refresh_ui` 调（游戏结束时），
  接了就是「每帧一响」。

---

## 10. 改音效的流程

1. 在 `audio-sfx/`（工程外）改 `gen_sfx.py` 的参数 → 重新生成；
2. 跑 `qa_sfx.py` 客观质检（时长 / 削波 / 直流 / 首末采样 / 频段）；
3. 把新的 wav 覆盖到 `audio/sfx/`；
4. **确认 `.import` 里 `compress/mode=0`**（Godot 默认会写成 2 = QOA）；
5. `godot --headless --path . --import`；
6. `godot --headless --path . --script tools/run_tests.gd -- verify_sfx verify_sfx_hooks`
   —— 时长表在 `verify_sfx.gd` 的 `EXPECT_LEN` 里，改时长要同步改它（这是有意的：时长是设计约束）。

---

## 11. 排障

| 现象 | 先查 |
|---|---|
| 启动就报 `preload` 失败 | wav 没导入：跑 `--headless --import`，看 `audio/sfx/*.import` 是否存在 |
| 全都没声音 | `user://settings.cfg` 里 `muted=true`？按 `M` 或打开音效页；再查系统音量 |
| 只有部分按钮没声音 | 那颗按钮是不是没走 `_on_button_press_scale`（自定义 `_mkb` 漏接，见 §9） |
| 悬停「卡带」 | `THROTTLE_MS` 被改小了；或两条悬停路径用了不同限流键 |
| 族炸被掐断 | `play_blast()` 的 A/B 道被改成同一个 id（`BLAST_ALT` 不能等于 `"blast"`） |
| 联机双响 | 有人在 `NetSession` / `ActionRouter` 里加了播放（S11 会先红） |
| 音量推子没效果 | 总线名对不上：`AudioServer.get_bus_index("SFX")` 是否 > 0；推子是线性 0~1，不是 dB |
| 退出时 `ObjectDB leaked` | 退出前没 `stop_all()`（测试里有做；真实退出由进程回收，不影响玩家） |
