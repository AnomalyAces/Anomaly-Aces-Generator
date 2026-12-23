@tool
class_name AceBoardDecalManager extends Node3D
## Game-agnostic decal & vertical landmark renderer owned by [AceBoardGenerator].
##
## Spawns opt-in tile-fitted ground [Decal]s and upright billboarded vertical decals ([QuadMesh] + [Label3D])
## driven directly by [Space], [Building], and [SpecialSpaceEditor] configuration, and exposes a generic
## runtime override and named overlay-layer API for game-specific state visuals.

const UNCHANGED_LABEL: String = "__ACE_UNCHANGED__"
const LAYER_PATH_STEPS: StringName = &"_ace_path_steps"
const LAYER_PATH_DESTS: StringName = &"_ace_path_dests"

var _ground_container: Node3D
var _vertical_container: Node3D
var _overlays_root: Node3D

var _ground_decals_by_cell: Dictionary[Vector3i, Decal] = {}
var _vertical_decals_by_cell: Dictionary[Vector3i, Dictionary] = {}
var _overlay_containers: Dictionary[StringName, Node3D] = {}
var _overlay_decals: Dictionary[StringName, Dictionary] = {} # layer_name -> Dictionary[Vector3i, Decal]

var _selection_reticle_decal: Decal = null
var _selection_reticle_cell: Vector3i = Vector3i(-999, 0, -999)
var _selection_pulse_time: float = 0.0

var _procedural_cache: Dictionary[String, ImageTexture] = {}
var _recolor_cache: Dictionary[String, ImageTexture] = {}
var _board_ref: AceBoardGenerator = null
var _space_editor_ref: SpaceEditor = null
var _special_space_editor_ref: SpecialSpaceEditor = null


func _ready() -> void:
	_ensure_containers()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _selection_reticle_decal != null and is_instance_valid(_selection_reticle_decal) and _selection_reticle_decal.visible:
		var base_scale: float = _get_selection_reticle_scale()
		if _is_selection_reticle_pulse_enabled():
			_selection_pulse_time += delta
			var amp: float = _get_selection_reticle_pulse_amplitude()
			var spd: float = _get_selection_reticle_pulse_speed()
			var s: float = base_scale + amp * sin(_selection_pulse_time * spd)
			_selection_reticle_decal.size = Vector3(s, 0.85, s)
			_selection_reticle_decal.emission_energy = 0.42 + 0.14 * (0.5 + 0.5 * sin(_selection_pulse_time * spd))
		else:
			_selection_reticle_decal.size = Vector3(base_scale, 0.85, base_scale)
			_selection_reticle_decal.emission_energy = 0.48


func _ensure_containers() -> void:
	if _ground_container == null or not is_instance_valid(_ground_container):
		_ground_container = get_node_or_null("GroundDecals") as Node3D
		if _ground_container == null:
			_ground_container = Node3D.new()
			_ground_container.name = "GroundDecals"
			add_child(_ground_container)
	if _vertical_container == null or not is_instance_valid(_vertical_container):
		_vertical_container = get_node_or_null("VerticalDecals") as Node3D
		if _vertical_container == null:
			_vertical_container = Node3D.new()
			_vertical_container.name = "VerticalDecals"
			add_child(_vertical_container)
	if _overlays_root == null or not is_instance_valid(_overlays_root):
		_overlays_root = get_node_or_null("OverlayLayers") as Node3D
		if _overlays_root == null:
			_overlays_root = Node3D.new()
			_overlays_root.name = "OverlayLayers"
			add_child(_overlays_root)


################################
## Automatic Board Generation API
################################

## Rebuilds all ground decals and upright vertical decals from [param board]'s logical space map
## and vertical landmark registry, respecting [SpecialSpaceEditor]'s opt-in enable toggles.
func rebuild_from_board(board: AceBoardGenerator) -> void:
	_ensure_containers()
	clear_all()
	_board_ref = board
	_bind_special_space_editor(board)
	if board == null:
		return

	var normal_name: String = ""
	if board.spaceEditor != null and board.spaceEditor.normalSpace != null:
		normal_name = board.spaceEditor.normalSpace.name

	if _is_ground_decals_enabled():
		var include_normal: bool = _is_normal_space_decals_enabled()
		for cell in board.cell_space_map.keys():
			var space: Space = board.cell_space_map[cell]
			if space == null:
				continue
			var is_normal: bool = _is_normal_space(space, normal_name)
			if is_normal and not include_normal:
				continue
			var decal: Decal = _create_ground_decal(cell, space, is_normal)
			_ground_container.add_child(decal)
			_ground_decals_by_cell[Vector3i(cell.x, 0, cell.z)] = decal

	if _is_vertical_decals_enabled():
		for space_cell in board.vertical_decal_landmarks.keys():
			var info: Dictionary = board.vertical_decal_landmarks[space_cell]
			var entry: Dictionary = _create_vertical_decal(space_cell, info)
			_vertical_decals_by_cell[Vector3i(space_cell.x, 0, space_cell.z)] = entry


