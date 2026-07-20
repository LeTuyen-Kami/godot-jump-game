extends CharacterBody2D

const WebBridge = preload("res://web_event_bridge.gd")
const GRAVITY = 1200.0
const MIN_JUMP_ARC_HEIGHT = 32.0

var is_jumping = false
var target_position: Vector2
var _animation_player: AnimationPlayer
var _animated_sprite: AnimatedSprite2D
var _jump_sound_player: AudioStreamPlayer2D
var _falling_sound_player: AudioStreamPlayer2D
var _has_jump_target := false
var _target_platform_y: float = INF
var _target_platform: Node2D
var _hold_fall_token := 0
var _default_z_index := 0
var _is_break_falling := false
var _break_fall_z_index := 0
var _has_break_fall_z_index := false
var _idle_time := 0.0
var _started_at_msec := 0
var _score := 0
var _jump_count := 0
var _land_count := 0
var _highest_platform_type := 0
var _highest_platform_type_name := "red"
var _last_platform := {}
var _external_context := {}
var _result_sent := false
var _pending_initial_params := {}
var _is_initial_hold := false
var _initial_hold_token := 0
var _is_decision_hold := false
var _is_dying := false
var _fall_sound_played := false

@export_range(32.0, 600.0, 1.0) var jump_arc_height: float = 180.0
@export var animation_player_path: NodePath
@export var jump_sound_player_path: NodePath
@export var falling_sound_player_path: NodePath
@export var start_jump_animation_name: StringName = &"start_jump"
@export var jump_animation_name: StringName = &"jump"
@export var land_animation_name: StringName = &"land"
@export var idle_animation_name: StringName = &"idle"
@export var fail_animation_name: StringName = &"fail"
@export_range(0.0, 200.0, 1.0) var land_y_tolerance: float = 120.0
@export_range(0.0, 120.0, 1.0) var landing_snap_distance: float = 24.0
@export_range(0.0, 120.0, 1.0) var platform_y_offset: float = 40.0
@export var normal_z_index: int = 4096
@export var falling_depth_z_offset: int = 0
@export var sprite_faces_left_by_default: bool = true
@export_range(0.5, 30.0, 0.1) var next_platform_hint_delay: float = 10.0
@export_range(1.0, 30.0, 0.5) var initial_hold_timeout: float = 8.0
@export var debug_apply_init_on_ready: bool = false
@export_range(0, 2, 1) var debug_initial_position: int = 1
@export_range(0, 4, 1) var debug_initial_level: int = 0

func _ready():
	# bắt đầu rơi từ trên
	add_to_group("player")
	_started_at_msec = Time.get_ticks_msec()
	_default_z_index = normal_z_index
	z_index = _default_z_index
	velocity.y = 200
	if not animation_player_path.is_empty():
		_animation_player = get_node_or_null(animation_player_path)
	if _animation_player == null:
		_animation_player = get_node_or_null("AnimationPlayer")
	_animated_sprite = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if _animated_sprite != null and not _animated_sprite.animation_finished.is_connected(_on_sprite_animation_finished):
		_animated_sprite.animation_finished.connect(_on_sprite_animation_finished)
	_jump_sound_player = _get_sound_player(jump_sound_player_path, "JumpSound")
	_falling_sound_player = _get_sound_player(falling_sound_player_path, "FallingSound")
	_setup_web_init_listener()
	WebBridge.post_event("game_ready", {
		"position": _vector_to_payload(global_position),
		"result": _get_result_payload()
	})
	WebBridge.request_init()
	_play_anim(idle_animation_name)
	if debug_apply_init_on_ready:
		apply_web_init_params({
			"initial": {
				"position": debug_initial_position,
				"level": debug_initial_level
			}
		})

# func _physics_process(delta):
# 	# gravity
# 	if not is_on_floor():
# 		velocity.y += GRAVITY * delta

# 	move_and_slide()

# 	# nếu rơi xuống dưới → thua
# 	if position.y > 1200:
# 		die()

