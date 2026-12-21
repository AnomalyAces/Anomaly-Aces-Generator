class_name RegionPropScene extends Sprite3D
## 3D billboarded environmental prop spawned on non-path region tiles by [AceBoardGenerator].

const TARGET_WORLD_HEIGHT: float = 1.15


func _init(prop: RegionProp = null, pos: Vector3i = Vector3i.ZERO) -> void:
	if prop == null:
		return

	var prop_offset := Vector3(0.5, 0.0, 0.5)
	texture = prop.image as Texture2D
	billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	shaded = true
	alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	centered = true

	var tex_h: float = 64.0
	if texture != null and texture.get_height() > 0:
		tex_h = float(texture.get_height())
	pixel_size = clampf(TARGET_WORLD_HEIGHT / tex_h, 0.0025, 0.03)

	var effective_scale: Vector3 = prop.scale if prop.scale != Vector3.ZERO else Vector3.ONE
	scale = effective_scale

	var half_h: float = (tex_h * pixel_size * effective_scale.y) * 0.5
	var y_origin: float = prop.y_pos if prop.y_pos > 0.0 else (1.0 + half_h * 0.92)
	position = Vector3(float(pos.x), y_origin, float(pos.z)) + prop_offset
