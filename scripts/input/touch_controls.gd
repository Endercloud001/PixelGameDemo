class_name TouchControls
extends CanvasLayer

signal touch_input(event: InputEvent)

const NO_TOUCH := -1
const IDLE_COLOR := Color(0.09, 0.13, 0.19, 0.62)
const HELD_COLOR := Color(0.21, 0.32, 0.43, 0.82)
const MARK_COLOR := Color(0.92, 0.96, 1.0, 0.78)

@export var layout: TouchControlLayout
@export var player: Player

const PauseView = preload("res://scripts/ui/pause_menu_view.gd")

var _pause_menu: PauseView
var _hud: HealthHud
var _paused_here := false
var _has_run := false
var _pause_finger := NO_TOUCH
var _stick_center := Vector2.ZERO
var _source: DeviceInputSource
var _active_touches: Dictionary = {}
var _move_touch := NO_TOUCH
var _jump_touch := NO_TOUCH
var _attack_touch := NO_TOUCH
var _stick_offset := Vector2.ZERO
var _direction_axis := 0.0
var _gameplay_enabled := true
var _touchscreen_available := false
var _danger_cues: TouchDangerCues

## 入树后再读取带脚本的备选布局，避免在脚本注册前缓存为普通 Resource。
@onready var _direction_layout := load("res://scenes/ui/touch_direction_layout.tres") as TouchControlLayout
@onready var _visual: Node2D = $Visual
@onready var _settings: TouchSettings = $Settings


func _ready() -> void:
	_touchscreen_available = DisplayServer.is_touchscreen_available()
	var room := get_parent() as BattleRoom
	if room != null:
		_danger_cues = TouchDangerCues.new()
		_danger_cues.name = "DangerCues"
		_danger_cues.room = room
		add_child(_danger_cues)
	_visual.draw.connect(_draw_controls)
	_settings.preferences_changed.connect(_apply_preferences)
	_settings.menu_toggled.connect(_on_menu_toggled)
	_setup_pause()
	_apply_preferences()
	_sync_visibility()
	if player != null:
		player.last_stand_triggered.connect(_settings.trigger_haptic.bind(32))
		var combat := get_node_or_null("../RoomCombat") as RoomCombat
		if combat != null:
			combat.contact_damage_dealt.connect(func(_amount): _settings.trigger_haptic(18))
			combat.enemy_hit.connect(func(_damage, _direction, lethal):
				if lethal:
					_settings.trigger_haptic(12)
			)
		player.input_source_changed.connect(_bind_input_source)
		_bind_input_source(player.get_input_source())


func _setup_pause() -> void:
	_hud = get_node_or_null("../HealthHud") as HealthHud
	if _hud == null:
		return
	_pause_menu = PauseView.new()
	add_child(_pause_menu)
	_hud.pause_requested.connect(_toggle_pause)
	_pause_menu.resume_requested.connect(_toggle_pause)
	_pause_menu.settings_requested.connect(_settings.open_menu)
	var host := get_parent()
	while host != null and not host.has_method("get_run_state"):
		host = host.get_parent()
	if host == null:
		_pause_menu.get_node("Choices/Title").disabled = true
		return
	_has_run = true
	var state: RunState = host.get_run_state()
	var start := state.floor_index * RouteGenerator.NODES_PER_FLOOR
	_hud.set_currency(state.currency)
	_hud.set_weapon(state.weapon_id)
	_hud.set_route_progress(host.get_route().slice(start, start + RouteGenerator.NODES_PER_FLOOR), state.node_index)
	_pause_menu.set_marks(state.positive_marks, state.negative_marks)
	_pause_menu.return_to_title_requested.connect(Callable(host, "_show_title"))
	_settings.get_node("Open").hide()


func _toggle_pause() -> void:
	if not _gameplay_enabled or _settings.is_menu_open():
		return
	if not _paused_here and (get_tree().paused or not get_parent().can_process()):
		return
	_paused_here = not _paused_here
	get_tree().paused = _paused_here
	_active_touches.clear()
	_clear_captures()
	if _paused_here:
		_pause_menu.open()
	else:
		_pause_menu.close()
	_sync_attack_availability()
	_sync_visibility()


func _bind_input_source(source: InputSource) -> void:
	if _source != null:
		_source.clear_touch_state()
	_source = source as DeviceInputSource
	_sync_attack_availability()
	_publish()


## 含未分配给摇杆或按钮的触点，暂停操作时也可用于识别长按手势。
func get_active_touch_count() -> int:
	return _active_touches.size()


## 调试面板可停用玩法控件，同时继续追踪触点。恢复后只捕获新按下的触点。
func set_gameplay_enabled(enabled: bool) -> void:
	_gameplay_enabled = enabled
	if not enabled:
		_settings.close_menu()
		_clear_captures()
	_sync_attack_availability()
	_sync_visibility()


func get_active_layout() -> TouchControlLayout:
	return _direction_layout if _settings.direction_buttons else layout