## Rebuilds the ground decal and vertical decal for a single [param cell] after a dynamic space update.
func refresh_cell(board: AceBoardGenerator, cell: Vector3i) -> void:
	_ensure_containers()
	if board == null:
		return
	_board_ref = board
	_bind_special_space_editor(board)
	var flat := Vector3i(cell.x, 0, cell.z)

	if _ground_decals_by_cell.has(flat):
		var old_d: Decal = _ground_decals_by_cell[flat]
		if is_instance_valid(old_d):
			old_d.queue_free()
		_ground_decals_by_cell.erase(flat)

	if _vertical_decals_by_cell.has(flat):
		var old_root: Node3D = _vertical_decals_by_cell[flat].get("root") as Node3D
		if is_instance_valid(old_root):
			old_root.queue_free()
		_vertical_decals_by_cell.erase(flat)

	var normal_name: String = ""
	if board.spaceEditor != null and board.spaceEditor.normalSpace != null:
		normal_name = board.spaceEditor.normalSpace.name

	var space: Space = board.get_space_at_cell(flat)
	if space != null and _is_ground_decals_enabled():
		var is_normal: bool = _is_normal_space(space, normal_name)
		if not is_normal or _is_normal_space_decals_enabled():
			var decal: Decal = _create_ground_decal(flat, space, is_normal)
			_ground_container.add_child(decal)
			_ground_decals_by_cell[flat] = decal

	if _is_vertical_decals_enabled() and board.vertical_decal_landmarks.has(flat):
		var info: Dictionary = board.vertical_decal_landmarks[flat]
		_vertical_decals_by_cell[flat] = _create_vertical_decal(flat, info)


## Frees all generated ground decals, vertical decals, custom overlay layers, and active reticle.
func clear_all() -> void:
	_ensure_containers()
	for container in [_ground_container, _vertical_container, _overlays_root]:
		if container != null and is_instance_valid(container):
			for child in container.get_children():
				child.queue_free()
	_ground_decals_by_cell.clear()
	_vertical_decals_by_cell.clear()
	_overlay_containers.clear()
	_overlay_decals.clear()
	clear_selection_reticle()


################################
## Query & Generic Runtime Override API
################################

## Returns the spawned ground [Decal] at [param cell], or null if none exists.
func get_ground_decal(cell: Vector3i) -> Decal:
	var flat := Vector3i(cell.x, 0, cell.z)
	var d: Decal = _ground_decals_by_cell.get(flat, null)
	return d if (d != null and is_instance_valid(d)) else null


## Returns all currently spawned base ground [Decal] nodes.
func get_all_ground_decals() -> Array[Decal]:
	var out: Array[Decal] = []
	for d in _ground_decals_by_cell.values():
		if is_instance_valid(d):
			out.append(d)
	return out


## Returns the vertical decal metadata dictionary at [param cell] (empty if none exists).
func get_vertical_decal_entry(cell: Vector3i) -> Dictionary:
	return _vertical_decals_by_cell.get(Vector3i(cell.x, 0, cell.z), {})


## Returns the number of spawned vertical decals.
func get_vertical_decal_count() -> int:
	return _vertical_decals_by_cell.size()


## Temporarily overrides the ground [Decal] texture, modulation color, and/or emission energy at [param cell].
## Pass null / Color(-1,-1,-1,-1) / -1.0 for any field you want to leave unchanged.
func set_cell_ground_override(
	cell: Vector3i,
	texture: Texture2D = null,
	modulate: Color = Color(-1, -1, -1, -1),
	emission_energy: float = -1.0
) -> void:
	var d: Decal = get_ground_decal(cell)
	if d == null:
		return
	if texture != null:
		d.texture_albedo = texture
		d.texture_emission = texture
	if modulate.r >= 0.0:
		d.modulate = modulate
	if emission_energy >= 0.0:
		d.emission_energy = emission_energy


## Restores the ground [Decal] at [param cell] to its original [Space] texture, modulation, and emission.
func clear_cell_ground_override(cell: Vector3i) -> void:
	var d: Decal = get_ground_decal(cell)
	if d == null:
		return
	var base_tex: Texture2D = d.get_meta("base_texture", null) as Texture2D
	if base_tex != null:
		d.texture_albedo = base_tex
		d.texture_emission = base_tex
	d.modulate = d.get_meta("base_modulate", Color.WHITE) as Color
	d.emission_energy = float(d.get_meta("base_emission", _get_decal_emission_energy()))


## Temporarily overrides the vertical decal texture, tint, and/or floating label text at [param cell].
## Pass null / Color(-1,-1,-1,-1) / [constant UNCHANGED_LABEL] to leave a property unchanged.
func set_cell_vertical_override(
	cell: Vector3i,
	texture: Texture2D = null,
	tint: Color = Color(-1, -1, -1, -1),
	label_text: String = UNCHANGED_LABEL,
	persist_as_base: bool = false
) -> void:
	var flat := Vector3i(cell.x, 0, cell.z)
	if not _vertical_decals_by_cell.has(flat):
		return
	var entry: Dictionary = _vertical_decals_by_cell[flat]
	var mat: Material = entry.get("material") as Material
	var lbl: Label3D = entry.get("label") as Label3D

	var eff_tex: Texture2D = texture if texture != null else (entry.get("active_texture", entry.get("base_texture")) as Texture2D)
	var eff_tint: Color = tint if tint.r >= 0.0 else (entry.get("active_tint", entry.get("base_tint", Color.WHITE)) as Color)

	if mat != null:
		apply_material_params(mat, eff_tex, eff_tint, -1.0)
	if lbl != null and is_instance_valid(lbl):
		if label_text != UNCHANGED_LABEL:
			lbl.text = label_text
		if tint.r >= 0.0:
			lbl.modulate = eff_tint

	entry["active_texture"] = eff_tex
	entry["active_tint"] = eff_tint
	if persist_as_base:
		if texture != null:
			entry["base_texture"] = texture
		if tint.r >= 0.0:
			entry["base_tint"] = tint
		if label_text != UNCHANGED_LABEL:
			entry["base_label"] = label_text


