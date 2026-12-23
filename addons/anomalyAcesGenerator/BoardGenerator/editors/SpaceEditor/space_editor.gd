@tool
class_name SpaceEditor extends Node

signal visual_settings_changed

##Tiles that make up the different environments in a region
@export var environmentTileIndices: Array[int] = [] :
	set(p_envTiles):
		if p_envTiles != environmentTileIndices:
			environmentTileIndices = p_envTiles
			update_configuration_warnings()
##Most Common Space on the Board
@export var normalSpace: Space :
	set(p_normalSpace):
		if p_normalSpace != normalSpace:
			normalSpace = p_normalSpace
			update_configuration_warnings()

@export_subgroup("Special Spaces")
## Collection of Special Spaces and their attributes
@export var specialSpaceEditor: SpecialSpaceEditor

@export_subgroup("Building Tiles")
## Collection of Building tiles and their attributes
@export var buildingEditor: BuildingEditor

@export_group("Decal Options")
## When true, AceBoardGenerator spawns tile-fitted ground Decals on passable spaces.
## Disable to keep bare GridMap tiles with zero ground decals.
@export var enable_ground_decals: bool = true:
	set(value):
		if value != enable_ground_decals:
			enable_ground_decals = value
			visual_settings_changed.emit()
## When true (and enable_ground_decals is true), also spawns ground Decals on base normalSpace tiles.
## Disable to place ground decals on SpecialSpaces only while leaving normal spaces bare.
@export var enable_normal_space_decals: bool = true:
	set(value):
		if value != enable_normal_space_decals:
			enable_normal_space_decals = value
			visual_settings_changed.emit()
## When false (recommended for pre-colored custom textures), Space.decal_texture renders with Color.WHITE modulation.
@export var tint_custom_ground_decals: bool = false:
	set(value):
		if value != tint_custom_ground_decals:
			tint_custom_ground_decals = value
			visual_settings_changed.emit()
## When true, AceBoardGenerator spawns upright vertical decals for spaces/buildings configured with vertical decals.
## Disable to suppress all upright vertical decals across the board.
@export var enable_vertical_decals: bool = true:
	set(value):
		if value != enable_vertical_decals:
			enable_vertical_decals = value
			visual_settings_changed.emit()

@export_group("Path Preview Decals")
## Optional custom stepping dot texture for intermediate movement path cells (procedural diamond if null).
@export var path_step_texture: Texture2D = null
## Optional custom corner bracket texture for reachable destination cells (procedural brackets if null).
@export var path_destination_texture: Texture2D = null
## Default highlight color for procedural movement markers and standard destination brackets.
@export var path_default_color: Color = Color(0.20, 0.88, 0.96, 1.0)
## Warning highlight color used to recolor flagged destination brackets (e.g., hazardous or exhausted destinations).
@export var path_warning_color: Color = Color(1.0, 0.56, 0.22, 1.0)
## Self-illumination energy for movement path markers (kept moderate so tonemapping preserves saturation).
@export_range(0.0, 1.5, 0.05) var path_emission: float = 0.30

@export_group("Selection Reticle")
## Optional custom reticle texture for board tile inspection/selection (procedural brackets if null).
@export var selection_reticle_texture: Texture2D = null
## Modulation color for the selection reticle (Color.WHITE preserves a custom texture's native colors).
@export var selection_reticle_color: Color = Color.WHITE
## World-space XZ size of the selection reticle so the tile's node icon sits cleanly inside it.
@export_range(0.8, 2.5, 0.05) var selection_reticle_scale: float = 1.48
## When true, smoothly pulses the selection reticle's scale and glow while active.
@export var selection_reticle_pulse_enabled: bool = true
## Pulse scale amplitude (world units) added to [member selection_reticle_scale].
@export_range(0.0, 0.25, 0.01) var selection_reticle_pulse_amplitude: float = 0.05
## Pulse oscillation speed (radians/sec).
@export_range(0.0, 12.0, 0.5) var selection_reticle_pulse_speed: float = 5.0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray
	
	if environmentTileIndices.size() == 0:
		warnings.append("Environment Tiles Not Defined")
	if normalSpace == null:
		warnings.append("Normal Space Not Defined")
	return warnings