func _apply_preferences() -> void:
	_visual.modulate.a = _settings.button_opacity
	if _pause_menu != null:
		_pause_menu.theme = _settings.theme
		_hud.set_ui_theme(_settings.theme)
	if player != null:
		player.fixed_jump_height = _settings.fixed_jump_height
		player.aim_mode = _settings.aim_mode
	_clear_captures()


func _on_menu_toggled() -> void:
	if _has_run:
		_settings.get_node("Open").hide()
	if _paused_here:
		if _settings.is_menu_open():
			_pause_menu.close()
		else:
			_pause_menu.open()
	_clear_captures()
	_sync_attack_availability()
	_sync_visibility()


func _sync_attack_availability() -> void:
	if _source != null:
		_source.set_attack_enabled(_gameplay_enabled and not _paused_here and not _settings.is_menu_open())
	if is_instance_valid(player) and (not _gameplay_enabled or _paused_here or _settings.is_menu_open()):
		player.cancel_attack_input()


func _sync_visibility() -> void:
	_settings.visible = _gameplay_enabled and (not _paused_here or _settings.is_menu_open())
	_visual.visible = _settings.visible and _touchscreen_available and not _settings.is_menu_open()
	if _danger_cues != null:
		_danger_cues.visible = _visual.visible


func _input(event: InputEvent) -> void:
	if _gameplay_enabled and _pause_menu != null and event.is_action_pressed("ui_cancel"):
		if _settings.is_menu_open():
			_settings.close_menu()
		elif _paused_here:
			_pause_menu.resume_requested.emit()
		else:
			_hud.pause_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if _source != null:
		_source.observe_release(event)
		if event is InputEventMouseButton and event.is_action_pressed("attack_mouse"):
			var mouse_point: Vector2 = get_final_transform().affine_inverse() * event.position
			if _settings.blocks_mouse_attack(mouse_point) or _hits_pause(mouse_point):
				_source.mouse_attack_requires_release = true
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	# Window 已处理整数缩放与黑边，这里只把视口坐标换成控件画布坐标。
	var point: Vector2 = get_final_transform().affine_inverse() * event.position
	if _pause_menu != null and _gameplay_enabled and not _settings.is_menu_open():
		if event is InputEventScreenTouch:
			if event.pressed and _hits_pause(point):
				_pause_finger = event.index
				get_viewport().set_input_as_handled()
				return
			if not event.pressed and event.index == _pause_finger:
				_pause_finger = NO_TOUCH
				get_viewport().set_input_as_handled()
				if not event.canceled and _hits_pause(point):
					_hud.pause_requested.emit()
				return
		if _pause_menu.visible:
			get_viewport().set_input_as_handled()
			_pause_menu.handle_touch(event, point)
			return
	if _settings.visible and (_active_touches.is_empty() or _settings.is_menu_open()) \
			and _settings.handle_touch(event, point):
		if event is InputEventScreenTouch and (event.canceled or not event.pressed):
			_active_touches.erase(event.index)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.canceled or not event.pressed:
			if not _active_touches.has(event.index):
				return
			_release_touch(event.index, event.canceled)
		elif get_viewport().get_visible_rect().has_point(event.position):
			_press_touch(event.index, point)
		else:
			return
		touch_input.emit(event)
	elif event is InputEventScreenDrag and _active_touches.has(event.index):
		if event.index == _move_touch:
			_update_movement(point)
		touch_input.emit(event)


func _hits_pause(point: Vector2) -> bool:
	return _hud != null and _hud.get_node("Bar/Pause").get_global_rect().has_point(point)


func _press_touch(index: int, point: Vector2) -> void:
	if _active_touches.has(index):
		return
	_active_touches[index] = true
	_touchscreen_available = true
	_sync_visibility()
	if not _gameplay_enabled or _settings.is_menu_open():
		return
	var active_layout := get_active_layout()
	if _move_touch == NO_TOUCH and _hits_movement(point, active_layout):
		_move_touch = index
		_stick_center = point if _settings.dynamic_joystick else active_layout.joystick_center
		_update_movement(point)
	elif _jump_touch == NO_TOUCH and active_layout.jump_button.has_point(point):
		_jump_touch = index
		_publish()
	elif _attack_touch == NO_TOUCH and active_layout.attack_button.has_point(point):
		_attack_touch = index
		_publish()


func _hits_movement(point: Vector2, active_layout: TouchControlLayout) -> bool:
	if active_layout.uses_direction_buttons():
		return active_layout.move_left_button.has_point(point) or active_layout.move_right_button.has_point(point)
	if _settings.dynamic_joystick:
		return Rect2(0, 180, 320, 180).has_point(point)
	return point.distance_to(active_layout.joystick_center) <= active_layout.joystick_radius


