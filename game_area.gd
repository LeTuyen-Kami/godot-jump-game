extends Node2D

const GAME_WIDTH := 393.0
const GAME_HEIGHT := 852.0

@onready var _background: Sprite2D = $Background


func _ready() -> void:
	_fit_background()
	_update_layout()
	get_viewport().size_changed.connect(_on_viewport_resized)


func _on_viewport_resized() -> void:
	_update_layout()
	_fit_background()


func _update_layout() -> void:
	var viewport_size := get_viewport_rect().size
	position.x = (viewport_size.x - GAME_WIDTH) * 0.5
	position.y = (viewport_size.y - GAME_HEIGHT) * 0.5


func _fit_background() -> void:
	if _background == null or _background.texture == null:
		return
	var tex_size := _background.texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var scale_factor := minf(GAME_WIDTH / tex_size.x, GAME_HEIGHT / tex_size.y)
	_background.scale = Vector2(scale_factor, scale_factor)
	_background.position = Vector2(GAME_WIDTH * 0.5, GAME_HEIGHT * 0.5)
	_background.z_index = -1000