func _physics_process(delta):
	if _is_decision_hold:
		return
	if _is_initial_hold:
		_update_idle_hint(delta)
		return

	if _is_break_falling:
		_update_falling_depth_z_index()

	# Trọng lực
	if not is_on_floor():
		velocity.y += GRAVITY * delta

	move_and_slide()

	if _is_break_falling:
		_update_falling_depth_z_index()

	_update_idle_hint(delta)

	# Khi đã qua đỉnh nhảy và đủ gần mục tiêu, ép đáp để tránh hụt platform.
	if is_jumping and _has_jump_target and velocity.y >= 0.0:
		var passed_target_height := global_position.y >= target_position.y
		var close_enough := global_position.distance_to(target_position) <= landing_snap_distance
		if passed_target_height or close_enough:
			if _target_platform != null and _target_platform.has_method("complete_player_landing"):
				_target_platform.complete_player_landing(self)
			else:
				land_on_platform(_target_platform_y)

	# Nếu rơi xuống dưới → thua
	if position.y > 1200:
		die()

func jump_to_platform(platform: Node2D):
	if platform == null:
		return
	_is_break_falling = false
	_is_initial_hold = false
	_is_decision_hold = false
	_break_fall_z_index = 0
	_has_break_fall_z_index = false
	_fall_sound_played = false
	z_index = _default_z_index
	_reset_idle_hint()
	set_physics_process(true)
	_target_platform = platform
	_jump_count += 1
	WebBridge.post_event("player_jump_start", {
		"target_platform": _node_to_payload(platform),
		"from": _vector_to_payload(global_position),
		"to": _vector_to_payload(_get_land_position_for_platform(platform)),
		"jump_count": _jump_count
	})
	jump_to(_get_land_position_for_platform(platform), platform.global_position.y)

func is_target_platform(platform: Node2D) -> bool:
	return _target_platform == null or platform == _target_platform

func jump_to(pos: Vector2, platform_y: float = INF):
	_is_break_falling = false
	_is_initial_hold = false
	_is_decision_hold = false
	_break_fall_z_index = 0
	_has_break_fall_z_index = false
	_fall_sound_played = false
	z_index = _default_z_index
	_reset_idle_hint()
	set_physics_process(true)
	is_jumping = true
	target_position = pos
	_has_jump_target = true
	_target_platform_y = platform_y if is_finite(platform_y) else pos.y + platform_y_offset

	var start_position := global_position
	var delta := target_position - start_position
	_face_jump_direction(delta.x)
	var desired_peak: float = maxf(jump_arc_height, MIN_JUMP_ARC_HEIGHT)
	# Y xuống là dương, nên để luôn vượt qua mục tiêu cần dựa vào -delta.y (độ cao đi lên).
	var required_peak: float = maxf(MIN_JUMP_ARC_HEIGHT, -delta.y + MIN_JUMP_ARC_HEIGHT)
	var peak_height: float = maxf(desired_peak, required_peak)
	var initial_up_speed := sqrt(2.0 * GRAVITY * peak_height)

	var time_up := initial_up_speed / GRAVITY
	var drop_height := maxf(MIN_JUMP_ARC_HEIGHT, peak_height + delta.y)
	var time_down := sqrt((2.0 * drop_height) / GRAVITY)
	var flight_time := maxf(0.1, time_up + time_down)
	if flight_time <= 0.0:
		flight_time = 0.1

	velocity.y = - initial_up_speed
	velocity.x = delta.x / flight_time
	if not is_finite(velocity.x):
		velocity.x = 0.0
	if not is_finite(velocity.y):
		velocity.y = - sqrt(2.0 * GRAVITY * desired_peak)
	_play_sound(_jump_sound_player)
	_play_jump_sequence()