## Restores the vertical decal at [param cell] to its original base texture, tint, and label text.
func clear_cell_vertical_override(cell: Vector3i) -> void:
	var flat := Vector3i(cell.x, 0, cell.z)
	if not _vertical_decals_by_cell.has(flat):
		return
	var entry: Dictionary = _vertical_decals_by_cell[flat]
	var mat: Material = entry.get("material") as Material
	var lbl: Label3D = entry.get("label") as Label3D
	var base_tex: Texture2D = entry.get("base_texture") as Texture2D
	var base_tint: Color = entry.get("base_tint", Color.WHITE) as Color
	var base_label: String = String(entry.get("base_label", ""))

	if mat != null and base_tex != null:
		apply_material_params(mat, base_tex, base_tint, -1.0)
	if lbl != null and is_instance_valid(lbl):
		lbl.text = base_label
		lbl.modulate = base_tint

	entry["active_texture"] = base_tex
	entry["active_tint"] = base_tint


################################
## SwappableSpace Stack Rendering API
################################

## Recomputes [param cell]'s ground and vertical decal visuals from its base [Space] plus
## the ordered [param swap_stack] (each entry: { "space": SwappableSpace, "remaining_turns": int, "params": Dictionary }).
## Passing an empty stack cleanly restores the cell's original base [Space] visuals.
func apply_swapped_space_stack(cell: Vector3i, swap_stack: Array) -> void:
	var flat := Vector3i(cell.x, 0, cell.z)

	# 1. Start from the cell's original base ground decal
	clear_cell_ground_override(flat)

	# 2. Remove any temporary vertical decal spawned by a previous swap if no active swap requests one
	var needs_temp_vertical: bool = false
	for raw_entry in swap_stack:
		var sw_check: SwappableSpace = (raw_entry as Dictionary).get("space") as SwappableSpace
		if sw_check != null and sw_check.show_vertical_decal:
			needs_temp_vertical = true
			break

	if _vertical_decals_by_cell.has(flat):
		var existing_entry: Dictionary = _vertical_decals_by_cell[flat]
		if bool(existing_entry.get("is_temp_swap", false)):
			if not needs_temp_vertical:
				var old_root: Node3D = existing_entry.get("root") as Node3D
				if is_instance_valid(old_root):
					old_root.queue_free()
				_vertical_decals_by_cell.erase(flat)
		else:
			clear_cell_vertical_override(flat)

	if swap_stack.is_empty():
		return

	# 3. Apply active swaps cleanly in bottom-to-top stack order
	for raw_entry in swap_stack:
		var entry: Dictionary = raw_entry as Dictionary
		var sw: SwappableSpace = entry.get("space") as SwappableSpace
		if sw == null:
			continue
		var params: Dictionary = entry.get("params", {}) as Dictionary
		var rem_turns: int = int(entry.get("remaining_turns", 0))

		# Ground decal replacement
		var g_tex: Texture2D = sw.decal_texture
		if g_tex == null:
			g_tex = _get_or_bake_generic_ground_texture(sw.decal_color, false)

		var g_mod: Color = Color.WHITE
		if params.has("tint") and params["tint"] is Color:
			g_mod = params["tint"] as Color
		elif sw.tint_ground_decal or (sw.decal_texture != null and _is_tint_custom_ground_decals()):
			g_mod = sw.decal_color

		var g_em: float = sw.ground_emission_override
		set_cell_ground_override(flat, g_tex, g_mod, g_em)

		# Vertical decal replacement (or temporary spawn when sw.show_vertical_decal is enabled)
		var has_vert_override: bool = (
			sw.vertical_decal_texture != null
			or not sw.vertical_decal_label.strip_edges().is_empty()
			or sw.vertical_decal_tint != Color.WHITE
			or sw.show_vertical_decal
		)
		if not _vertical_decals_by_cell.has(flat) and sw.show_vertical_decal and _is_vertical_decals_enabled():
			var temp_info: Dictionary = {
				"anchor_cell": flat,
				"building": null,
				"space": sw,
				"has_building_mesh": false
			}
			var temp_entry: Dictionary = _create_vertical_decal(flat, temp_info)
			temp_entry["is_temp_swap"] = true
			_vertical_decals_by_cell[flat] = temp_entry

		if _vertical_decals_by_cell.has(flat) and has_vert_override:
			var v_label: String = UNCHANGED_LABEL
			if params.has("label"):
				v_label = String(params["label"])
			elif not sw.vertical_decal_label.strip_edges().is_empty():
				var value_str: String = str(params.get("value", rem_turns))
				v_label = sw.vertical_decal_label.replace("{value}", value_str)
			elif sw.show_vertical_decal and not sw.displayName.strip_edges().is_empty():
				v_label = sw.displayName.to_upper()

			var v_tint: Color = Color(-1, -1, -1, -1)
			if params.has("vertical_tint") and params["vertical_tint"] is Color:
				v_tint = params["vertical_tint"] as Color
			elif sw.vertical_decal_tint != Color.WHITE:
				v_tint = sw.vertical_decal_tint
			elif params.has("tint") and params["tint"] is Color:
				v_tint = params["tint"] as Color

			set_cell_vertical_override(flat, sw.vertical_decal_texture, v_tint, v_label, false)


################################
## Movement Path Preview & Selection Reticle API
################################

