@tool
@icon("res://addons/anomalyAcesGenerator/BoardGenerator/AceBoardGenerator.svg")
class_name AceBoardGenerator extends Node3D
## Reusable procedural 3D tabletop board generator supporting multi-region GridMap layouts,
## data-driven sector space quotas, configurable 3D building and vertical decal landmarks,
## biome prop spawning, AStar3D navigation, and viewport POI tracking.

### Signals ####
signal board_generated
signal viewport_changed(spacesInView: Array[BoardGeneratorGridUtil.GridPOI])
signal camera_mode_changed(cameraMode: AceCameraManager.CAMERA_MODE)
signal space_swapped(cell: Vector3i, space_name: StringName)
signal space_reverted(cell: Vector3i, space_name: StringName)
################

@export var generate: bool = false: set = set_generate
## Mesh Library containing environment tiles, the base passable tile, and optional 3D building meshes.
@export var meshLibrary: MeshLibrary = null:
	set(p_meshLib):
		if p_meshLib != meshLibrary:
			meshLibrary = p_meshLib
			update_configuration_warnings()

@export_group("Board Layout")
## When true, generates the board automatically during _ready(). Disable if a scene configures
## SpaceEditor / RegionEditor / BuildingEditor in code before calling build_board().
@export var auto_generate_on_ready: bool = true
## When true, every passable GridMap cell uses the uniform base normalSpace tile and logical spaces
## are assigned in repeating sector quotas read from SpecialSpaceEditor.
@export var use_uniform_sector_quotas: bool = true
## Number of passable nodes per repeating sector when use_uniform_sector_quotas is enabled.
@export_range(1, 50, 1) var sector_size: int = 10
## Minimum step distance preferred between rare special spaces in sector placement.
@export var min_special_spacing: int = 2
## Number of equidistant outer-perimeter cells computed into [member perimeter_cells].
@export_range(0, 32, 1) var perimeter_point_count: int = 6
## Enables standalone sandbox hotkeys (ui_accept random walk, roll, obstacle) for demo testing.
@export var enable_debug_hotkeys: bool = false

@export_category("Cameras")
@export var cameraManager: AceCameraManager = null:
	set(p_camManager):
		if p_camManager != cameraManager:
			cameraManager = p_camManager
			update_configuration_warnings()

## Camera Dolly that chooses the camera that pans the grid map.
@export var cameraDolly: AceCameraDolly = null:
	set(p_dolly):
		if p_dolly != cameraDolly:
			cameraDolly = p_dolly
			update_configuration_warnings()

@export_category("Players")
# Player controlled by the app owner
@export var character: AceCharacter3D:
	set(p_character):
		if p_character != character:
			character = p_character
			_assign_character_to_nodes()
			update_configuration_warnings()
# Other players connecting over the network
@export var remoteCharacters: Array[AceCharacter3D]:
	set(p_remotes):
		if p_remotes != remoteCharacters:
			remoteCharacters = p_remotes
			update_configuration_warnings()

## Space Editor
@onready var spaceEditor: SpaceEditor = $SpaceEditor
## Region Editor
@onready var regionEditor: RegionEditor = $RegionEditor
## Navigation Controller
@onready var navigation: BoardNavigationController = $Navigation
## GridMap
@onready var gridMap: GridMap = $GridMap
## Obstacles Parent
@onready var obstacles: Node3D = $Obstacles
## Props Parent
@onready var propsContainer: Node3D = get_node_or_null("Props")
## Opt-in Ground & Vertical Decal Manager
@onready var decalManager: AceBoardDecalManager = get_node_or_null("Decals") as AceBoardDecalManager

## Grid Map Bounds
var _min_grid_coord: Vector3i = Vector3i.ZERO
var _max_grid_coord: Vector3i = Vector3i.MAX

## Dictionary of logical special spaces -> Vector3iArray for viewport POI lookups.
var _space_dict: Dictionary[Space, BoardGeneratorGridUtil.Vector3iArray] = {}

## Authoritative logical space assignment for every passable board cell.
var cell_space_map: Dictionary[Vector3i, Space] = {}
## Fast lookup: logical space name -> Array[Vector3i].
var space_cells_by_name: Dictionary[String, Array] = {}
## Ordered sector buckets (each Array[Vector3i] has up to [member sector_size] cells).
var sector_cells: Array[Array] = []
## Singleton space coordinates keyed by SpecialSpace.name.
var singleton_cells: Dictionary[String, Vector3i] = {}
## Equidistant outer-perimeter passable coordinates (count = [member perimeter_point_count]).
var perimeter_cells: Array[Vector3i] = []
## Upright vertical decal landmark metadata keyed by space cell:
## { "anchor_cell": Vector3i, "building": Building, "space": Space, "has_building_mesh": bool }
var vertical_decal_landmarks: Dictionary[Vector3i, Dictionary] = {}

## Environmental cells reserved by buildings or vertical decal anchors so props do not overlap them.
var _building_cells: Dictionary[Vector3i, bool] = {}
## Spawned environmental prop nodes keyed by their grid cell so landmarks never overlap props.
var _prop_nodes_by_cell: Dictionary[Vector3i, Node3D] = {}
var _cached_dir_props: Dictionary[String, Array] = {}
## Per-cell ordered stack of active [SwappableSpace] swaps so any cell can cleanly revert to its previous state.
## Each entry: { "name": StringName, "space": SwappableSpace, "remaining_turns": int, "params": Dictionary, "prev_logical_space": Space }
var _cell_swap_stacks: Dictionary[Vector3i, Array] = {}


func set_generate(_val: bool) -> void:
	if Engine.is_editor_hint():
		generate = false
		build_board()


func _assign_character_to_nodes() -> void:
	if navigation != null:
		navigation.player = character
	if cameraManager != null and character != null:
		cameraManager.playerCameras3D.clear()
		cameraManager.playerCameras3D.append(character.camera)


func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray

	if meshLibrary == null:
		warnings.append("Mesh Library Not Defined")
	if cameraManager == null:
		warnings.append("Camera Manager of type AceCameraManager Not Defined")
	if cameraDolly == null:
		warnings.append("Camera Dolly of type AceCameraDolly Not Defined")
	if character == null:
		warnings.append("Character of type AceCharacter3D Not Defined")
	if remoteCharacters == null or remoteCharacters.size() == 0:
		warnings.append("Remote Characters of type Array[AceCharacter3D] Not Defined or Empty")
	else:
		for i in remoteCharacters.size():
			if remoteCharacters[i] == null:
				warnings.append("Remote Player %d is null" % i)

	return warnings