func land_on_platform(y_pos):
	# Bỏ qua các lần "land" sai thời điểm (đang bay lên hoặc đã ở dưới platform).
	if velocity.y < 0:
		return
	if global_position.y > y_pos + land_y_tolerance:
		return

	is_jumping = false
	_has_jump_target = false
	_is_break_falling = false
	_break_fall_z_index = 0
	_has_break_fall_z_index = false
	_fall_sound_played = false
	var landed_platform := _target_platform
	_target_platform = null
	velocity = Vector2.ZERO

	# Snap đúng vị trí mục tiêu để không lệch ô theo trục X.
	if landed_platform != null:
		global_position = _get_land_position_for_platform(landed_platform)
	else:
		global_position.x = target_position.x
		global_position.y = y_pos - platform_y_offset
	z_index = _default_z_index
	_play_anim(land_animation_name)

func hold_then_fall(delay: float, fall_z_index: int = 0) -> void:
	_hold_fall_token += 1
	var token := _hold_fall_token
	is_jumping = false
	_has_jump_target = false
	_target_platform = null
	_is_initial_hold = false
	_is_decision_hold = false
	_break_fall_z_index = fall_z_index
	_has_break_fall_z_index = true
	_reset_idle_hint()
	velocity = Vector2.ZERO
	set_physics_process(false)
	await get_tree().create_timer(delay).timeout
	if token != _hold_fall_token:
		return
	_is_break_falling = true
	_update_falling_depth_z_index()
	_play_anim(fail_animation_name)
	_play_fall_sound_once()
	set_physics_process(true)
	velocity.y = maxf(velocity.y, 260.0)

func _update_falling_depth_z_index() -> void:
	if _has_break_fall_z_index:
		z_index = _break_fall_z_index + falling_depth_z_offset
	else:
		z_index = int(round(global_position.y)) + falling_depth_z_offset

func _update_idle_hint(delta: float) -> void:
	if is_jumping or _is_break_falling or velocity.length_squared() > 1.0:
		_reset_idle_hint()
		return

	_idle_time += delta
	if _idle_time >= next_platform_hint_delay:
		_idle_time = 0.0
		_shake_next_platforms()

func _reset_idle_hint() -> void:
	_idle_time = 0.0

func _shake_next_platforms() -> void:
	var current_type := int(get_meta("current_platform_type", 0))
	var current_y := float(get_meta("current_platform_y", INF))
	var next_type := current_type + 1
	WebBridge.post_event("next_platform_hint", {
		"current_type": current_type,
		"next_type": next_type,
		"current_y": current_y
	})
	for platform in get_tree().get_nodes_in_group("platform"):
		if platform != null and platform.has_method("shake_if_next_platform_hint"):
			platform.shake_if_next_platform_hint(next_type, current_y)

func _get_land_position_for_platform(platform: Node2D) -> Vector2:
	var player_anchor := Vector2(_get_landing_anchor_x(), _get_landing_anchor_y())
	var platform_anchor := _get_platform_landing_anchor(platform)
	return platform.global_position + platform_anchor - player_anchor

func _get_landing_anchor_x() -> float:
	var collision_shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision_shape != null:
		return collision_shape.position.x
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null:
		return sprite.position.x
	return 0.0

func _get_landing_anchor_y() -> float:
	var collision_shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision_shape != null:
		var rectangle_shape := collision_shape.shape as RectangleShape2D
		if rectangle_shape != null:
			return collision_shape.position.y + rectangle_shape.size.y * collision_shape.scale.y * 0.5
		return collision_shape.position.y
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null and sprite.texture != null:
		return sprite.position.y + sprite.texture.get_height() * sprite.scale.y * 0.5
	return platform_y_offset

func _get_platform_landing_anchor(platform: Node2D) -> Vector2:
	var collision_shape := platform.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision_shape != null:
		var rectangle_shape := collision_shape.shape as RectangleShape2D
		if rectangle_shape != null:
			return Vector2(
				collision_shape.position.x,
				collision_shape.position.y - rectangle_shape.size.y * collision_shape.scale.y * 0.5
			)
		return collision_shape.position
	return Vector2.ZERO