## Renders movement path stepping markers and reachable destination brackets (with optional warning
## recoloring on [param warning_destinations]), configured via [SpaceEditor]'s Path Preview Decals exports.
func show_path_preview(
	step_cells: Array[Vector3i],
	destination_cells: Array[Vector3i],
	warning_destinations: Array[Vector3i] = []
) -> void:
	clear_path_preview()
	var default_col: Color = _get_path_default_color()
	var warn_col: Color = _get_path_warning_color()
	var emission: float = _get_path_emission()

	var step_custom: Texture2D = _get_path_step_texture()
	var dest_custom: Texture2D = _get_path_destination_texture()
	var step_tex: Texture2D = step_custom if step_custom != null else _get_or_bake_fallback_diamond(default_col)
	var dest_tex: Texture2D = dest_custom if dest_custom != null else _get_or_bake_fallback_brackets(default_col)
	var warn_dest_tex: Texture2D = (
		get_or_bake_recolored_texture(dest_custom, warn_col, "path_warn_dest")
		if dest_custom != null else
		_get_or_bake_fallback_brackets(warn_col)
	)

	var dest_lookup: Dictionary[Vector3i, bool] = {}
	for d in destination_cells:
		dest_lookup[Vector3i(d.x, 0, d.z)] = true

	var warn_lookup: Dictionary[Vector3i, bool] = {}
	for w in warning_destinations:
		warn_lookup[Vector3i(w.x, 0, w.z)] = true

	for cell in step_cells:
		var flat := Vector3i(cell.x, 0, cell.z)
		if dest_lookup.has(flat):
			continue
		set_overlay_decal(LAYER_PATH_STEPS, flat, step_tex, Color.WHITE, 0.92, 1.06, emission * 0.85)

	for cell in destination_cells:
		var flat := Vector3i(cell.x, 0, cell.z)
		var is_warn: bool = warn_lookup.has(flat)
		var use_tex: Texture2D = warn_dest_tex if is_warn else dest_tex
		set_overlay_decal(LAYER_PATH_DESTS, flat, use_tex, Color.WHITE, 0.96, 1.07, emission * (1.25 if is_warn else 1.0))


## Clears all active movement path preview decals.
func clear_path_preview() -> void:
	clear_overlay_layer(LAYER_PATH_STEPS)
	clear_overlay_layer(LAYER_PATH_DESTS)


## Positions and displays the animated board selection/inspect reticle on [param cell],
## configured via [SpaceEditor]'s Selection Reticle exports.
func set_selection_reticle(cell: Vector3i, accent_color: Color = Color(-1, -1, -1, -1)) -> void:
	_ensure_containers()
	var flat := Vector3i(cell.x, 0, cell.z)
	var custom_tex: Texture2D = _get_selection_reticle_texture()
	var col: Color = accent_color if accent_color.r >= 0.0 else _get_selection_reticle_color()
	var use_custom: bool = (custom_tex != null)
	var proc_col: Color = Color(1.0, 0.88, 0.28, 1.0) if col.is_equal_approx(Color.WHITE) else col
	var tex: Texture2D = custom_tex if use_custom else _get_or_bake_fallback_brackets(proc_col)
	var base_scale: float = _get_selection_reticle_scale()

	if _selection_reticle_decal == null or not is_instance_valid(_selection_reticle_decal):
		_selection_reticle_decal = Decal.new()
		_selection_reticle_decal.name = "SelectionReticle"
		add_child(_selection_reticle_decal)

	_selection_reticle_decal.cull_mask = _get_decal_cull_mask()
	_selection_reticle_decal.texture_albedo = tex
	_selection_reticle_decal.texture_emission = tex
	_selection_reticle_decal.modulate = col if use_custom else Color.WHITE
	_selection_reticle_decal.size = Vector3(base_scale, 0.85, base_scale)
	_selection_reticle_decal.emission_energy = 0.48
	_selection_reticle_decal.position = Vector3(float(flat.x) + 0.5, 1.09, float(flat.z) + 0.5)
	_selection_reticle_decal.visible = true
	_selection_reticle_cell = flat


## Hides the active selection/inspect reticle.
func clear_selection_reticle() -> void:
	_selection_reticle_cell = Vector3i(-999, 0, -999)
	if _selection_reticle_decal != null and is_instance_valid(_selection_reticle_decal):
		_selection_reticle_decal.visible = false


## Returns the currently highlighted selection reticle cell, or Vector3i(-999, 0, -999) if inactive.
func get_selection_reticle_cell() -> Vector3i:
	return _selection_reticle_cell


## Returns true if the selection reticle is currently visible on a valid board cell.
func has_active_selection_reticle() -> bool:
	return (
		_selection_reticle_cell.x != -999
		and _selection_reticle_decal != null
		and is_instance_valid(_selection_reticle_decal)
		and _selection_reticle_decal.visible
	)


## Recolors a pre-colored custom texture cleanly using pixel luminance + alpha
## (avoids multiplicative color muddying such as cyan x orange -> olive).
func get_or_bake_recolored_texture(src: Texture2D, target_color: Color, cache_prefix: String = "recolor") -> Texture2D:
	if src == null:
		return null
	var full_key: String = "%s_%s_%s" % [cache_prefix, src.resource_path, target_color.to_html(true)]
	if _recolor_cache.has(full_key):
		return _recolor_cache[full_key]
	var img: Image = src.get_image()
	if img == null or img.is_empty():
		return src
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	for y in range(h):
		for x in range(w):
			var px: Color = img.get_pixel(x, y)
			if px.a <= 0.004:
				continue
			var lum: float = maxf(px.r, maxf(px.g, px.b))
			var white_mix: float = clampf((lum - 0.85) / 0.15, 0.0, 0.55)
			var out_rgb: Color = target_color.lerp(Color.WHITE, white_mix) * lum
			img.set_pixel(x, y, Color(out_rgb.r, out_rgb.g, out_rgb.b, px.a * target_color.a))
	var tex := ImageTexture.create_from_image(img)
	_recolor_cache[full_key] = tex
	return tex


################################
## Generic Named Overlay Decal Layer API
################################