func _ready() -> void:
	self.set_editable_instance(spaceEditor, true)
	if get_parent() != null:
		get_parent().set_editable_instance(self, true)
	if propsContainer == null:
		propsContainer = Node3D.new()
		propsContainer.name = "Props"
		add_child(propsContainer)
	_ensure_decal_manager()

	_clear_generated_nodes()
	if gridMap != null:
		gridMap.mesh_library = meshLibrary
	if Engine.is_editor_hint():
		return

	if cameraDolly != null and not cameraDolly.world_position_in_view.is_connected(_on_viewport_change):
		cameraDolly.world_position_in_view.connect(_on_viewport_change)
	if cameraManager != null and not cameraManager.camera_mode_changed.is_connected(_on_camera_mode_changed):
		cameraManager.camera_mode_changed.connect(_on_camera_mode_changed)

	if character != null:
		character.position = Vector3(2, 1.25, 2) + character.tileMapOffset
	if cameraDolly != null:
		cameraDolly.position = Vector3(2, 1.25, 2)

	if auto_generate_on_ready and meshLibrary != null and regionEditor != null and not regionEditor.regions.is_empty():
		build_board()


## Runs the full board generation, AStar3D navigation build, and emits [signal board_generated].
func build_board() -> void:
	if gridMap != null:
		gridMap.mesh_library = meshLibrary
	generate_board()
	if navigation != null:
		navigation.build_navigation()
	if not Engine.is_editor_hint():
		board_generated.emit()
		if cameraManager != null:
			cameraManager.set_camera_mode(AceCameraManager.CAMERA_MODE.PLAYER)


func _unhandled_input(event: InputEvent) -> void:
	if not enable_debug_hotkeys or character == null:
		return
	if event.is_action_pressed("ui_accept"):
		var map_loc: Vector3i = gridMap.local_to_map(character.position)
		var region: Region = _find_region(regionEditor.regions, map_loc.x, map_loc.z)
		if region == null:
			return
		var random_cell := Vector3i.ZERO
		while gridMap.get_cell_item(random_cell) != gridMap.mesh_library.find_item_by_name(spaceEditor.normalSpace.name):
			random_cell.x = randi_range(region.space_height_range.x, region.space_height_range.y)
			random_cell.z = randi_range(region.space_width_range.x, region.space_width_range.y)
		var path: Array[Vector3i] = navigation.find_path(random_cell)
		character.update_path(path)
	if event.is_action_pressed("roll"):
		var count: int = randi_range(2, 12)
		var count_dict: Dictionary[int, BoardNavigationController.CountPathDictionaryObject] = navigation.find_paths_by_count(count)
		AceLog.printLog([JSON.stringify(count_dict, "\t")])
	if event.is_action_pressed("obstacle"):
		var space: Vector3i = Vector3i(4, 0, 2)
		if navigation.has_obstacle(space):
			navigation.remove_obstacle(space)
		else:
			navigation.add_obstacle(space)


################################
## Public Space Query API
################################

## Returns the logical [Space] assigned to [param cell], or null if not a passable board space.
func get_space_at_cell(cell: Vector3i) -> Space:
	var flat_cell := Vector3i(cell.x, 0, cell.z)
	return cell_space_map.get(flat_cell, null)


## Returns all board cells assigned to the logical space [param space_name].
func get_cells_for_space(space_name: String) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var raw: Array = space_cells_by_name.get(space_name, [])
	for c in raw:
		out.append(c as Vector3i)
	return out


## Returns the coordinate of a singleton [SpecialSpace] by [param space_name], or Vector3i(-999, 0, -999) if absent.
func get_singleton_cell(space_name: String) -> Vector3i:
	return singleton_cells.get(space_name, Vector3i(-999, 0, -999))


## Returns all passable board space coordinates.
func get_all_passable_cells() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for cell in cell_space_map.keys():
		out.append(cell)
	return out


## Returns the region containing grid coordinate ([param cell]).
func get_region_at_cell(cell: Vector3i) -> Region:
	if regionEditor == null:
		return null
	return _find_region(regionEditor.regions, cell.x, cell.z)


## Returns true if an environmental prop currently occupies [param cell].
func has_prop_at_cell(cell: Vector3i) -> bool:
	return _prop_nodes_by_cell.has(Vector3i(cell.x, 0, cell.z))


## Returns the board's built-in [AceBoardDecalManager] (lazily created if absent).
func get_decal_manager() -> AceBoardDecalManager:
	_ensure_decal_manager()
	return decalManager


## Returns the spawned base ground [Decal] at [param cell], or null if ground decals are disabled or absent.
func get_ground_decal(cell: Vector3i) -> Decal:
	return decalManager.get_ground_decal(cell) if decalManager != null else null


## Returns the spawned vertical decal metadata dictionary at [param cell] (empty if absent).
func get_vertical_decal_entry(cell: Vector3i) -> Dictionary:
	return decalManager.get_vertical_decal_entry(cell) if decalManager != null else {}


## Dynamically replaces the logical [Space] on an existing passable [param cell] at runtime
## (for example, spawning a mid-match objective hub), optionally attaching any matching [Building]
## landmark configured in [BuildingEditor] and automatically refreshing its decals.
func set_cell_logical_space(cell: Vector3i, space: Space, spawn_landmark: bool = true) -> bool:
	if space == null:
		return false
	var flat := Vector3i(cell.x, 0, cell.z)
	if not cell_space_map.has(flat):
		return false

	_cell_swap_stacks.erase(flat)
	_replace_logical_space_entry(flat, space)

	if spawn_landmark:
		var matched_building: Building = null
		if spaceEditor != null and spaceEditor.buildingEditor != null:
			for building in spaceEditor.buildingEditor.buildings:
				if building != null and building.target_space_name == space.name:
					matched_building = building
					break
		if matched_building != null:
			_apply_landmark_for_cell(flat, matched_building)
		elif space.show_vertical_decal:
			_register_vertical_decal_for_cell(flat, space)

	_ensure_decal_manager()
	if decalManager != null:
		decalManager.refresh_cell(self, flat)
	return true


func _replace_logical_space_entry(flat: Vector3i, new_space: Space) -> Space:
	var old_space: Space = cell_space_map.get(flat, null)
	if old_space != null:
		if space_cells_by_name.has(old_space.name):
			(space_cells_by_name[old_space.name] as Array).erase(flat)
		if _space_dict.has(old_space):
			(_space_dict[old_space] as BoardGeneratorGridUtil.Vector3iArray).array.erase(flat)
		if singleton_cells.get(old_space.name, Vector3i(-999, 0, -999)) == flat:
			singleton_cells.erase(old_space.name)

	_register_cell_space(flat, new_space)
	if new_space is SpecialSpace and (new_space as SpecialSpace).isSingleton:
		singleton_cells[new_space.name] = flat
	return old_space


################################
## Runtime Swappable Space API
################################