func die():
	if _is_dying:
		return
	_is_dying = true
	print("Game Over")
	set_physics_process(false)
	velocity = Vector2.ZERO
	_play_anim(fail_animation_name)
	_play_fall_sound_once()
	_post_game_result("game_over")
	WebBridge.post_event("game_over", {
		"position": _vector_to_payload(global_position),
		"result": _get_result_payload()
	})
	var scene_tree := get_tree()
	if _animated_sprite != null and _animated_sprite.animation == fail_animation_name:
		await _animated_sprite.animation_finished
	if scene_tree != null:
		scene_tree.reload_current_scene()

func record_platform_landed(platform: Node2D, reward: int) -> Dictionary:
	_score += reward
	_land_count += 1
	var platform_payload := _node_to_payload(platform)
	platform_payload["reward"] = reward
	_last_platform = platform_payload

	var platform_type := int(platform_payload.get("platform_type", 0))
	if platform_type > _highest_platform_type:
		_highest_platform_type = platform_type
		_highest_platform_type_name = str(platform_payload.get("platform_type_name", _highest_platform_type_name))

	return _get_result_payload()

func _post_game_result(reason: String) -> void:
	if _result_sent:
		return
	_result_sent = true
	WebBridge.post_event("game_result", {
		"reason": reason,
		"result": _get_result_payload()
	})

func _get_result_payload() -> Dictionary:
	return {
		"score": _score,
		"jump_count": _jump_count,
		"land_count": _land_count,
		"highest_platform_type": _highest_platform_type,
		"highest_platform_type_name": _highest_platform_type_name,
		"last_platform": _last_platform,
		"duration_ms": Time.get_ticks_msec() - _started_at_msec,
		"position": _vector_to_payload(global_position),
		"context": _external_context
	}

func _play_anim(anim_name: StringName):
	if anim_name.is_empty():
		return
	if _animated_sprite != null and _animated_sprite.sprite_frames != null and _animated_sprite.sprite_frames.has_animation(anim_name):
		if _animated_sprite.animation != anim_name or not _animated_sprite.is_playing():
			_animated_sprite.play(anim_name)
		return
	if _animation_player == null:
		return
	if _animation_player.has_animation(anim_name):
		_animation_player.play(anim_name)

func _play_jump_sequence() -> void:
	_play_anim(start_jump_animation_name)
	if _animated_sprite == null or _animated_sprite.animation != start_jump_animation_name:
		_play_anim(jump_animation_name)
		return
	var token := _jump_count
	await _animated_sprite.animation_finished
	if token == _jump_count and is_jumping and not _is_break_falling:
		_play_anim(jump_animation_name)

func _on_sprite_animation_finished() -> void:
	if _animated_sprite == null:
		return
	if _animated_sprite.animation == land_animation_name and not is_jumping and not _is_break_falling:
		_play_anim(idle_animation_name)

func _get_sound_player(sound_path: NodePath, fallback_name: String) -> AudioStreamPlayer2D:
	if not sound_path.is_empty():
		return get_node_or_null(sound_path) as AudioStreamPlayer2D
	return get_node_or_null(fallback_name) as AudioStreamPlayer2D

func _play_sound(player: AudioStreamPlayer2D) -> void:
	if player == null:
		return
	player.stop()
	player.play()

func _play_fall_sound_once() -> void:
	if _fall_sound_played:
		return
	_fall_sound_played = true
	_play_sound(_falling_sound_player)

func _face_jump_direction(direction_x: float) -> void:
	if absf(direction_x) < 1.0:
		return
	var should_flip := direction_x > 0.0 if sprite_faces_left_by_default else direction_x < 0.0
	if _animated_sprite != null:
		_animated_sprite.flip_h = should_flip
		return
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null:
		sprite.flip_h = should_flip

func _vector_to_payload(value: Vector2) -> Dictionary:
	return {
		"x": value.x,
		"y": value.y
	}