## Spawns or updates a ground overlay [Decal] at [param cell] inside named [param layer_name].
func set_overlay_decal(
	layer_name: StringName,
	cell: Vector3i,
	texture: Texture2D,
	modulate: Color = Color.WHITE,
	size_xz: float = 0.90,
	y_pos: float = 1.055,
	emission_energy: float = 0.65
) -> Decal:
	_ensure_containers()
	var flat := Vector3i(cell.x, 0, cell.z)
	var container: Node3D = _get_or_create_overlay_layer(layer_name)
	var layer_map: Dictionary = _overlay_decals[layer_name]

	var decal: Decal = layer_map.get(flat, null) as Decal
	if decal == null or not is_instance_valid(decal):
		decal = Decal.new()
		decal.name = "%s_%d_%d" % [String(layer_name), flat.x, flat.z]
		container.add_child(decal)
		layer_map[flat] = decal

	decal.size = Vector3(size_xz, 0.75, size_xz)
	decal.cull_mask = _get_decal_cull_mask()
	decal.texture_albedo = texture
	decal.texture_emission = texture
	decal.modulate = modulate
	decal.emission_energy = emission_energy
	decal.position = Vector3(float(flat.x) + 0.5, y_pos, float(flat.z) + 0.5)
	return decal


## Removes a single overlay [Decal] from [param layer_name] at [param cell].
func clear_overlay_decal(layer_name: StringName, cell: Vector3i) -> void:
	if not _overlay_decals.has(layer_name):
		return
	var flat := Vector3i(cell.x, 0, cell.z)
	var layer_map: Dictionary = _overlay_decals[layer_name]
	if layer_map.has(flat):
		var d: Decal = layer_map[flat] as Decal
		if is_instance_valid(d):
			d.queue_free()
		layer_map.erase(flat)


## Clears all overlay [Decal]s inside named [param layer_name].
func clear_overlay_layer(layer_name: StringName) -> void:
	if _overlay_containers.has(layer_name):
		var c: Node3D = _overlay_containers[layer_name]
		if is_instance_valid(c):
			for child in c.get_children():
				child.queue_free()
	if _overlay_decals.has(layer_name):
		(_overlay_decals[layer_name] as Dictionary).clear()


## Returns the overlay [Decal] in [param layer_name] at [param cell], or null.
func get_overlay_decal(layer_name: StringName, cell: Vector3i) -> Decal:
	if not _overlay_decals.has(layer_name):
		return null
	var d: Decal = (_overlay_decals[layer_name] as Dictionary).get(Vector3i(cell.x, 0, cell.z), null) as Decal
	return d if (d != null and is_instance_valid(d)) else null


## Returns all cells currently occupied in named overlay [param layer_name].
func get_overlay_layer_cells(layer_name: StringName) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not _overlay_decals.has(layer_name):
		return out
	for k in (_overlay_decals[layer_name] as Dictionary).keys():
		out.append(k as Vector3i)
	return out


## Applies [param tex], [param tint], and optional [param phase] to a vertical decal [Material]
## (supports both custom [ShaderMaterial]s via uniform introspection and [BaseMaterial3D]).
func apply_material_params(mat: Material, tex: Texture2D, tint: Color, phase: float = -1.0) -> void:
	if mat is ShaderMaterial:
		var smat: ShaderMaterial = mat as ShaderMaterial
		if smat.shader == null:
			return
		var uniforms: Array = smat.shader.get_shader_uniform_list()
		var param_names: Dictionary[String, bool] = {}
		var first_tex_uniform: String = ""
		for raw_info in uniforms:
			var info: Dictionary = raw_info as Dictionary
			var uname: String = String(info.get("name", ""))
			param_names[uname] = true
			if first_tex_uniform.is_empty() and int(info.get("type", 0)) == TYPE_OBJECT and String(info.get("hint_string", "")) == "Texture2D":
				first_tex_uniform = uname

		var set_any_tex: bool = false
		for candidate in ["vertical_decal_texture", "albedo_texture", "decal_texture"]:
			if param_names.has(candidate):
				smat.set_shader_parameter(candidate, tex)
				set_any_tex = true
		if not set_any_tex and not first_tex_uniform.is_empty():
			smat.set_shader_parameter(first_tex_uniform, tex)

		if param_names.has("tint_color"):
			smat.set_shader_parameter("tint_color", tint)
		if phase >= 0.0 and param_names.has("phase_offset"):
			smat.set_shader_parameter("phase_offset", phase)
	elif mat is BaseMaterial3D:
		var bmat: BaseMaterial3D = mat as BaseMaterial3D
		bmat.albedo_texture = tex
		bmat.albedo_color = tint


################################
## Internal Spawners & Settings Sync
################################

func _create_ground_decal(cell: Vector3i, space: Space, is_normal: bool) -> Decal:
	var color: Color = space.decal_color
	var is_custom_tex: bool = (space.decal_texture != null)
	var tex: Texture2D = space.decal_texture
	if tex == null:
		tex = _get_or_bake_generic_ground_texture(color, is_normal)

	var base_emission: float = _get_decal_emission_energy()
	var eff_emission: float = (base_emission * 0.45) if is_normal else base_emission
	var base_mod: Color = color if (is_custom_tex and _is_tint_custom_ground_decals()) else Color.WHITE

	var decal := Decal.new()
	decal.name = "SpaceDecal_%s_%d_%d" % [space.name, cell.x, cell.z]
	decal.size = Vector3(0.96, 0.8, 0.96)
	decal.cull_mask = _get_decal_cull_mask()
	decal.texture_albedo = tex
	decal.texture_emission = tex
	decal.modulate = base_mod
	decal.emission_energy = eff_emission
	decal.position = Vector3(float(cell.x) + 0.5, 1.02, float(cell.z) + 0.5)
	decal.set_meta("space_name", space.name)
	decal.set_meta("grid_cell", Vector3i(cell.x, 0, cell.z))
	decal.set_meta("base_texture", tex)
	decal.set_meta("base_modulate", base_mod)
	decal.set_meta("base_emission", eff_emission)
	return decal


