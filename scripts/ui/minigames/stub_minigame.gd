class_name StubMinigame
extends MinigamePanel

## 最小测试用桩小游戏：只为验证 `event_choice → 小游戏 → 顶档二选一 → event_result`
## 的原子事务链路，不面向玩家内容。
##
## 面板按 `session.tiers` 的 `min_score` 各给一个结算按钮，方便集成测试在不做真实棋盘的前提下
## 命中保底/中档/顶档；真实小游戏（T4a/T4b 的 5 款）实现同一 `MinigamePanel` 接口。

const BUTTON_SIZE := Vector2(150, 36)
const BUTTON_TOP := 8.0
const BUTTON_STEP := 44.0


func _build() -> void:
	name = "StubMinigame"
	size = Vector2(480, 150)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hint := Label.new()
	hint.name = "Hint"
	hint.position = Vector2(0, 0)
	hint.size = Vector2(480, 20)
	hint.text = "测试桩（谜题种子 %d）" % session.puzzle_seed
	UiFont.apply(hint)
	add_child(hint)
	for index in session.tiers.size():
		var tier: Dictionary = session.tiers[index]
		var button := Button.new()
		button.name = "Tier%d" % index
		button.position = Vector2((index % 3) * 156.0, BUTTON_TOP + floorf(index / 3.0) * BUTTON_STEP)
		button.size = BUTTON_SIZE
		button.text = "结算 %d 分" % int(tier.get("min_score", 0))
		button.pressed.connect(finish.bind(int(tier.get("min_score", 0))))
		UiFont.apply(button)
		add_child(button)
