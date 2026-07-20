extends Node2D

const GAME_WIDTH := 393.0
const GAME_HEIGHT := 852.0


func _ready() -> void:
	_update_layout()
	get_viewport().size_changed.connect(_on_viewport_resized)


func _on_viewport_resized() -> void:
	_update_layout()


func _update_layout() -> void:
	var viewport_size := get_viewport_rect().size
	position.x = (viewport_size.x - GAME_WIDTH) * 0.5
	position.y = (viewport_size.y - GAME_HEIGHT) * 0.5