func _update_movement(point: Vector2) -> void:
	var active_layout := get_active_layout()
	if active_layout.uses_direction_buttons():
		_direction_axis = float(active_layout.move_right_button.has_point(point)) - float(active_layout.move_left_button.has_point(point))
	else:
		var offset := point - _stick_center
		_stick_offset = (offset / active_layout.joystick_radius).limit_length()
		if _settings.dynamic_joystick:
			_stick_center = point - _stick_offset * active_layout.joystick_radius
	_publish()


func _release_touch(index: int, canceled: bool) -> void:
	if not _active_touches.erase(index):
		return
	if canceled and _source != null:
		_source.cancel_touch_press(index == _jump_touch, index == _attack_touch)
	if index == _move_touch:
		_move_touch = NO_TOUCH
		_stick_offset = Vector2.ZERO
		_direction_axis = 0.0
	elif index == _jump_touch:
		_jump_touch = NO_TOUCH
	elif index == _attack_touch:
		_attack_touch = NO_TOUCH
	_publish()


func _clear_captures() -> void:
	_move_touch = NO_TOUCH
	_jump_touch = NO_TOUCH
	_attack_touch = NO_TOUCH
	_stick_offset = Vector2.ZERO
	_direction_axis = 0.0
	_update_cue_occlusion()
	if _source != null:
		_source.clear_touch_state()
	if is_node_ready():
		_visual.queue_redraw()


func _publish() -> void:
	_update_cue_occlusion()
	if _source != null:
		var strength := _stick_offset.length()
		var axis := _direction_axis
		if strength > layout.joystick_deadzone and not is_equal_approx(strength, layout.joystick_deadzone):
			var scaled := inverse_lerp(layout.joystick_deadzone, 1.0, strength)
			axis = _stick_offset.x / strength * scaled
		_source.set_touch_state(axis, _jump_touch != NO_TOUCH, _attack_touch != NO_TOUCH)
	if is_node_ready():
		_visual.queue_redraw()


func _update_cue_occlusion() -> void:
	if _danger_cues == null:
		return
	_danger_cues.stick_occlusion = Rect2()
	if _move_touch != NO_TOUCH and _settings.dynamic_joystick and not _settings.direction_buttons:
		var margin := Vector2.ONE * (layout.joystick_radius + 2.0)
		_danger_cues.stick_occlusion = Rect2(_stick_center - margin, margin * 2.0)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_active_touches.clear()
			_pause_finger = NO_TOUCH
			_clear_captures()
			if is_instance_valid(_settings):
				_settings.reset_touch()


func _exit_tree() -> void:
	if _paused_here:
		get_tree().paused = false
		_paused_here = false
	if is_instance_valid(player) and player.input_source_changed.is_connected(_bind_input_source):
		player.input_source_changed.disconnect(_bind_input_source)
	_active_touches.clear()
	_clear_captures()
	_source = null


func _draw_controls() -> void:
	var active_layout := get_active_layout()
	if active_layout.uses_direction_buttons():
		_draw_direction(active_layout.move_left_button, -1.0)
		_draw_direction(active_layout.move_right_button, 1.0)
	else:
		var center := active_layout.joystick_center if _move_touch == NO_TOUCH else _stick_center
		var radius := active_layout.joystick_radius
		_visual.draw_circle(center, radius, IDLE_COLOR if _move_touch == NO_TOUCH else HELD_COLOR)
		_visual.draw_circle((center + _stick_offset * radius * 0.65).round(), roundf(radius * 0.28), MARK_COLOR)
	_draw_button(active_layout.jump_button, _jump_touch != NO_TOUCH)
	_draw_button(active_layout.attack_button, _attack_touch != NO_TOUCH)

	var jump := active_layout.jump_button.get_center()
	_visual.draw_polyline(PackedVector2Array([
		jump + Vector2(-14, 2), jump + Vector2(0, -12), jump + Vector2(14, 2),
	]), MARK_COLOR, 4.0)
	_visual.draw_line(jump + Vector2(0, -12), jump + Vector2(0, 16), MARK_COLOR, 4.0)

	var attack := active_layout.attack_button.get_center()
	_visual.draw_line(attack + Vector2(-14, 14), attack + Vector2(14, -14), MARK_COLOR, 6.0)
	_visual.draw_line(attack + Vector2(-16, -2), attack + Vector2(2, 16), MARK_COLOR, 4.0)


func _draw_direction(rect: Rect2, direction: float) -> void:
	_draw_button(rect, _direction_axis == direction)
	var center := rect.get_center()
	_visual.draw_polyline(PackedVector2Array([
		center + Vector2(-8.0 * direction, -14.0),
		center + Vector2(8.0 * direction, 0.0),
		center + Vector2(-8.0 * direction, 14.0),
	]), MARK_COLOR, 4.0)


func _draw_button(rect: Rect2, held: bool) -> void:
	_visual.draw_rect(rect, HELD_COLOR if held else IDLE_COLOR)
	_visual.draw_rect(rect, MARK_COLOR, false, 2.0)
