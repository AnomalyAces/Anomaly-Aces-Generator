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
