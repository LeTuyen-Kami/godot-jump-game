@tool
extends StaticBody2D

const WebBridge = preload("res://web_event_bridge.gd")

@export var reward = 100

enum Type {RED, BRONZE, SILVER, GOLD, DIAMON}
enum Section {LEFT, CENTER, RIGHT}

@export var platform_type: Type = Type.RED:
	set(value):
		platform_type = value
		# Tự động cập nhật giao diện khi bạn đổi loại trong Inspector
		if is_inside_tree():
			_update_platform()

@export var section: Section = Section.CENTER:
	set(value):
		section = value
		if is_inside_tree():
			_update_platform()

# Kéo thả texture vào đây từ Inspector
@export var red_texture: Texture2D
@export var bronze_texture: Texture2D
@export var silver_texture: Texture2D
@export var gold_texture: Texture2D
@export var diamon_texture: Texture2D

# Texture tách theo left/center/right (nếu không gán thì fallback về texture cũ phía trên)
@export var red_left_texture: Texture2D
@export var red_center_texture: Texture2D
@export var red_right_texture: Texture2D

@export var bronze_left_texture: Texture2D
@export var bronze_center_texture: Texture2D
@export var bronze_right_texture: Texture2D

@export var silver_left_texture: Texture2D
@export var silver_center_texture: Texture2D
@export var silver_right_texture: Texture2D

@export var gold_left_texture: Texture2D
@export var gold_center_texture: Texture2D
@export var gold_right_texture: Texture2D

@export var diamon_left_texture: Texture2D
@export var diamon_center_texture: Texture2D
@export var diamon_right_texture: Texture2D
@export_range(1.0, 300.0, 1.0) var min_jump_vertical_distance: float = 8.0
@export var enable_touch_feedback: bool = true
@export_range(0.8, 1.0, 0.01) var touch_scale_factor: float = 0.93
@export_range(0.03, 0.25, 0.01) var touch_feedback_duration: float = 0.08
@export var touch_tint: Color = Color(0.85, 0.95, 1.0, 1.0)
@export_range(0.0, 200.0, 1.0) var land_y_tolerance: float = 120.0
@export var use_one_way_collision: bool = true
@export_range(0.0, 32.0, 0.1) var one_way_collision_margin: float = 1.0
@export_range(0.0, 5.0, 0.1) var start_collision_delay: float = 1.0
@export_range(0.0, 1.0, 0.01) var break_fall_chance: float = 0.5
@export_range(0.0, 1.0, 0.01) var break_player_fall_delay: float = 0.35
@export_range(0.05, 1.0, 0.01) var break_visual_duration: float = 0.45
@export var use_external_platform_decision: bool = true
@export_range(1.0, 30.0, 0.5) var platform_decision_timeout: float = 10.0
@export var depth_z_offset: int = 0
@export_range(0.0, 20.0, 0.5) var hint_shake_distance: float = 8.0
@export_range(0.05, 1.0, 0.01) var hint_shake_duration: float = 0.36

var score_values = {
	Type.RED: 1,
	Type.BRONZE: 2,
	Type.SILVER: 3,
	Type.GOLD: 4,
	Type.DIAMON: 5
}

var type_names = {
	Type.RED: "red",
	Type.BRONZE: "bronze",
	Type.SILVER: "silver",
	Type.GOLD: "gold",
	Type.DIAMON: "diamon"
}

var _default_collision_layer := 0
var _default_collision_mask := 0
static var _start_drop_completed := false
static var _fall_sequence_active := false
static var _decision_pending := false
var _touch_tween: Tween
var _hint_shake_tween: Tween
var _sprite_base_scale: Vector2 = Vector2.ONE
var _sprite_base_position: Vector2 = Vector2.ZERO
var _is_broken := false
var _pending_decision_id := ""
var _pending_decision_player: CharacterBody2D
var _pending_decision_landed := false
var _pending_decision_has_response := false
var _pending_decision_allowed := false
var _pending_decision_payload := {}

func _ready():
	add_to_group("platform")
	_update_depth_z_index()
	if not Engine.is_editor_hint():
		randomize()
		if platform_type == Type.RED:
			_fall_sequence_active = false
			_decision_pending = false
			_start_drop_completed = false
	_default_collision_layer = collision_layer
	_default_collision_mask = collision_mask
	if _default_collision_layer == 0:
		_default_collision_layer = 1
	if _default_collision_mask == 0:
		_default_collision_mask = 1
	_apply_platform_collision_behavior()
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite != null:
		_sprite_base_scale = sprite.scale
		_sprite_base_position = sprite.position
	_update_platform()
	_setup_start_collision_behavior()