## Looks up a [SwappableSpace] defined in [member SpecialSpaceEditor.swappableSpaces] by name.
func get_swappable_space(space_name: StringName) -> SwappableSpace:
	if spaceEditor == null or spaceEditor.specialSpaceEditor == null:
		return null
	return spaceEditor.specialSpaceEditor.get_swappable_space(space_name)


## Swaps [param cell] to the named [SwappableSpace] from [member SpecialSpaceEditor.swappableSpaces].
## Pass [param duration_turns] > 0 to auto-revert after that many calls to [method tick_swapped_spaces],
## 0 for manual revert only, or -1 (default) to use [member SwappableSpace.default_duration_turns].
## Calling again with the same [param space_name] on [param cell] updates duration/params in place.
func swap_space(
	cell: Vector3i,
	space_name: StringName,
	duration_turns: int = -1,
	params: Dictionary = {}
) -> bool:
	var sw: SwappableSpace = get_swappable_space(space_name)
	if sw == null:
		return false
	var flat := Vector3i(cell.x, 0, cell.z)
	if not cell_space_map.has(flat):
		return false

	var eff_duration: int = sw.default_duration_turns if duration_turns < 0 else duration_turns
	var stack: Array = _cell_swap_stacks.get(flat, [])
	var updated_existing: bool = false
	for i in range(stack.size()):
		var existing: Dictionary = stack[i] as Dictionary
		if existing.get("name") == space_name:
			existing["remaining_turns"] = eff_duration
			existing["params"] = params.duplicate()
			stack[i] = existing
			updated_existing = true
			break

	if not updated_existing:
		var prev_logical: Space = null
		if sw.update_logical_space:
			prev_logical = _replace_logical_space_entry(flat, sw)
		stack.append({
			"name": space_name,
			"space": sw,
			"remaining_turns": eff_duration,
			"params": params.duplicate(),
			"prev_logical_space": prev_logical
		})
		_cell_swap_stacks[flat] = stack

	_ensure_decal_manager()
	if decalManager != null:
		decalManager._bind_special_space_editor(self)
		decalManager.apply_swapped_space_stack(flat, stack)
	space_swapped.emit(flat, space_name)
	return true


## Reverts a swapped space on [param cell], restoring its previous visual (and logical) state.
## Pass an empty [param space_name] to pop the most recent swap on [param cell], or specify a
## [param space_name] to remove that specific swap cleanly from the cell's stack.
func revert_space(cell: Vector3i, space_name: StringName = &"") -> bool:
	var flat := Vector3i(cell.x, 0, cell.z)
	if not _cell_swap_stacks.has(flat):
		return false
	var stack: Array = _cell_swap_stacks[flat]
	if stack.is_empty():
		_cell_swap_stacks.erase(flat)
		return false

	var remove_idx: int = -1
	if space_name == &"":
		remove_idx = stack.size() - 1
	else:
		for i in range(stack.size() - 1, -1, -1):
			if (stack[i] as Dictionary).get("name") == space_name:
				remove_idx = i
				break
	if remove_idx < 0:
		return false

	var removed: Dictionary = stack[remove_idx] as Dictionary
	var removed_name: StringName = removed.get("name", &"") as StringName
	var removed_sw: SwappableSpace = removed.get("space") as SwappableSpace
	var prev_logical: Space = removed.get("prev_logical_space") as Space
	stack.remove_at(remove_idx)

	if removed_sw != null and removed_sw.update_logical_space and prev_logical != null:
		_replace_logical_space_entry(flat, prev_logical)

	if stack.is_empty():
		_cell_swap_stacks.erase(flat)
	else:
		_cell_swap_stacks[flat] = stack

	_ensure_decal_manager()
	if decalManager != null:
		decalManager._bind_special_space_editor(self)
		decalManager.apply_swapped_space_stack(flat, stack)
	space_reverted.emit(flat, removed_name)
	return true


## Decrements all timed swaps across the board by [param steps], automatically updating `{value}`
## vertical labels and reverting any swaps whose remaining turns reach 0.
## Returns an array of `{ "cell": Vector3i, "space_name": StringName }` for every space reverted.
func tick_swapped_spaces(steps: int = 1) -> Array[Dictionary]:
	var reverted_list: Array[Dictionary] = []
	if steps <= 0:
		return reverted_list

	var cells_snapshot: Array = _cell_swap_stacks.keys().duplicate()
	for raw_cell in cells_snapshot:
		var flat: Vector3i = raw_cell as Vector3i
		if not _cell_swap_stacks.has(flat):
			continue
		var stack: Array = _cell_swap_stacks[flat]
		var to_revert: Array[StringName] = []
		var any_updated: bool = false
		for i in range(stack.size()):
			var entry: Dictionary = stack[i] as Dictionary
			var rem: int = int(entry.get("remaining_turns", 0))
			if rem > 0:
				rem = maxi(0, rem - steps)
				entry["remaining_turns"] = rem
				var p: Dictionary = entry.get("params", {}) as Dictionary
				if p.has("value") and typeof(p["value"]) == TYPE_INT:
					p["value"] = rem
					entry["params"] = p
				stack[i] = entry
				any_updated = true
				if rem <= 0:
					to_revert.append(entry.get("name", &"") as StringName)

		if not to_revert.is_empty():
			for sw_name in to_revert:
				if revert_space(flat, sw_name):
					reverted_list.append({"cell": flat, "space_name": sw_name})
		elif any_updated and decalManager != null:
			decalManager.apply_swapped_space_stack(flat, stack)

	return reverted_list


## Declaratively synchronizes the active cell set for [param space_name] (reverting cells no longer
## in [param cells] and swapping newly added cells). Ideal for sliding-window states.
func set_swapped_space_cells(
	space_name: StringName,
	cells: Array[Vector3i],
	duration_turns: int = -1,
	params: Dictionary = {}
) -> void:
	var desired: Dictionary[Vector3i, bool] = {}
	for c in cells:
		desired[Vector3i(c.x, 0, c.z)] = true

	var current_cells: Array[Vector3i] = get_swapped_space_cells(space_name)
	for prev in current_cells:
		if not desired.has(prev):
			revert_space(prev, space_name)

	for flat in desired.keys():
		swap_space(flat, space_name, duration_turns, params)


## Reverts all active instances of [param space_name] across the entire board.
func clear_swapped_space(space_name: StringName) -> void:
	var active: Array[Vector3i] = get_swapped_space_cells(space_name)
	for flat in active:
		revert_space(flat, space_name)


## Returns all cells currently carrying an active swap named [param space_name].
func get_swapped_space_cells(space_name: StringName) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for flat in _cell_swap_stacks.keys():
		var stack: Array = _cell_swap_stacks[flat]
		for raw_entry in stack:
			if (raw_entry as Dictionary).get("name") == space_name:
				out.append(flat as Vector3i)
				break
	return out