func _create_vertical_decal(space_cell: Vector3i, info: Dictionary) -> Dictionary:
	var space: Space = info.get("space") as Space
	var building: Building = info.get("building") as Building
	var anchor_cell: Vector3i = info.get("anchor_cell", space_cell)
	var has_building_mesh: bool = bool(info.get("has_building_mesh", false))
	var space_name: String = space.name if space != null else (building.target_space_name if building != null else "Landmark")
	var space_show_label: bool = space.show_vertical_decal_label if space != null else true

	var tint: Color = _resolve_vertical_decal_tint(space, building)
	var tex: Texture2D = _resolve_vertical_decal_texture(space, building)
	if tex == null:
		tex = _get_or_bake_generic_vertical_texture(tint)

	var v_size: Vector2 = _get_vertical_decal_size()
	var root_node := Node3D.new()
	root_node.name = "VerticalDecal_%s_%d_%d" % [space_name, space_cell.x, space_cell.z]

	var mesh_inst := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = v_size
	mesh_inst.mesh = quad
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var base_mat: Material = _resolve_vertical_decal_material(space)
	var mat: Material
	if base_mat != null:
		mat = base_mat.duplicate() as Material
	else:
		var std_mat := StandardMaterial3D.new()
		std_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		std_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		std_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		std_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		std_mat.no_depth_test = false
		mat = std_mat

	var phase: float = fmod(float(space_cell.x * 13 + space_cell.z * 7), TAU)
	apply_material_params(mat, tex, tint, phase)
	mesh_inst.material_override = mat

	root_node.position = _compute_vertical_decal_position(space_cell, anchor_cell, has_building_mesh, mat)
	root_node.add_child(mesh_inst)

	var default_label: String = _default_label_text(space, building, space_name)
	var lbl := Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.font_size = 34
	lbl.pixel_size = 0.0055
	lbl.outline_size = 8
	lbl.outline_modulate = Color(0.02, 0.05, 0.09, 0.92)
	lbl.modulate = tint
	lbl.position = Vector3(0.0, v_size.y * 0.62, 0.0)
	lbl.text = default_label
	lbl.visible = _get_show_vertical_decal_labels() and space_show_label
	root_node.add_child(lbl)

	_vertical_container.add_child(root_node)
	return {
		"root": root_node,
		"mesh": mesh_inst,
		"material": mat,
		"label": lbl,
		"space_cell": Vector3i(space_cell.x, 0, space_cell.z),
		"anchor_cell": Vector3i(anchor_cell.x, 0, anchor_cell.z),
		"has_building_mesh": has_building_mesh,
		"space_show_label": space_show_label,
		"base_texture": tex,
		"base_tint": tint,
		"base_label": default_label,
		"active_texture": tex,
		"active_tint": tint
	}


func _compute_vertical_decal_position(
	space_cell: Vector3i,
	anchor_cell: Vector3i,
	has_building_mesh: bool,
	mat: Material
) -> Vector3:
	var place_over_node: bool = false
	if not has_building_mesh:
		var mode: int = _get_vertical_position_mode()
		match mode:
			SpecialSpaceEditor.VerticalDecalPositionMode.OVER_NODE:
				place_over_node = true
			SpecialSpaceEditor.VerticalDecalPositionMode.BESIDE_NODE:
				place_over_node = false
			SpecialSpaceEditor.VerticalDecalPositionMode.AUTO_BY_FRAME:
				place_over_node = not _is_material_frame_enabled(mat)

	var target_cell: Vector3i = space_cell if place_over_node else anchor_cell
	var y_base: float = (
		_get_vertical_building_height() if has_building_mesh
		else (_get_vertical_over_node_height() if place_over_node else _get_vertical_beside_node_height())
	)
	return Vector3(float(target_cell.x) + 0.5, y_base, float(target_cell.z) + 0.5) + _get_vertical_position_offset()


func _is_material_frame_enabled(mat: Material) -> bool:
	if mat is ShaderMaterial:
		var smat: ShaderMaterial = mat as ShaderMaterial
		if smat.shader != null:
			var val: Variant = smat.get_shader_parameter("show_background_frame")
			if val != null:
				return bool(val)
	return false


func _default_label_text(space: Space, building: Building, fallback_name: String) -> String:
	if space != null and not space.vertical_decal_label.strip_edges().is_empty():
		return space.vertical_decal_label
	if space != null and not space.displayName.strip_edges().is_empty():
		return space.displayName.to_upper()
	if building != null and not building.buildingName.strip_edges().is_empty():
		return building.buildingName.to_upper()
	return fallback_name.to_upper()


func _resolve_vertical_decal_material(space: Space) -> Material:
	if space != null and space.vertical_decal_material != null:
		return space.vertical_decal_material
	if _special_space_editor_ref != null and _special_space_editor_ref.vertical_decal_material != null:
		return _special_space_editor_ref.vertical_decal_material
	return null


func _resolve_vertical_decal_texture(space: Space, building: Building) -> Texture2D:
	if space != null and space.vertical_decal_texture != null:
		return space.vertical_decal_texture
	if building != null and building.vertical_decal_texture != null:
		return building.vertical_decal_texture
	return null


func _resolve_vertical_decal_tint(space: Space, building: Building) -> Color:
	if space != null and space.vertical_decal_tint != Color.WHITE:
		return space.vertical_decal_tint
	if building != null and building.vertical_decal_tint != Color.WHITE:
		return building.vertical_decal_tint
	if space != null and space.decal_color != Color.WHITE:
		return space.decal_color
	return Color.WHITE


