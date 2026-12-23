@tool
class_name SpecialSpaceEditor extends Node
## Holds the catalog of [SpecialSpace] definitions partitioned into singleton, regional, and sector-quota buckets,
## along with opt-in ground decal and upright vertical decal generation settings.

signal visual_settings_changed

enum VerticalDecalPositionMode {
	## Float upright vertical decals directly above their board space node.
	OVER_NODE = 0,
	## Anchor upright vertical decals on an adjacent environmental cell beside the node.
	BESIDE_NODE = 1,
	## Float over the node when the material's show_background_frame parameter is false, or beside the node when true.
	AUTO_BY_FRAME = 2
}

## Collection of Special Spaces placed during board generation.
@export var specialSpaces: Array[SpecialSpace] = []:
	set(p_specialSpaces):
		if p_specialSpaces != specialSpaces:
			specialSpaces = p_specialSpaces
			_update_special_space_arrays()
			update_configuration_warnings()

## Library of runtime-swappable spaces any cell can temporarily or permanently swap to
## via AceBoardGenerator.swap_space() and revert back to its previous state.
@export var swappableSpaces: Array[SwappableSpace] = []:
	set(p_swappableSpaces):
		if p_swappableSpaces != swappableSpaces:
			swappableSpaces = p_swappableSpaces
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
## Controls whether vertical decals float directly above their node, beside it on an adjacent cell, or auto-switch by frame.
@export var vertical_decal_position_mode: VerticalDecalPositionMode = VerticalDecalPositionMode.OVER_NODE:
	set(value):
		if value != vertical_decal_position_mode:
			vertical_decal_position_mode = value
			visual_settings_changed.emit()
## World Y height when floating directly above a board node.
@export_range(1.0, 3.5, 0.05) var vertical_decal_over_node_height: float = 1.78:
	set(value):
		if not is_equal_approx(value, vertical_decal_over_node_height):
			vertical_decal_over_node_height = value
			visual_settings_changed.emit()
## World Y height when anchored beside a board node on an adjacent environmental cell.
@export_range(1.0, 3.5, 0.05) var vertical_decal_beside_node_height: float = 1.62:
	set(value):
		if not is_equal_approx(value, vertical_decal_beside_node_height):
			vertical_decal_beside_node_height = value
			visual_settings_changed.emit()
## World Y height when floating above a 3D building landmark.
@export_range(1.5, 4.5, 0.05) var vertical_decal_building_height: float = 2.45:
	set(value):
		if not is_equal_approx(value, vertical_decal_building_height):
			vertical_decal_building_height = value
			visual_settings_changed.emit()
## Optional fine-tune XYZ offset applied to all spawned vertical decals.
@export var vertical_decal_position_offset: Vector3 = Vector3.ZERO:
	set(value):
		if value != vertical_decal_position_offset:
			vertical_decal_position_offset = value
			visual_settings_changed.emit()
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

	var seen_swappable: Dictionary[String, bool] = {}
	for i in range(swappableSpaces.size()):
		var sw: SwappableSpace = swappableSpaces[i]
		if sw == null:
			continue
		var sw_name: String = sw.name.strip_edges()
		if sw_name.is_empty():
			warnings.append("SwappableSpace[%d] has an empty name" % i)
		elif seen_swappable.has(sw_name):
			warnings.append("Duplicate SwappableSpace name: %s" % sw_name)
		else:
			seen_swappable[sw_name] = true

	return warnings


## Looks up a [SwappableSpace] in [member swappableSpaces] by [member Space.name], or returns null.
func get_swappable_space(space_name: StringName) -> SwappableSpace:
	var target: String = String(space_name)
	for sw in swappableSpaces:
		if sw != null and sw.name == target:
			return sw
	return null


func _update_special_space_arrays() -> void:
	singletonSpecialSpaces = specialSpaces.filter(func(space: SpecialSpace): return space != null and space.isSingleton)
	regionSpecialSpaces = specialSpaces.filter(func(space: SpecialSpace): return space != null and space.isRegional)
	regularSpecialSpaces = specialSpaces.filter(func(space: SpecialSpace): return space != null and not space.isRegional and not space.isSingleton)