## Returns true if [param cell] has an active swap (or specifically [param space_name] if provided).
func has_swapped_space(cell: Vector3i, space_name: StringName = &"") -> bool:
	var flat := Vector3i(cell.x, 0, cell.z)
	if not _cell_swap_stacks.has(flat):
		return false
	var stack: Array = _cell_swap_stacks[flat]
	if stack.is_empty():
		return false
	if space_name == &"":
		return true
	for raw_entry in stack:
		if (raw_entry as Dictionary).get("name") == space_name:
			return true
	return false


################################
## Movement Path Preview & Selection Reticle API
################################

## Renders movement path stepping markers and reachable destination brackets (with optional
## warning-colored destinations), styled via [SpaceEditor].
func show_path_preview(
	step_cells: Array[Vector3i],
	destination_cells: Array[Vector3i],
	warning_destinations: Array[Vector3i] = []
) -> void:
	_ensure_decal_manager()
	if decalManager != null:
		decalManager._bind_special_space_editor(self)
		decalManager.show_path_preview(step_cells, destination_cells, warning_destinations)


## Clears all active movement path preview decals.
func clear_path_preview() -> void:
	if decalManager != null:
		decalManager.clear_path_preview()


## Displays the animated selection/inspect reticle on [param cell], styled via [SpaceEditor].
func set_selection_reticle(cell: Vector3i, accent_color: Color = Color(-1, -1, -1, -1)) -> void:
	_ensure_decal_manager()
	if decalManager != null:
		decalManager._bind_special_space_editor(self)
		decalManager.set_selection_reticle(cell, accent_color)


## Hides the active selection/inspect reticle.
func clear_selection_reticle() -> void:
	if decalManager != null:
		decalManager.clear_selection_reticle()


## Returns the currently highlighted selection reticle cell, or Vector3i(-999, 0, -999) if inactive.
func get_selection_reticle_cell() -> Vector3i:
	return decalManager.get_selection_reticle_cell() if decalManager != null else Vector3i(-999, 0, -999)


## Returns true if the selection reticle is currently active and visible.
func has_active_selection_reticle() -> bool:
	return decalManager.has_active_selection_reticle() if decalManager != null else false


## Selects up to [param count] cells belonging to [param space_name], preferring those farthest
## from [param avoid_point] and separated from each other by at least [param min_distance] tiles.
func select_spaced_cells_from_space(
	space_name: String,
	count: int,
	min_distance: float = 8.0,
	avoid_point: Vector3i = Vector3i(-999, 0, -999)
) -> Array[Vector3i]:
	var candidates: Array[Vector3i] = get_cells_for_space(space_name)
	if candidates.is_empty() or count <= 0:
		return []

	var ref_pt := Vector2(float(_max_grid_coord.x) * 0.5, float(_max_grid_coord.z) * 0.5)
	if avoid_point.x != -999:
		ref_pt = Vector2(float(avoid_point.x), float(avoid_point.z))

	candidates.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		var da: float = Vector2(a.x, a.z).distance_squared_to(ref_pt)
		var db: float = Vector2(b.x, b.z).distance_squared_to(ref_pt)
		return da > db
	)

	var chosen: Array[Vector3i] = []
	for _i in range(count):
		var best := Vector3i(-999, 0, -999)
		for cand in candidates:
			if chosen.has(cand):
				continue
			var too_close: bool = false
			for prev in chosen:
				if Vector2(cand.x, cand.z).distance_to(Vector2(prev.x, prev.z)) < min_distance:
					too_close = true
					break
			if not too_close:
				best = cand
				break
		if best.x == -999:
			for cand in candidates:
				if not chosen.has(cand):
					best = cand
					break
		if best.x != -999:
			chosen.append(best)
	return chosen


################################
## Signal Handlers
################################

func _on_viewport_change(minCoordIntersection: ViewportWorldIntersection3D, maxCoordIntersection: ViewportWorldIntersection3D) -> void:
	var minWorldCoord: Vector3 = _min_grid_coord if minCoordIntersection.is_empty() else minCoordIntersection.position
	var maxWorldCoord: Vector3 = _max_grid_coord if maxCoordIntersection.is_empty() else maxCoordIntersection.position

	var minGridCoord: Vector3i = gridMap.local_to_map(minWorldCoord.round())
	var maxGridCoord: Vector3i = gridMap.local_to_map(maxWorldCoord.round())

	var spaces_in_view: Array[BoardGeneratorGridUtil.GridPOI] = _get_spaces_in_viewport(minGridCoord, maxGridCoord)
	viewport_changed.emit(spaces_in_view)


func _on_camera_mode_changed(cameraMode: AceCameraManager.CAMERA_MODE) -> void:
	camera_mode_changed.emit(cameraMode)


################################
## Board Generation Pipeline
################################

func _clear_generated_nodes() -> void:
	if gridMap != null:
		gridMap.clear()
	if obstacles != null:
		for node in obstacles.get_children():
			if node is BoardNavigationObstacle:
				node.queue_free()
	if propsContainer != null:
		for child in propsContainer.get_children():
			child.queue_free()
	if decalManager != null:
		decalManager.clear_all()
	_space_dict.clear()
	cell_space_map.clear()
	space_cells_by_name.clear()
	sector_cells.clear()
	singleton_cells.clear()
	perimeter_cells.clear()
	vertical_decal_landmarks.clear()
	_building_cells.clear()
	_prop_nodes_by_cell.clear()
	_cell_swap_stacks.clear()


func generate_board() -> void:
	_clear_generated_nodes()
	if regionEditor == null or regionEditor.regions.is_empty() or spaceEditor == null or spaceEditor.normalSpace == null:
		return
	if gridMap != null and gridMap.mesh_library == null and meshLibrary != null:
		gridMap.mesh_library = meshLibrary

	regionEditor._build_region_map()
	if spaceEditor.specialSpaceEditor != null:
		spaceEditor.specialSpaceEditor._update_special_space_arrays()

	var rows: int = _calculate_cols()
	var columns: int = _calculate_rows()
	_max_grid_coord = Vector3i(rows, 0, columns)

	# 1. Place uniform base normalSpace tracks and environmental tiles
	for row in range(0, rows):
		for col in range(0, columns):
			var region: Region = _find_region(regionEditor.regions, row, col)
			if region != null:
				if _is_region_space_border(region, row, col):
					BoardGeneratorGridUtil.setSpaceByName(gridMap, spaceEditor.normalSpace, Vector3i(row, 0, col))
				else:
					BoardGeneratorGridUtil.setSpaceByName(gridMap, region.environmentSpace, Vector3i(row, 0, col))

	# 2. Connect adjacent regions with base track bridges
	_connect_normal_space_regions()

	# 3. Assign logical spaces (data-driven sector quotas or legacy tile-swapping placement)
	if use_uniform_sector_quotas:
		_assign_uniform_sector_spaces()
	else:
		_place_special_spaces()

	# 4. Place 3D Buildings and/or record Vertical Decal Landmarks
	_place_buildings()

	# 5. Populate environmental props across non-path tiles
	_place_props()

	# 6. Spawn opt-in ground & upright vertical decals via AceBoardDecalManager
	_ensure_decal_manager()
	if decalManager != null:
		decalManager.rebuild_from_board(self)