func _update_depth_z_index() -> void:
	z_index = int(round(global_position.y)) + depth_z_offset


func _on_area_2d_body_entered(body):
	if _is_broken or _fall_sequence_active:
		return
	if _decision_pending and _pending_decision_id.is_empty():
		return
	if not (body is CharacterBody2D):
		return
	if not body.is_in_group("player"):
		return

	# Chỉ xử lý khi player đang rơi và ở phía trên platform để tránh giật/flicker.
	if body.velocity.y < 0:
		return
	if body.has_method("is_target_platform") and not body.is_target_platform(self):
		return
	# Pivot của player có thể nằm thấp hơn hitbox/feet, nên cần tolerance để không hụt land.
	if body.global_position.y > global_position.y + land_y_tolerance:
		return

	complete_player_landing(body)

func complete_player_landing(body: CharacterBody2D) -> void:
	if body == null:
		return
	if _is_broken:
		return
	if int(body.get_meta("current_platform_instance_id", -1)) == get_instance_id() and not body.is_jumping:
		return

	body.land_on_platform(global_position.y)
	body.set_meta("current_platform_type", int(platform_type))
	body.set_meta("current_platform_y", global_position.y)
	body.set_meta("current_platform_section", int(section))
	body.set_meta("current_platform_instance_id", get_instance_id())
	var result_payload := {}
	if body.has_method("record_platform_landed"):
		result_payload = body.record_platform_landed(self, reward)
	WebBridge.post_event("platform_landed", _platform_event_payload({
		"player_position": _vector_to_payload(body.global_position),
		"reward": reward,
		"result": result_payload
	}))

	# gọi lên Game để cộng điểm
	var game = get_tree().get_first_node_in_group("game")
	if game != null and game.has_method("add_score"):
		game.add_score(reward)

	var should_break := false
	if platform_type != Type.RED and not _uses_external_platform_decision():
		should_break = _should_break_after_landing()

	if platform_type == Type.RED and not _start_drop_completed:
		_start_drop_completed = true
		_play_player_reward_sound(body)
	elif _uses_external_platform_decision():
		_finish_landing_with_external_decision(body, result_payload)
	elif should_break:
		_start_break_sequence(body)
	else:
		_play_player_reward_sound(body)

func _update_platform():
	var texture_by_type_and_section = {
		Type.RED: {
			Section.LEFT: red_left_texture,
			Section.CENTER: red_center_texture,
			Section.RIGHT: red_right_texture
		},
		Type.BRONZE: {
			Section.LEFT: bronze_left_texture,
			Section.CENTER: bronze_center_texture,
			Section.RIGHT: bronze_right_texture
		},
		Type.SILVER: {
			Section.LEFT: silver_left_texture,
			Section.CENTER: silver_center_texture,
			Section.RIGHT: silver_right_texture
		},
		Type.GOLD: {
			Section.LEFT: gold_left_texture,
			Section.CENTER: gold_center_texture,
			Section.RIGHT: gold_right_texture
		},
		Type.DIAMON: {
			Section.LEFT: diamon_left_texture,
			Section.CENTER: diamon_center_texture,
			Section.RIGHT: diamon_right_texture
		}
	}

	var fallback_by_type = {
		Type.RED: red_texture,
		Type.BRONZE: bronze_texture,
		Type.SILVER: silver_texture,
		Type.GOLD: gold_texture,
		Type.DIAMON: diamon_texture
	}

	var selected_texture: Texture2D = null
	if texture_by_type_and_section.has(platform_type):
		var section_textures = texture_by_type_and_section[platform_type]
		if section_textures.has(section):
			selected_texture = section_textures[section]

	# Nếu chưa gán texture theo section thì dùng texture cũ để tránh bị null
	if selected_texture == null:
		selected_texture = fallback_by_type.get(platform_type, null)

	$Sprite2D.texture = selected_texture

# Hàm này để Player gọi khi dẫm lên
func get_points() -> int:
	return score_values[platform_type]

func _setup_start_collision_behavior():
	_set_area_monitoring(true)
	if Engine.is_editor_hint():
		_restore_collision()
		return
	if platform_type == Type.RED:
		_restore_collision()
		return

	_disable_collision()
	await get_tree().create_timer(start_collision_delay).timeout
	_restore_collision()

func _disable_collision():
	collision_layer = 0
	collision_mask = 0