func _get_or_create_overlay_layer(layer_name: StringName) -> Node3D:
	if _overlay_containers.has(layer_name) and is_instance_valid(_overlay_containers[layer_name]):
		return _overlay_containers[layer_name]
	var container := Node3D.new()
	container.name = "Overlay_%s" % String(layer_name)
	_overlays_root.add_child(container)
	_overlay_containers[layer_name] = container
	if not _overlay_decals.has(layer_name):
		_overlay_decals[layer_name] = {}
	return container


func _bind_special_space_editor(board: AceBoardGenerator) -> void:
	if _space_editor_ref != null and is_instance_valid(_space_editor_ref):
		if _space_editor_ref.visual_settings_changed.is_connected(_on_editor_visual_settings_changed):
			_space_editor_ref.visual_settings_changed.disconnect(_on_editor_visual_settings_changed)
	if _special_space_editor_ref != null and is_instance_valid(_special_space_editor_ref):
		if _special_space_editor_ref.visual_settings_changed.is_connected(_on_editor_visual_settings_changed):
			_special_space_editor_ref.visual_settings_changed.disconnect(_on_editor_visual_settings_changed)
	_space_editor_ref = null
	_special_space_editor_ref = null
	if board != null and board.spaceEditor != null:
		_space_editor_ref = board.spaceEditor
		if not _space_editor_ref.visual_settings_changed.is_connected(_on_editor_visual_settings_changed):
			_space_editor_ref.visual_settings_changed.connect(_on_editor_visual_settings_changed)
		if board.spaceEditor.specialSpaceEditor != null:
			_special_space_editor_ref = board.spaceEditor.specialSpaceEditor
			if not _special_space_editor_ref.visual_settings_changed.is_connected(_on_editor_visual_settings_changed):
				_special_space_editor_ref.visual_settings_changed.connect(_on_editor_visual_settings_changed)


func _on_editor_visual_settings_changed() -> void:
	_apply_live_vertical_settings()


func _apply_live_vertical_settings() -> void:
	var master_show_labels: bool = _get_show_vertical_decal_labels()
	var show_verticals: bool = _is_vertical_decals_enabled()
	if _vertical_container != null and is_instance_valid(_vertical_container):
		_vertical_container.visible = show_verticals
	if _ground_container != null and is_instance_valid(_ground_container):
		_ground_container.visible = _is_ground_decals_enabled()
	for entry in _vertical_decals_by_cell.values():
		var root_node: Node3D = entry.get("root") as Node3D
		var mat: Material = entry.get("material") as Material
		var lbl: Label3D = entry.get("label") as Label3D
		if is_instance_valid(root_node):
			root_node.position = _compute_vertical_decal_position(
				entry.get("space_cell", Vector3i.ZERO),
				entry.get("anchor_cell", Vector3i.ZERO),
				bool(entry.get("has_building_mesh", false)),
				mat
			)
		if is_instance_valid(lbl):
			lbl.visible = master_show_labels and bool(entry.get("space_show_label", true))


func _is_normal_space(space: Space, normal_name: String) -> bool:
	if space == null:
		return false
	if not normal_name.is_empty():
		return space.name == normal_name
	return not (space is SpecialSpace)


func _is_ground_decals_enabled() -> bool:
	return _space_editor_ref.enable_ground_decals if _space_editor_ref != null else true


func _is_normal_space_decals_enabled() -> bool:
	return _space_editor_ref.enable_normal_space_decals if _space_editor_ref != null else true


func _is_tint_custom_ground_decals() -> bool:
	return _space_editor_ref.tint_custom_ground_decals if _space_editor_ref != null else false


func _is_vertical_decals_enabled() -> bool:
	return _space_editor_ref.enable_vertical_decals if _space_editor_ref != null else true


func _get_decal_cull_mask() -> int:
	return _special_space_editor_ref.decal_cull_mask if _special_space_editor_ref != null else 1


func _get_decal_fill_opacity() -> float:
	return _special_space_editor_ref.decal_fill_opacity if _special_space_editor_ref != null else 0.55


func _get_normal_decal_fill_opacity() -> float:
	return _special_space_editor_ref.normal_decal_fill_opacity if _special_space_editor_ref != null else 0.22


func _get_decal_emission_energy() -> float:
	return _special_space_editor_ref.decal_emission_energy if _special_space_editor_ref != null else 0.35


func _get_vertical_decal_size() -> Vector2:
	return _special_space_editor_ref.vertical_decal_size if _special_space_editor_ref != null else Vector2(0.86, 1.05)


func _get_show_vertical_decal_labels() -> bool:
	return _special_space_editor_ref.show_vertical_decal_labels if _special_space_editor_ref != null else true


func _get_vertical_position_mode() -> int:
	return _special_space_editor_ref.vertical_decal_position_mode if _special_space_editor_ref != null else SpecialSpaceEditor.VerticalDecalPositionMode.OVER_NODE


func _get_vertical_over_node_height() -> float:
	return _special_space_editor_ref.vertical_decal_over_node_height if _special_space_editor_ref != null else 1.78


func _get_vertical_beside_node_height() -> float:
	return _special_space_editor_ref.vertical_decal_beside_node_height if _special_space_editor_ref != null else 1.62


func _get_vertical_building_height() -> float:
	return _special_space_editor_ref.vertical_decal_building_height if _special_space_editor_ref != null else 2.45


func _get_vertical_position_offset() -> Vector3:
	return _special_space_editor_ref.vertical_decal_position_offset if _special_space_editor_ref != null else Vector3.ZERO