func _node_to_payload(node: Node2D) -> Dictionary:
	var payload := {
		"name": node.name,
		"instance_id": node.get_instance_id(),
		"position": _vector_to_payload(node.global_position)
	}
	var platform_type_value = node.get("platform_type")
	if platform_type_value != null:
		payload["platform_type"] = int(platform_type_value)
		payload["platform_type_name"] = _platform_type_name(int(platform_type_value))
	var section_value = node.get("section")
	if section_value != null:
		payload["section"] = int(section_value)
	return payload

func _setup_web_init_listener() -> void:
	if not OS.has_feature("web"):
		return
	WebBridge.listen(Callable(self, "_on_web_message"))

func _on_web_message(message: Dictionary) -> void:
	if not (message is Dictionary):
		return
	var event_name := str(message.get("event", message.get("type", "")))
	if event_name == "platform_decision" or event_name == "platform_decision_result":
		_apply_platform_decision_response(message)
	elif event_name == "init" or event_name == "baobo_init":
		apply_web_init_params(message.get("payload", message.get("params", {})))
	elif event_name.is_empty():
		# Host cũ gửi thẳng params không bọc "event" — vẫn hỗ trợ để tương thích ngược.
		apply_web_init_params(message)
	# Các event khác (unlock_audio, ...) không liên quan tới init nên bỏ qua,
	# tránh bị hiểu nhầm thành init params rồi kẹt player ở _is_initial_hold.

func set_platform_decision_hold(enabled: bool) -> void:
	_is_decision_hold = enabled
	if enabled:
		velocity = Vector2.ZERO
		_reset_idle_hint()

func _apply_platform_decision_response(message: Dictionary) -> void:
	var payload = message.get("payload", message.get("params", message))
	if not (payload is Dictionary):
		return
	for platform in get_tree().get_nodes_in_group("platform"):
		if platform != null and platform.has_method("apply_platform_decision_response"):
			if platform.apply_platform_decision_response(payload):
				return

func apply_web_init_params(params: Dictionary) -> void:
	WebBridge.post_event("init_received", {
		"params": params
	})
	if params.has("jump_arc_height"):
		jump_arc_height = clampf(float(params["jump_arc_height"]), 32.0, 600.0)
	if params.has("land_y_tolerance"):
		land_y_tolerance = clampf(float(params["land_y_tolerance"]), 0.0, 200.0)
	if params.has("landing_snap_distance"):
		landing_snap_distance = clampf(float(params["landing_snap_distance"]), 0.0, 120.0)
	if params.has("platform_y_offset"):
		platform_y_offset = clampf(float(params["platform_y_offset"]), 0.0, 120.0)
	if params.has("normal_z_index"):
		normal_z_index = int(params["normal_z_index"])
		_default_z_index = normal_z_index
		if not _is_break_falling:
			z_index = _default_z_index
	if params.has("falling_depth_z_offset"):
		falling_depth_z_offset = int(params["falling_depth_z_offset"])
	if params.has("next_platform_hint_delay"):
		next_platform_hint_delay = clampf(float(params["next_platform_hint_delay"]), 0.5, 30.0)
	if params.get("context") is Dictionary:
		_external_context = params["context"]
	else:
		_external_context = {}
		for key in ["session_id", "user_id", "campaign_id", "request_id"]:
			if params.has(key):
				_external_context[key] = params[key]
	_queue_initial_platform_params(params)
	_apply_platform_web_init_params(params)
	WebBridge.post_event("init_applied", {
		"params": params,
		"result": _get_result_payload()
	})

func _queue_initial_platform_params(params: Dictionary) -> void:
	_pending_initial_params = params
	call_deferred("_apply_pending_initial_platform_params")

func _apply_pending_initial_platform_params() -> void:
	if _pending_initial_params.is_empty():
		return
	await get_tree().process_frame
	_apply_initial_platform_params(_pending_initial_params)