func _restore_collision():
	collision_layer = _default_collision_layer
	collision_mask = _default_collision_mask
	_apply_platform_collision_behavior()

func _apply_platform_collision_behavior():
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null:
		return
	shape.one_way_collision = use_one_way_collision
	shape.one_way_collision_margin = one_way_collision_margin

func _set_area_monitoring(enabled: bool):
	var area = get_node_or_null("Area2D")
	if area != null:
		area.monitoring = enabled
		area.monitorable = enabled
		# Cho phép click ngay cả khi tạm tắt monitoring va chạm lúc đầu game.
		# Nếu không, player spawn sẵn trên RED sẽ khiến BRONZE/SILVER... không click được.
		area.input_pickable = true

func _enable_all_non_red_platform_collisions():
	for platform in get_tree().get_nodes_in_group("platform"):
		if platform == null:
			continue
		if platform == self:
			continue
		if platform.platform_type == Type.RED:
			continue
		platform._restore_collision()
		platform._set_area_monitoring(true)

func _disable_all_platform_collisions():
	for platform in get_tree().get_nodes_in_group("platform"):
		if platform == null:
			continue
		platform._disable_collision()
		platform._set_area_monitoring(false)

func _should_break_after_landing() -> bool:
	if Engine.is_editor_hint():
		return false
	if _fall_sequence_active:
		return false
	if platform_type == Type.RED:
		return false
	if _is_broken:
		return false
	return randf() < break_fall_chance

func _uses_external_platform_decision() -> bool:
	return use_external_platform_decision and OS.has_feature("web")

func _request_platform_decision(player: CharacterBody2D, result_payload: Dictionary = {}, hold_player: bool = false) -> void:
	if not _pending_decision_id.is_empty():
		return
	_decision_pending = true
	_pending_decision_player = player
	_pending_decision_landed = false
	_pending_decision_has_response = false
	_pending_decision_allowed = false
	_pending_decision_payload = {}
	_pending_decision_id = "%s:%s" % [get_instance_id(), Time.get_ticks_msec()]
	if hold_player:
		_disable_all_platform_collisions()
	if hold_player and player != null and player.has_method("set_platform_decision_hold"):
		player.set_platform_decision_hold(true)
	WebBridge.post_event("platform_decision_requested", _platform_event_payload({
		"request_id": _pending_decision_id,
		"player_position": _vector_to_payload(player.global_position) if player != null else {},
		"result": result_payload
	}))
	_start_platform_decision_timeout(_pending_decision_id)

func _finish_landing_with_external_decision(player: CharacterBody2D, result_payload: Dictionary) -> void:
	if _pending_decision_id.is_empty():
		_request_platform_decision(player, result_payload, true)
		return

	_pending_decision_player = player
	_pending_decision_landed = true
	if _pending_decision_has_response:
		_apply_platform_decision(_pending_decision_allowed, _pending_decision_payload)
		return

	_disable_all_platform_collisions()
	if player != null and player.has_method("set_platform_decision_hold"):
		player.set_platform_decision_hold(true)
	WebBridge.post_event("platform_decision_waiting", _platform_event_payload({
		"request_id": _pending_decision_id,
		"player_position": _vector_to_payload(player.global_position) if player != null else {},
		"result": result_payload
	}))

func _start_platform_decision_timeout(request_id: String) -> void:
	await get_tree().create_timer(platform_decision_timeout).timeout
	if _pending_decision_id != request_id:
		return
	_apply_platform_decision(false, {
		"reason": "timeout"
	})

func apply_platform_decision_response(payload: Dictionary) -> bool:
	var request_id := str(payload.get("request_id", ""))
	if request_id != _pending_decision_id:
		return false
	var allowed := bool(payload.get("allowed", payload.get("success", false)))
	_pending_decision_has_response = true
	_pending_decision_allowed = allowed
	_pending_decision_payload = payload
	if _pending_decision_landed:
		_apply_platform_decision(allowed, payload)
	else:
		WebBridge.post_event("platform_decision_received", _platform_event_payload({
			"request_id": request_id,
			"allowed": allowed,
			"decision": payload
		}))
	return true

func _apply_platform_decision(allowed: bool, payload: Dictionary = {}) -> void:
	if _pending_decision_id.is_empty():
		return
	var request_id := _pending_decision_id
	var player := _pending_decision_player
	_pending_decision_id = ""
	_pending_decision_player = null
	_pending_decision_landed = false
	_pending_decision_has_response = false
	_pending_decision_allowed = false
	_pending_decision_payload = {}
	_decision_pending = false
	WebBridge.post_event("platform_decision_applied", _platform_event_payload({
		"request_id": request_id,
		"allowed": allowed,
		"decision": payload
	}))
	if player != null and player.has_method("set_platform_decision_hold"):
		player.set_platform_decision_hold(false)
	if allowed:
		_play_player_reward_sound(player)
		_restore_collision()
		_set_area_monitoring(true)
		_enable_all_non_red_platform_collisions()
		return
	_start_break_sequence(player)