func _get_path_step_texture() -> Texture2D:
	return _space_editor_ref.path_step_texture if _space_editor_ref != null else null


func _get_path_destination_texture() -> Texture2D:
	return _space_editor_ref.path_destination_texture if _space_editor_ref != null else null


func _get_path_default_color() -> Color:
	return _space_editor_ref.path_default_color if _space_editor_ref != null else Color(0.20, 0.88, 0.96, 1.0)


func _get_path_warning_color() -> Color:
	return _space_editor_ref.path_warning_color if _space_editor_ref != null else Color(1.0, 0.56, 0.22, 1.0)


func _get_path_emission() -> float:
	return _space_editor_ref.path_emission if _space_editor_ref != null else 0.30


func _get_selection_reticle_texture() -> Texture2D:
	return _space_editor_ref.selection_reticle_texture if _space_editor_ref != null else null


func _get_selection_reticle_color() -> Color:
	return _space_editor_ref.selection_reticle_color if _space_editor_ref != null else Color.WHITE


func _get_selection_reticle_scale() -> float:
	return _space_editor_ref.selection_reticle_scale if _space_editor_ref != null else 1.48


func _is_selection_reticle_pulse_enabled() -> bool:
	return _space_editor_ref.selection_reticle_pulse_enabled if _space_editor_ref != null else true


func _get_selection_reticle_pulse_amplitude() -> float:
	return _space_editor_ref.selection_reticle_pulse_amplitude if _space_editor_ref != null else 0.05


func _get_selection_reticle_pulse_speed() -> float:
	return _space_editor_ref.selection_reticle_pulse_speed if _space_editor_ref != null else 5.0


################################
## Game-Agnostic Procedural Fallback Textures
################################

func _get_or_bake_generic_ground_texture(color: Color, is_normal: bool) -> ImageTexture:
	var fill_alpha: float = _get_normal_decal_fill_opacity() if is_normal else _get_decal_fill_opacity()
	var key: String = "gen_ground_%s_%s_%.2f" % [color.to_html(false), str(is_normal), fill_alpha]
	if _procedural_cache.has(key):
		return _procedural_cache[key]

	var sz: int = 64
	var c: float = float(sz) * 0.5
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var pad: int = 4
	var border_w: int = 3
	var fill_col := Color(color.r * 0.78, color.g * 0.78, color.b * 0.78, fill_alpha)
	var border_col := Color(color.r, color.g, color.b, 0.85 if is_normal else 1.0)

	for y in range(pad, sz - pad):
		for x in range(pad, sz - pad):
			var on_border: bool = (
				x < pad + border_w or x >= sz - pad - border_w or
				y < pad + border_w or y >= sz - pad - border_w
			)
			if is_normal and on_border:
				var near_corner: bool = (x < pad + 14 or x >= sz - pad - 14) and (y < pad + 14 or y >= sz - pad - 14)
				if near_corner:
					img.set_pixel(x, y, border_col)
			elif on_border:
				img.set_pixel(x, y, border_col)
			else:
				img.set_pixel(x, y, fill_col)

	# Subtle generic center diamond so untextured spaces are cleanly distinguishable
	for y in range(18, sz - 18):
		for x in range(18, sz - 18):
			var manh: float = absf(float(x) - c) + absf(float(y) - c)
			if is_normal:
				if absf(manh - 10.0) <= 1.4:
					img.set_pixel(x, y, Color(color.r, color.g, color.b, 0.85))
			elif manh <= 12.0:
				img.set_pixel(x, y, Color(color.r, color.g, color.b, 0.95))

	var tex := ImageTexture.create_from_image(img)
	_procedural_cache[key] = tex
	return tex


func _get_or_bake_generic_vertical_texture(color: Color) -> ImageTexture:
	var key: String = "gen_vert_%s" % color.to_html(false)
	if _procedural_cache.has(key):
		return _procedural_cache[key]

	var sz: int = 64
	var c: float = float(sz) * 0.5
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	# Clean generic diamond beacon emblem
	for y in range(10, sz - 10):
		for x in range(10, sz - 10):
			var manh: float = absf(float(x) - c) + absf(float(y) - c)
			if absf(manh - 19.0) <= 2.4 or manh <= 7.0:
				img.set_pixel(x, y, Color(color.r, color.g, color.b, 0.96))

	var tex := ImageTexture.create_from_image(img)
	_procedural_cache[key] = tex
	return tex


func _get_or_bake_fallback_diamond(color: Color) -> ImageTexture:
	var key: String = "fb_diamond_%s" % color.to_html(false)
	if _procedural_cache.has(key):
		return _procedural_cache[key]
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(64):
		for x in range(64):
			var m: float = absf(float(x) - 32.0) + absf(float(y) - 32.0)
			if m <= 9.0:
				img.set_pixel(x, y, Color(color.r, color.g, color.b, 0.78))
	var tex := ImageTexture.create_from_image(img)
	_procedural_cache[key] = tex
	return tex


func _get_or_bake_fallback_brackets(color: Color) -> ImageTexture:
	var key: String = "fb_brackets_%s" % color.to_html(false)
	if _procedural_cache.has(key):
		return _procedural_cache[key]
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(2, 62):
		for x in range(2, 62):
			var on_edge: bool = x < 5 or x >= 59 or y < 5 or y >= 59
			var near_c: bool = (x < 16 or x >= 48) and (y < 16 or y >= 48)
			if on_edge and near_c:
				img.set_pixel(x, y, Color(color.r, color.g, color.b, 0.92))
	var tex := ImageTexture.create_from_image(img)
	_procedural_cache[key] = tex
	return tex