func _apply_initial_platform_params(params: Dictionary) -> void:
	var initial_params := params
	if params.get("initial") is Dictionary:
		initial_params = params["initial"]
	if not initial_params.has("position") and initial_params.has("initial_position"):
		initial_params["position"] = initial_params["initial_position"]
	if not initial_params.has("level") and initial_params.has("initial_level"):
		initial_params["level"] = initial_params["initial_level"]
	if not initial_params.has("position") and not initial_params.has("level"):
		return

	var initial_position := clampi(int(initial_params.get("position", 0)), 0, 2)
	var initial_level := clampi(int(initial_params.get("level", 0)), 0, 4)
	var platform := _find_platform_by_level_and_position(initial_level, initial_position)
	if platform == null:
		WebBridge.post_event("initial_position_missing", {
			"level": initial_level,
			"level_name": _platform_type_name(initial_level),
			"position": initial_position
		})
		return

	is_jumping = false
	_has_jump_target = false
	_is_break_falling = false
	_is_initial_hold = true
	_break_fall_z_index = 0
	_has_break_fall_z_index = false
	_fall_sound_played = false
	_target_platform = null
	velocity = Vector2.ZERO
	global_position = _get_land_position_for_platform(platform)
	z_index = _default_z_index
	set_physics_process(true)
	_start_initial_hold_timeout()
	set_meta("current_platform_type", initial_level)
	set_meta("current_platform_y", platform.global_position.y)
	set_meta("current_platform_section", initial_position)
	set_meta("current_platform_instance_id", platform.get_instance_id())
	_highest_platform_type = initial_level
	_highest_platform_type_name = _platform_type_name(initial_level)
	_last_platform = _node_to_payload(platform)
	_reset_idle_hint()
	if debug_apply_init_on_ready:
		print("Debug initial applied: level=", initial_level, " position=", initial_position, " player=", global_position, " platform=", platform.global_position)
	WebBridge.post_event("initial_position_applied", {
		"level": initial_level,
		"level_name": _platform_type_name(initial_level),
		"position": initial_position,
		"platform": _node_to_payload(platform),
		"result": _get_result_payload()
	})

func _find_platform_by_level_and_position(level: int, position_index: int) -> Node2D:
	var candidates: Array[Node2D] = []
	for platform in get_tree().get_nodes_in_group("platform"):
		if not (platform is Node2D):
			continue
		if int(platform.get("platform_type")) != level:
			continue
		if int(platform.get("section")) != position_index:
			continue
		return platform
	for platform in get_tree().get_nodes_in_group("platform"):
		if not (platform is Node2D):
			continue
		if int(platform.get("platform_type")) == level:
			candidates.append(platform)
	if candidates.is_empty():
		return null
	candidates.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return a.global_position.x < b.global_position.x
	)
	return candidates[clampi(position_index, 0, candidates.size() - 1)]

func _start_initial_hold_timeout() -> void:
	_initial_hold_token += 1
	var token := _initial_hold_token
	await get_tree().create_timer(initial_hold_timeout).timeout
	if token != _initial_hold_token or not _is_initial_hold:
		return
	# Host không gửi lệnh nhảy tiếp theo (tap/platform_decision) trong thời gian chờ
	# -> tự nhả hold để player không kẹt vĩnh viễn ở vị trí init.
	_is_initial_hold = false
	WebBridge.post_event("initial_hold_timeout", {
		"position": _vector_to_payload(global_position)
	})

func _apply_platform_web_init_params(params: Dictionary) -> void:
	var platform_params := params
	if params.get("platform") is Dictionary:
		platform_params = params["platform"]
	for platform in get_tree().get_nodes_in_group("platform"):
		if platform != null and platform.has_method("apply_web_init_params"):
			platform.apply_web_init_params(platform_params)

func _platform_type_name(platform_type: int) -> String:
	match platform_type:
		0:
			return "red"
		1:
			return "bronze"
		2:
			return "silver"
		3:
			return "gold"
		4:
			return "diamon"
		_:
			return "unknown"
