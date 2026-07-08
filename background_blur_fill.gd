extends Sprite2D

@export_range(0.0, 16.0, 0.5) var blur_amount := 5.0
@export_range(0.5, 1.0, 0.01) var darken := 0.88


func _ready() -> void:
	centered = true
	z_index = -2000
	var shader_material := material as ShaderMaterial
	if shader_material != null:
		shader_material.set_shader_parameter("blur_amount", blur_amount)
		shader_material.set_shader_parameter("darken", darken)
	get_viewport().size_changed.connect(_fit_cover)
	await get_tree().process_frame
	_fit_cover()


func _fit_cover() -> void:
	if texture == null:
		return
	var tex_size := texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	position = viewport_size * 0.5
	var scale_factor := maxf(viewport_size.x / tex_size.x, viewport_size.y / tex_size.y)
	scale = Vector2(scale_factor, scale_factor)