func _play_player_reward_sound(player: CharacterBody2D) -> void:
	if player == null:
		return
	if player.has_method("play_coin_sound"):
		player.play_coin_sound()

func _start_break_sequence(player: CharacterBody2D) -> void:
	_fall_sequence_active = true
	_is_broken = true
	WebBridge.post_event("platform_break", _platform_event_payload({
		"player_position": _vector_to_payload(player.global_position) if player != null else {}
	}))
	_disable_all_platform_collisions()
	_shatter_platform()
	if player != null and player.has_method("hold_then_fall"):
		player.hold_then_fall(break_player_fall_delay, _get_player_break_fall_z_index())

func _get_player_break_fall_z_index() -> int:
	return z_index

func shake_if_next_platform_hint(next_type: int, current_y: float) -> void:
	if _is_broken or _fall_sequence_active:
		return
	if int(platform_type) != next_type:
		return
	if global_position.y >= current_y - min_jump_vertical_distance:
		return
	WebBridge.post_event("platform_hint_shake", _platform_event_payload({
		"next_type": next_type,
		"current_y": current_y
	}))
	_play_hint_shake()

func _play_hint_shake() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return
	if _hint_shake_tween != null and _hint_shake_tween.is_running():
		_hint_shake_tween.kill()
	sprite.position = _sprite_base_position

	var step_duration := maxf(0.01, hint_shake_duration / 6.0)
	var shake_offset := Vector2(hint_shake_distance, 0.0)
	_hint_shake_tween = create_tween()
	_hint_shake_tween.tween_property(sprite, "position", _sprite_base_position + shake_offset, step_duration)
	_hint_shake_tween.tween_property(sprite, "position", _sprite_base_position - shake_offset, step_duration)
	_hint_shake_tween.tween_property(sprite, "position", _sprite_base_position + shake_offset * 0.65, step_duration)
	_hint_shake_tween.tween_property(sprite, "position", _sprite_base_position - shake_offset * 0.65, step_duration)
	_hint_shake_tween.tween_property(sprite, "position", _sprite_base_position + shake_offset * 0.35, step_duration)
	_hint_shake_tween.tween_property(sprite, "position", _sprite_base_position, step_duration)