func _ensure_decal_manager() -> void:
	if decalManager != null and is_instance_valid(decalManager):
		return
	decalManager = get_node_or_null("Decals") as AceBoardDecalManager
	if decalManager == null:
		decalManager = AceBoardDecalManager.new()
		decalManager.name = "Decals"
		add_child(decalManager)


func set_camera_dolly_input(enabled: bool) -> void:
	if cameraDolly != null:
		cameraDolly.cameraEnabled = enabled


func _calculate_rows() -> int:
	var maxHeight: int = 0
	for region in regionEditor.regions:
		if region.height > maxHeight:
			maxHeight = region.height
	return maxHeight * regionEditor.mapHeight


func _calculate_cols() -> int:
	var maxWidth: int = 0
	for region in regionEditor.regions:
		if region.width > maxWidth:
			maxWidth = region.width
	return maxWidth * regionEditor.mapWidth


func _is_region_space_border(region: Region, row: int, col: int) -> bool:
	return ((row == region.space_height_range.x or row == region.space_height_range.y) or
			(col == region.space_width_range.x or col == region.space_width_range.y)) and \
			_is_in_subregion(region, row, col)


func _is_in_region(region: Region, row: int, col: int) -> bool:
	return region.region_height_range.x <= row \
		and region.region_height_range.y >= row \
		and region.region_width_range.x <= col \
		and region.region_width_range.y >= col


func _is_in_subregion(region: Region, row: int, col: int) -> bool:
	return region.space_height_range.x <= row \
		and region.space_height_range.y >= row \
		and region.space_width_range.x <= col \
		and region.space_width_range.y >= col


func _find_region(regionArr: Array[Region], row: int, col: int) -> Region:
	var filteredArr: Array[Region] = regionArr.filter(func(reg): return _is_in_region(reg, row, col))
	if filteredArr.size() > 0:
		return filteredArr[0]
	return null


func _connect_normal_space_regions() -> void:
	for r in range(regionEditor.mapHeight):
		for c in range(regionEditor.mapWidth):
			var region: Region = regionEditor.regionMap[r][c]
			if c + 1 < regionEditor.mapWidth:
				var destRegion: Region = regionEditor.regionMap[r][c + 1]
				_connect_regions(region, destRegion, Vector2i.RIGHT)
			if r + 1 < regionEditor.mapHeight:
				var destRegion: Region = regionEditor.regionMap[r + 1][c]
				_connect_regions(region, destRegion, Vector2i.DOWN)


func _connect_regions(start: Region, dest: Region, dir: Vector2i) -> void:
	if dir == Vector2i.RIGHT:
		var x: int = start.space_height_range.y
		var y: int = randi_range(start.space_width_range.x, start.space_width_range.y)
		var target_space := Vector3i(x, 0, y)
		var dest_space := Vector3i(dest.space_height_range.x, 0, y)
		while target_space != dest_space:
			target_space = target_space + Vector3i(dir.x, 0, dir.y)
			BoardGeneratorGridUtil.setSpaceByName(gridMap, spaceEditor.normalSpace, target_space)
	if dir == Vector2i.DOWN:
		var x: int = randi_range(start.space_height_range.x, start.space_height_range.y)
		var y: int = start.space_width_range.y
		var target_space := Vector3i(x, 0, y)
		var dest_space := Vector3i(x, 0, dest.space_width_range.x)
		while target_space != dest_space:
			target_space = target_space + Vector3i(dir.x, 0, dir.y)
			BoardGeneratorGridUtil.setSpaceByName(gridMap, spaceEditor.normalSpace, target_space)


################################
## Data-Driven Uniform Sector Quota Assignment
################################

func _assign_uniform_sector_spaces() -> void:
	randomize()
	var all_passable: Array[Vector3i] = BoardGeneratorGridUtil.getSpacesByName(gridMap, spaceEditor.normalSpace)
	if all_passable.is_empty():
		return

	var excluded_cells: Dictionary[Vector3i, bool] = {}

	# 1. Place all configured singleton SpecialSpaces (first closest to geometric center, additional spaced apart)
	if spaceEditor.specialSpaceEditor != null:
		var center := Vector2(float(_max_grid_coord.x) * 0.5, float(_max_grid_coord.z) * 0.5)
		for singleton in spaceEditor.specialSpaceEditor.singletonSpecialSpaces:
			var best_cell: Vector3i = Vector3i(-999, 0, -999)
			var best_dist_sq: float = INF
			for cell in all_passable:
				if excluded_cells.has(cell):
					continue
				var d_sq: float = Vector2(cell.x, cell.z).distance_squared_to(center)
				if d_sq < best_dist_sq:
					best_dist_sq = d_sq
					best_cell = cell
			if best_cell.x != -999:
				excluded_cells[best_cell] = true
				singleton_cells[singleton.name] = best_cell
				_register_cell_space(best_cell, singleton)

	# 2. Build a spaced repeating sector template purely from SpecialSpaceEditor.regularSpecialSpaces quotas
	var pattern: Array[Space] = _build_spaced_sector_pattern()

	# 3. Order remaining passable cells spatially around region loops + bridges so sectors are contiguous
	var ordered_cells: Array[Vector3i] = _order_passable_cells_into_sectors(all_passable, excluded_cells)

	# 4. Partition into sector_size chunks and assign spaces cleanly
	var chunk_len: int = maxi(1, pattern.size())
	var half_shift: int = int(chunk_len / 2)
	var sector_idx: int = 0
	var idx: int = 0
	while idx < ordered_cells.size():
		var chunk_end: int = mini(idx + chunk_len, ordered_cells.size())
		var chunk: Array[Vector3i] = []
		for j in range(idx, chunk_end):
			chunk.append(ordered_cells[j])
		sector_cells.append(chunk)

		var shift: int = (sector_idx % 2) * half_shift
		for k in range(chunk.size()):
			var sp: Space = pattern[(k + shift) % chunk_len]
			_register_cell_space(chunk[k], sp)

		sector_idx += 1
		idx = chunk_end

	# 5. Select equidistant outer-perimeter cells (generic ingress / respawn points)
	if perimeter_point_count > 0:
		perimeter_cells = _select_perimeter_cells(all_passable, excluded_cells, perimeter_point_count)

	AceLog.printLog([
		"AceBoardGenerator: Assigned %d passable cells across %d sectors (%d singletons, %d perimeter cells)" % [
			cell_space_map.size(),
			sector_cells.size(),
			singleton_cells.size(),
			perimeter_cells.size()
		]
	])


