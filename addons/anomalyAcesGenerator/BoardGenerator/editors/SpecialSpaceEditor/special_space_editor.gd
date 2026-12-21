@tool
class_name SpecialSpaceEditor extends Node
## Holds the catalog of [SpecialSpace] definitions partitioned into singleton, regional, and sector-quota buckets,
## along with shared ground decal and vertical decal visual defaults.

signal visual_settings_changed

## Collection of Special Spaces and their attributes.
@export var specialSpaces: Array[SpecialSpace] = []:
	set(p_specialSpaces):
		if p_specialSpaces != specialSpaces:
			specialSpaces = p_specialSpaces
			_update_special_space_arrays()
			update_configuration_warnings()

@export_group("Decal Visuals")
## Visual layer mask targeted by ground Decals (layer 1 = GridMap floor).
@export var decal_cull_mask: int = 1:
	set(value):
		if value != decal_cull_mask:
			decal_cull_mask = value
			visual_settings_changed.emit()
## Interior opacity for procedural ground tile decals on special spaces (higher = richer color over base floor).
@export_range(0.0, 1.0, 0.05) var decal_fill_opacity: float = 0.55:
	set(value):
		if not is_equal_approx(value, decal_fill_opacity):
			decal_fill_opacity = value
			visual_settings_changed.emit()
## Interior opacity for procedural ground tile decals on base normal spaces.
@export_range(0.0, 1.0, 0.05) var normal_decal_fill_opacity: float = 0.22:
	set(value):
		if not is_equal_approx(value, normal_decal_fill_opacity):
			normal_decal_fill_opacity = value
			visual_settings_changed.emit()
## Self-illumination energy on ground decals (kept moderate so ACES tonemapping preserves saturation).
@export_range(0.0, 2.0, 0.05) var decal_emission_energy: float = 0.35:
	set(value):
		if not is_equal_approx(value, decal_emission_energy):
			decal_emission_energy = value
			visual_settings_changed.emit()

@export_group("Vertical Decal Visuals")
## Shared base Material (ShaderMaterial or StandardMaterial3D) used for upright vertical decals.
## Assign any custom ShaderMaterial to customize or replace vertical decal shading and animation.
@export var vertical_decal_material: Material = null:
	set(value):
		if value != vertical_decal_material:
			vertical_decal_material = value
			visual_settings_changed.emit()
## Width and height (world units) of upright vertical decal quads.
@export var vertical_decal_size: Vector2 = Vector2(0.86, 1.05):
	set(value):
		if value != vertical_decal_size:
			vertical_decal_size = value
			visual_settings_changed.emit()
## Master toggle controlling whether floating 3D labels appear above vertical decals (per-space overrides live on Space.show_vertical_decal_label).
@export var show_vertical_decal_labels: bool = true:
	set(value):
		if value != show_vertical_decal_labels:
			show_vertical_decal_labels = value
			visual_settings_changed.emit()

var singletonSpecialSpaces: Array[SpecialSpace] = []
var regionSpecialSpaces: Array[SpecialSpace] = []
var regularSpecialSpaces: Array[SpecialSpace] = []


func _ready() -> void:
	_update_special_space_arrays()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray

	if specialSpaces.size() > 0:
		for special in specialSpaces:
			if special != null and special.isRegional and special.isSingleton:
				warnings.append("%s cannot be regional and singleton" % special.name)

	return warnings


func _update_special_space_arrays() -> void:
	singletonSpecialSpaces = specialSpaces.filter(func(space: SpecialSpace): return space != null and space.isSingleton)
	regionSpecialSpaces = specialSpaces.filter(func(space: SpecialSpace): return space != null and space.isRegional)
	regularSpecialSpaces = specialSpaces.filter(func(space: SpecialSpace): return space != null and not space.isRegional and not space.isSingleton)