func _shatter_platform() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return
	if sprite.texture == null:
		sprite.visible = false
		return

	var texture_size := sprite.texture.get_size()
	var columns := 3
	var rows := 2
	var piece_size := Vector2(texture_size.x / columns, texture_size.y / rows)
	sprite.visible = false

	for row in rows:
		for column in columns:
			var piece := Sprite2D.new()
			piece.texture = sprite.texture
			piece.region_enabled = true
			piece.region_rect = Rect2(Vector2(column, row) * piece_size, piece_size)
			piece.centered = true
			piece.scale = sprite.scale
			piece.z_index = sprite.z_index + 1

			var texture_offset := Vector2(
				(column + 0.5) * piece_size.x - texture_size.x * 0.5,
				(row + 0.5) * piece_size.y - texture_size.y * 0.5
			)
			piece.position = sprite.position + texture_offset * sprite.scale
			add_child(piece)

			var direction := Vector2(column - 1, row - 0.5).normalized()
			if direction == Vector2.ZERO:
				direction = Vector2(randf_range(-1.0, 1.0), -1.0).normalized()
			var target_position := piece.position + Vector2(direction.x * randf_range(28.0, 58.0), randf_range(35.0, 85.0))
			var target_rotation := piece.rotation + randf_range(-1.2, 1.2)

			var tween := create_tween()
			tween.set_parallel(true)
			tween.tween_property(piece, "position", target_position, break_visual_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tween.tween_property(piece, "rotation", target_rotation, break_visual_duration)
			tween.tween_property(piece, "modulate:a", 0.0, break_visual_duration)
			tween.finished.connect(piece.queue_free)


func _on_area_2d_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if _is_broken or _fall_sequence_active or _decision_pending:
		return
	if not (event is InputEventMouseButton):
		return


	if not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return

	_play_touch_feedback()
	WebBridge.post_event("platform_click", _platform_event_payload())


	var player = get_tree().get_first_node_in_group("player")
	if player == null:
		player = get_tree().current_scene.get_node_or_null("Player")
	if player == null:
		return

	# Khi mới vào game player đang đứng sẵn ở RED, nên mặc định current_type = RED
	# để click hợp lệ đầu tiên là BRONZE.
	var current_type := int(player.get_meta("current_platform_type", int(Type.RED)))
	var current_y := float(player.get_meta("current_platform_y", INF))
	var next_type := int(platform_type)

	# Chỉ được đi đúng node kế tiếp: RED -> BRONZE -> SILVER -> GOLD -> DIAMON
	if next_type != current_type + 1:
		WebBridge.post_event("platform_click_rejected", _platform_event_payload({
			"reason": "wrong_type",
			"current_type": current_type,
			"next_type": next_type
		}))
		return

	# Không cho đi ngang hàng/cùng cao độ.
	if global_position.y >= current_y - min_jump_vertical_distance:
		WebBridge.post_event("platform_click_rejected", _platform_event_payload({
			"reason": "not_above_current_platform",
			"current_y": current_y
		}))
		return

	WebBridge.post_event("platform_click_accepted", _platform_event_payload({
		"current_type": current_type,
		"current_y": current_y
	}))
	if _uses_external_platform_decision():
		_request_platform_decision(player, {
			"current_type": current_type,
			"current_y": current_y
		}, false)
	if player.has_method("jump_to_platform"):
		player.jump_to_platform(self)
	else:
		player.jump_to(global_position - Vector2(0, 40))

func _play_touch_feedback():
	if not enable_touch_feedback:
		return
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite == null:
		return

	if _touch_tween != null and _touch_tween.is_running():
		_touch_tween.kill()
		sprite.scale = _sprite_base_scale
		sprite.modulate = Color.WHITE

	var base_scale := _sprite_base_scale
	var pressed_scale := base_scale * touch_scale_factor
	var half_duration := maxf(0.01, touch_feedback_duration * 0.5)

	_touch_tween = create_tween()
	_touch_tween.tween_property(sprite, "scale", pressed_scale, half_duration)
	_touch_tween.parallel().tween_property(sprite, "modulate", touch_tint, half_duration)
	_touch_tween.tween_property(sprite, "scale", base_scale, half_duration)
	_touch_tween.parallel().tween_property(sprite, "modulate", Color.WHITE, half_duration)

func _platform_event_payload(extra: Dictionary = {}) -> Dictionary:
	var payload := {
		"name": name,
		"instance_id": get_instance_id(),
		"platform_type": int(platform_type),
		"platform_type_name": type_names.get(platform_type, "unknown"),
		"section": int(section),
		"position": _vector_to_payload(global_position)
	}
	for key in extra:
		payload[key] = extra[key]
	return payload

func _vector_to_payload(value: Vector2) -> Dictionary:
	return {
		"x": value.x,
		"y": value.y
	}

func apply_web_init_params(params: Dictionary) -> void:
	if params.has("min_jump_vertical_distance"):
		min_jump_vertical_distance = clampf(float(params["min_jump_vertical_distance"]), 1.0, 300.0)
	if params.has("land_y_tolerance"):
		land_y_tolerance = clampf(float(params["land_y_tolerance"]), 0.0, 200.0)
	if params.has("start_collision_delay"):
		start_collision_delay = clampf(float(params["start_collision_delay"]), 0.0, 5.0)
	if params.has("break_fall_chance"):
		break_fall_chance = clampf(float(params["break_fall_chance"]), 0.0, 1.0)
	if params.has("break_player_fall_delay"):
		break_player_fall_delay = clampf(float(params["break_player_fall_delay"]), 0.0, 1.0)
	if params.has("break_visual_duration"):
		break_visual_duration = clampf(float(params["break_visual_duration"]), 0.05, 1.0)
	if params.has("use_external_platform_decision"):
		use_external_platform_decision = bool(params["use_external_platform_decision"])
	if params.has("platform_decision_timeout"):
		platform_decision_timeout = clampf(float(params["platform_decision_timeout"]), 1.0, 30.0)
	if params.has("depth_z_offset"):
		depth_z_offset = int(params["depth_z_offset"])
		_update_depth_z_index()
	if params.has("hint_shake_distance"):
		hint_shake_distance = clampf(float(params["hint_shake_distance"]), 0.0, 20.0)
	if params.has("hint_shake_duration"):
		hint_shake_duration = clampf(float(params["hint_shake_duration"]), 0.05, 1.0)