## Builds a maximally spaced repeating sector pattern of length [code]max(sector_size, sum(sector_quota))[/code]
## strictly honoring each regular [SpecialSpace]'s [member SpecialSpace.sector_quota], filling any remaining
## slots up to [member sector_size] with [member SpaceEditor.normalSpace].
func _build_spaced_sector_pattern() -> Array[Space]:
	var entries: Array[Dictionary] = []
	var quota_sum: int = 0

	if spaceEditor.specialSpaceEditor != null:
		var regs: Array[SpecialSpace] = spaceEditor.specialSpaceEditor.regularSpecialSpaces
		for sp in regs:
			if sp != null and sp.sector_quota > 0:
				entries.append({"space": sp, "count": sp.sector_quota})
				quota_sum += sp.sector_quota

	var target_len: int = maxi(1, maxi(sector_size, quota_sum))
	var normal_remainder: int = target_len - quota_sum

	if entries.is_empty():
		var fallback: Array[Space] = []
		for _i in range(target_len):
			fallback.append(spaceEditor.normalSpace)
		return fallback

	# Place rarest (lowest-count) spaces first at maximally spaced indices, then interleave common + normal spaces
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.count) < int(b.count)
	)

	var slots: Array[Space] = []
	slots.resize(target_len)

	# Pass 1: Spread rare spaces (count <= 2) at offsets maximizing distance from already-placed rare slots
	for entry in entries:
		var cnt: int = int(entry.count)
		if cnt > 2:
			continue
		var sp: Space = entry.space as Space
		var stride: float = float(target_len) / float(cnt)
		var best_offset: int = 0
		var best_min_dist: int = -1
		for offset in range(target_len):
			var valid: bool = true
			var min_dist: int = target_len
			for j in range(cnt):
				var candidate: int = (offset + int(round(float(j) * stride))) % target_len
				if slots[candidate] != null:
					valid = false
					break
				for occ in range(target_len):
					if slots[occ] != null:
						var diff: int = absi(candidate - occ)
						var circ: int = mini(diff, target_len - diff)
						min_dist = mini(min_dist, circ)
			if valid and min_dist > best_min_dist:
				best_min_dist = min_dist
				best_offset = offset
		for j in range(cnt):
			var ideal: int = (best_offset + int(round(float(j) * stride))) % target_len
			var placed_idx: int = _find_nearest_free_slot(slots, ideal)
			if placed_idx >= 0:
				slots[placed_idx] = sp

	# Pass 2: Interleave remaining higher-count spaces and unreplaced normalSpace slots without adjacent clumping
	var fill_entries: Array[Dictionary] = []
	for entry in entries:
		if int(entry.count) > 2:
			fill_entries.append({"space": entry.space, "remaining": int(entry.count)})
	if normal_remainder > 0 and spaceEditor.normalSpace != null:
		fill_entries.append({"space": spaceEditor.normalSpace, "remaining": normal_remainder})

	for i in range(target_len):
		if slots[i] != null:
			continue
		var prev_space: Space = slots[i - 1] if i > 0 else null
		var next_space: Space = slots[(i + 1) % target_len]
		var best_idx: int = -1
		var best_rem: int = -1

		# First try to pick the highest-remaining entry that doesn't match immediate neighbors
		for k in range(fill_entries.size()):
			var rem: int = int(fill_entries[k].remaining)
			if rem <= 0:
				continue
			var cand_sp: Space = fill_entries[k].space as Space
			if cand_sp != prev_space and cand_sp != next_space and rem > best_rem:
				best_rem = rem
				best_idx = k

		# Fallback: pick highest-remaining entry even if it touches a neighbor
		if best_idx < 0:
			for k in range(fill_entries.size()):
				var rem: int = int(fill_entries[k].remaining)
				if rem > best_rem:
					best_rem = rem
					best_idx = k

		if best_idx >= 0:
			fill_entries[best_idx].remaining = int(fill_entries[best_idx].remaining) - 1
			slots[i] = fill_entries[best_idx].space as Space
		else:
			slots[i] = spaceEditor.normalSpace

	return slots


func _find_nearest_free_slot(slots: Array[Space], ideal_idx: int) -> int:
	var n: int = slots.size()
	for offset in range(n):
		var forward: int = (ideal_idx + offset) % n
		if slots[forward] == null:
			return forward
		var backward: int = (ideal_idx - offset + n) % n
		if slots[backward] == null:
			return backward
	return -1


func _order_passable_cells_into_sectors(all_passable: Array[Vector3i], excluded_cells: Dictionary[Vector3i, bool]) -> Array[Vector3i]:
	var remaining: Dictionary[Vector3i, bool] = {}
	for cell in all_passable:
		if not excluded_cells.has(cell):
			remaining[cell] = true

	var ordered: Array[Vector3i] = []

	for region in regionEditor.regions:
		var rx_min: int = region.space_height_range.x
		var rx_max: int = region.space_height_range.y
		var rz_min: int = region.space_width_range.x
		var rz_max: int = region.space_width_range.y

		var loop_cells: Array[Vector3i] = []
		for x in range(rx_min, rx_max + 1):
			loop_cells.append(Vector3i(x, 0, rz_min))
		for z in range(rz_min + 1, rz_max + 1):
			loop_cells.append(Vector3i(rx_max, 0, z))
		for x in range(rx_max - 1, rx_min - 1, -1):
			loop_cells.append(Vector3i(x, 0, rz_max))
		for z in range(rz_max - 1, rz_min, -1):
			loop_cells.append(Vector3i(rx_min, 0, z))

		for c in loop_cells:
			if remaining.has(c):
				ordered.append(c)
				remaining.erase(c)

	var bridges: Array[Vector3i] = []
	for c in remaining.keys():
		bridges.append(c)
	bridges.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return a.x < b.x if a.x != b.x else a.z < b.z
	)
	ordered.append_array(bridges)
	return ordered


func _select_perimeter_cells(all_passable: Array[Vector3i], excluded_cells: Dictionary[Vector3i, bool], count: int) -> Array[Vector3i]:
	var min_x: int = 999999
	var max_x: int = -999999
	var min_z: int = 999999
	var max_z: int = -999999
	for cell in all_passable:
		min_x = mini(min_x, cell.x)
		max_x = maxi(max_x, cell.x)
		min_z = mini(min_z, cell.z)
		max_z = maxi(max_z, cell.z)

	var perimeter: Array[Vector3i] = []
	for cell in all_passable:
		if excluded_cells.has(cell):
			continue
		if cell.x == min_x or cell.x == max_x or cell.z == min_z or cell.z == max_z:
			perimeter.append(cell)

	if perimeter.is_empty():
		return []

	var center := Vector2(float(min_x + max_x) * 0.5, float(min_z + max_z) * 0.5)
	perimeter.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		var ang_a: float = atan2(float(a.z) - center.y, float(a.x) - center.x)
		var ang_b: float = atan2(float(b.z) - center.y, float(b.x) - center.x)
		return ang_a < ang_b
	)

	var picks: Array[Vector3i] = []
	var actual_count: int = mini(count, perimeter.size())
	for i in range(actual_count):
		var pick_idx: int = int(floor(float(i) * float(perimeter.size()) / float(actual_count)))
		var candidate: Vector3i = perimeter[pick_idx]
		if not picks.has(candidate):
			picks.append(candidate)
	return picks


