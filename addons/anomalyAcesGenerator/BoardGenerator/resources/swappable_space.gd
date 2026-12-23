@tool
class_name SwappableSpace extends Space
## A runtime-swappable [Space] definition stored in [member SpecialSpaceEditor.swappableSpaces].
##
## Any passable board cell can cleanly replace its visuals (and optionally its logical [Space])
## with a [SwappableSpace] temporarily or permanently via [method AceBoardGenerator.swap_space],
## and automatically revert back to its previous state via [method AceBoardGenerator.revert_space]
## or [method AceBoardGenerator.tick_swapped_spaces].

@export_group("Swap Config")
## When true, also swaps the cell's logical Space in AceBoardGenerator.cell_space_map
## and restores the previous logical Space when reverted.
## When false (default), only swaps the ground and vertical decal visuals while leaving the
## cell's underlying logical Space intact for game rules.
@export var update_logical_space: bool = false
## Default number of ticks/turns before auto-reverting on AceBoardGenerator.tick_swapped_spaces()
## (0 = persists until explicitly reverted).
@export_range(0, 99, 1) var default_duration_turns: int = 0
## When true, modulates the swapped ground decal with [member Space.decal_color] (or a runtime
## "tint" parameter) even when SpaceEditor.tint_custom_ground_decals is false.
@export var tint_ground_decal: bool = false
## Optional ground decal self-illumination override (-1.0 uses SpecialSpaceEditor.decal_emission_energy).
@export_range(-1.0, 2.0, 0.05) var ground_emission_override: float = -1.0
## Optional designer-editable HUD message associated with this swapped space (e.g., toast or tooltip copy).
@export var feedback_message: String = ""


func _to_string() -> String:
	return "{name: %s, displayName: %s, update_logical_space: %s, default_duration_turns: %d}" % [
		name,
		displayName,
		update_logical_space,
		default_duration_turns
	]