func _register_cell_space(cell: Vector3i, space: Space) -> void:
	if space == null:
		return
	var flat := Vector3i(cell.x, 0, cell.z)
	cell_space_map[flat] = space
	if not space_cells_by_name.has(space.name):
		space_cells_by_name[space.name] = []
	space_cells_by_name[space.name].append(flat)
	BoardGeneratorGridUtil.add_vector3i_to_space_dict(_space_dict, space, flat)


################################
## Legacy Special Space Placement (when use_uniform_sector_quotas == false)
################################

func _place_special_spaces() -> void:
	randomize()
	var normal_places_arr: Array[Vector3i] = BoardGeneratorGridUtil.getSpacesByName(gridMap, spaceEditor.normalSpace)
	normal_places_arr.shuffle()
	_place_singleton_special_spaces(normal_places_arr)
	_place_regional_special_spaces(normal_places_arr)
	for remaining_cell in normal_places_arr:
		_register_cell_space(remaining_cell, spaceEditor.normalSpace)


func _place_singleton_special_spaces(normal_spaces: Array[Vector3i]) -> void:
	for singleton in spaceEditor.specialSpaceEditor.singletonSpecialSpaces:
		if normal_spaces.is_empty():
			break
		var target_space: Vector3i = normal_spaces.pop_back()
		BoardGeneratorGridUtil.setSpaceByName(gridMap, singleton, target_space, Enum.Orientation3D.ROTATE_Y_0)
		singleton_cells[singleton.name] = target_space
		_register_cell_space(target_space, singleton)


func _place_regional_special_spaces(normal_spaces: Array[Vector3i]) -> void:
	var regional_spaces: Array[SpecialSpace] = spaceEditor.specialSpaceEditor.regionSpecialSpaces.duplicate(true)
	if regional_spaces.is_empty():
		return
	var region_dict: Dictionary[int, Variant] = {}
	var regions: Array[Region] = regionEditor.regions.duplicate()
	var spaces_to_return: Array[Vector3i] = []

	while regions.size() > 0 and normal_spaces.size() > 0:
		var target_space: Vector3i = normal_spaces.pop_back()
		var space_added: bool = false
		for region in regions:
			if _is_in_region(region, target_space.x, target_space.z):
				if not region_dict.has(region.id):
					region_dict[region.id] = [] as Array[Vector3i]
				(region_dict[region.id] as Array[Vector3i]).push_back(target_space)
				space_added = true
				break
		if not space_added:
			spaces_to_return.append(target_space)
		for region_id in region_dict:
			if region_dict.get(region_id).size() == regional_spaces.size():
				var region_to_remove: Region = AceArrayUtil.findFirst(regions, func(reg: Region): return reg.id == region_id)
				if region_to_remove != null:
					regions.erase(region_to_remove)

	for region_id in region_dict:
		regional_spaces.shuffle()
		for i in range(regional_spaces.size()):
			var loc: Vector3i = region_dict.get(region_id)[i]
			BoardGeneratorGridUtil.setSpaceByName(gridMap, regional_spaces[i], loc, Enum.Orientation3D.ROTATE_Y_0)
			_register_cell_space(loc, regional_spaces[i])

	normal_spaces.append_array(spaces_to_return)


################################
## Buildings & Vertical Decal Landmarks
################################

func _place_buildings() -> void:
	# 1. Place any 3D buildings (and paired vertical decals) configured in BuildingEditor
	if spaceEditor != null and spaceEditor.buildingEditor != null:
		var building_arr: Array[Building] = spaceEditor.buildingEditor.buildings
		for building in building_arr:
			if building == null:
				continue

			var target_cells: Array[Vector3i] = []
			if not building.target_space_name.is_empty() and space_cells_by_name.has(building.target_space_name):
				target_cells = get_cells_for_space(building.target_space_name)
			elif building.spaceIndex >= 0:
				target_cells = gridMap.get_used_cells_by_item(building.spaceIndex)

			for space_cell in target_cells:
				_apply_landmark_for_cell(space_cell, building)

	# 2. Register standalone vertical decal landmarks enabled directly on Space / SpecialSpace resources
	for space_cell in cell_space_map.keys():
		if vertical_decal_landmarks.has(space_cell):
			continue
		var sp: Space = cell_space_map[space_cell]
		if sp != null and sp.show_vertical_decal:
			_register_vertical_decal_for_cell(space_cell, sp)


func _apply_landmark_for_cell(space_cell: Vector3i, building: Building) -> void:
	var sp: Space = get_space_at_cell(space_cell)
	var want_mesh: bool = (building.visual_mode == Building.VisualMode.BUILDING_MESH or building.visual_mode == Building.VisualMode.BOTH)
	var want_vertical: bool = (
		building.visual_mode == Building.VisualMode.VERTICAL_DECAL
		or building.visual_mode == Building.VisualMode.BOTH
		or (sp != null and sp.show_vertical_decal)
	)

	var adj_info: Dictionary = _find_adjacent_landmark_cell(space_cell)
	var has_adj: bool = adj_info.get("found", false)
	var adj_cell: Vector3i = adj_info.get("cell", space_cell)
	var orientation: int = adj_info.get("orientation", Enum.Orientation3D.ROTATE_Y_0)

	var placed_mesh: bool = false
	if want_mesh and has_adj and building.buildingIndex >= 0:
		_clear_prop_at_cell(adj_cell)
		gridMap.set_cell_item(Vector3i(adj_cell.x, 1, adj_cell.z), building.buildingIndex, orientation)
		_building_cells[Vector3i(adj_cell.x, 0, adj_cell.z)] = true
		placed_mesh = true

	if want_vertical:
		var anchor: Vector3i = adj_cell if has_adj else space_cell
		if has_adj:
			_clear_prop_at_cell(adj_cell)
			_building_cells[Vector3i(adj_cell.x, 0, adj_cell.z)] = true
		vertical_decal_landmarks[space_cell] = {
			"anchor_cell": anchor,
			"building": building,
			"space": sp,
			"has_building_mesh": placed_mesh
		}


func _register_vertical_decal_for_cell(space_cell: Vector3i, sp: Space) -> void:
	var adj_info: Dictionary = _find_adjacent_landmark_cell(space_cell)
	var has_adj: bool = adj_info.get("found", false)
	var adj_cell: Vector3i = adj_info.get("cell", space_cell)
	var anchor: Vector3i = adj_cell if has_adj else space_cell
	if has_adj:
		_clear_prop_at_cell(adj_cell)
		_building_cells[Vector3i(adj_cell.x, 0, adj_cell.z)] = true
	vertical_decal_landmarks[space_cell] = {
		"anchor_cell": anchor,
		"building": null,
		"space": sp,
		"has_building_mesh": false
	}


func _clear_prop_at_cell(cell: Vector3i) -> void:
	var flat := Vector3i(cell.x, 0, cell.z)
	if _prop_nodes_by_cell.has(flat):
		var prop_node: Node3D = _prop_nodes_by_cell[flat]
		if is_instance_valid(prop_node):
			prop_node.queue_free()
		_prop_nodes_by_cell.erase(flat)


func _find_adjacent_landmark_cell(target: Vector3i) -> Dictionary:
	var candidates: Array[Dictionary] = [
		{"cell": target + Vector3i(0, 0, -1), "orientation": Enum.Orientation3D.ROTATE_Y_180}, # North
		{"cell": target + Vector3i(1, 0, 0), "orientation": Enum.Orientation3D.ROTATE_Y_270},  # East
		{"cell": target + Vector3i(-1, 0, 0), "orientation": Enum.Orientation3D.ROTATE_Y_90},  # West
		{"cell": target + Vector3i(0, 0, 1), "orientation": Enum.Orientation3D.ROTATE_Y_0}     # South
	]
	# First pass: strictly prefer environmental cells with no building, vertical decal, OR prop
	for cand in candidates:
		var c: Vector3i = cand.cell
		var tile_id: int = gridMap.get_cell_item(c)
		if tile_id in spaceEditor.environmentTileIndices and not _building_cells.has(c) and not _prop_nodes_by_cell.has(c):
			return {"found": true, "cell": c, "orientation": cand.orientation}
	# Fallback (dynamic mid-match spawn if all adjacent env cells already have props): pick a non-building cell (caller clears prop)
	for cand in candidates:
		var c: Vector3i = cand.cell
		var tile_id: int = gridMap.get_cell_item(c)
		if tile_id in spaceEditor.environmentTileIndices and not _building_cells.has(c):
			return {"found": true, "cell": c, "orientation": cand.orientation}
	return {"found": false, "cell": target, "orientation": Enum.Orientation3D.ROTATE_Y_0}


################################
## Environmental Prop Placement
################################

func _place_props() -> void:
	if propsContainer == null or regionEditor == null:
		return

	for region in regionEditor.regions:
		if region == null or region.environmentSpace == null:
			continue
		var min_p: int = maxi(0, region.minProps)
		var max_p: int = maxi(min_p, region.maxProps)
		if max_p <= 0:
			continue

		var prop_pool: Array[RegionProp] = _resolve_region_prop_pool(region)
		if prop_pool.is_empty():
			continue

		var env_cells: Array[Vector3i] = []
		for x in range(region.region_height_range.x, region.region_height_range.y + 1):
			for z in range(region.region_width_range.x, region.region_width_range.y + 1):
				var cell := Vector3i(x, 0, z)
				if cell_space_map.has(cell) or _building_cells.has(cell):
					continue
				var tile_id: int = gridMap.get_cell_item(cell)
				if tile_id in spaceEditor.environmentTileIndices:
					if _building_cells.has(Vector3i(x, 0, z - 1)):
						continue
					env_cells.append(cell)

		if env_cells.is_empty():
			continue

		env_cells.shuffle()
		var target_count: int = mini(randi_range(min_p, max_p), env_cells.size())
		var total_weight: int = 0
		for rp in prop_pool:
			total_weight += maxi(1, rp.weight)

		for i in range(target_count):
			var chosen_prop: RegionProp = _pick_weighted_prop(prop_pool, total_weight)
			if chosen_prop == null or chosen_prop.image == null:
				continue
			var prop_node := RegionPropScene.new(chosen_prop, env_cells[i])
			prop_node.name = "Prop_%s_%d" % [region.environmentSpace.name, i]
			propsContainer.add_child(prop_node)
			_prop_nodes_by_cell[env_cells[i]] = prop_node


func _resolve_region_prop_pool(region: Region) -> Array[RegionProp]:
	var pool: Array[RegionProp] = []
	for rp in region.propList:
		if rp != null and rp.image != null:
			pool.append(rp)
	if not pool.is_empty():
		return pool

	var dir_path: String = region.prop_directory
	if dir_path.is_empty():
		return pool

	if _cached_dir_props.has(dir_path):
		for cached_rp in _cached_dir_props[dir_path]:
			pool.append(cached_rp as RegionProp)
		return pool

	var dir := DirAccess.open(dir_path)
	if dir == null:
		return pool

	var loaded: Array[RegionProp] = []
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		var lower: String = fname.to_lower()
		if not dir.current_is_dir() and (lower.ends_with(".png") or lower.ends_with(".webp") or lower.ends_with(".svg")):
			var full_path: String = "%s/%s" % [dir_path, fname]
			var tex: Texture2D = load(full_path) as Texture2D
			if tex != null:
				var rp := RegionProp.new()
				rp.image = tex
				rp.y_pos = 0.0
				rp.scale = Vector3.ONE
				rp.weight = 1
				loaded.append(rp)
		fname = dir.get_next()
	dir.list_dir_end()

	_cached_dir_props[dir_path] = loaded
	return loaded


func _pick_weighted_prop(pool: Array[RegionProp], total_weight: int) -> RegionProp:
	if pool.is_empty():
		return null
	var roll: int = randi_range(1, maxi(1, total_weight))
	var acc: int = 0
	for rp in pool:
		acc += maxi(1, rp.weight)
		if roll <= acc:
			return rp
	return pool[0]


func _get_spaces_in_viewport(minLoc: Vector3i, maxLoc: Vector3i) -> Array[BoardGeneratorGridUtil.GridPOI]:
	var spaces_in_view: Array[BoardGeneratorGridUtil.GridPOI] = []
	for space in _space_dict:
		var space_locs: BoardGeneratorGridUtil.Vector3iArray = _space_dict[space]
		var space_locs_in_view: Array[Vector3i] = space_locs.array.filter(
			func(vect: Vector3i): return vect.x >= minLoc.x and vect.x <= maxLoc.x and vect.z >= minLoc.z and vect.z <= maxLoc.z
		)
		for loc in space_locs_in_view:
			var grid_POI := BoardGeneratorGridUtil.GridPOI.new()
			grid_POI.space = space
			grid_POI.location = loc
			spaces_in_view.append(grid_POI)
	return spaces_in_view
