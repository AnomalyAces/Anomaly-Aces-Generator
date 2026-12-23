# Anomaly Aces Generator (`anomalyAcesGenerator`)

A reusable **Godot 4** procedural level and board generation plugin providing three custom `Node3D` generators—**`AceBoardGenerator`**, **`AceDungeonGenerator`**, and **`AceRoomGenerator`**—built on Godot's `GridMap`, `MeshLibrary`, and `AStar3D`.

---

## Included Generators

1. **`AceBoardGenerator`** — Generates multi-region 3D tabletop game boards with connected perimeter tracks, logical space assignment (sector quotas or legacy singleton/regional placement), configurable 3D buildings and upright vertical decals (`BUILDING_MESH`, `VERTICAL_DECAL`, or `BOTH`), biome environmental props, `AStar3D` navigation, and viewport POI tracking.
2. **`AceDungeonGenerator`** — Generates connected 3D dungeon rooms, hallways, doors, and boundary walls on a `GridMap` using seeded random room placement and Delaunay/MST connectivity.
3. **`AceRoomGenerator`** — Generates multi-room 3D cell layouts (`GeneratorCell` + `GeneratorDoor`) with cardinal room-to-room door transitions.

---

## Dependencies & Installation

### Dependencies
Declared in [addons.json](./addons.json):
- **[Anomaly Aces Util](https://github.com/anomalyaces/Anomaly-Aces-Util)** (`addons/anomalyAcesUtil`)
- **[Anomaly Aces Log](https://github.com/anomalyaces/Anomaly-Aces-Log)** (`addons/anomalyAcesLog`)
- **[Anomaly Aces Camera](https://github.com/anomalyaces/Anomaly-Aces-Camera)** (`addons/anomalyAcesCamera`)
- **[Anomaly Aces Character](https://github.com/anomalyaces/Anomaly-Aces-Character)** (`addons/anomalyAcesCharacter`)
- **[Anomaly Aces Sprite](https://github.com/anomalyaces/Anomaly-Aces-Sprite)** (`addons/anomalyAcesSprite`)
- **[Anomaly Aces Input Map](https://github.com/anomalyaces/Anomaly-Aces-InputMap)** (`addons/anomalyAcesInputMap`)

### Option 1 — Install via AceAddonManager (Recommended)
1. Install **[Anomaly Aces Addon Manager (`AceAddonManager`)](https://github.com/anomalyaces/Anomaly-Aces-Addon-Manager)** into `addons/anomalyAcesAddonManager` and enable it in **Project → Project Settings → Plugins**.
2. Use **AceAddonManager** to install **`Anomaly-Aces-Generator`** (`https://github.com/anomalyaces/Anomaly-Aces-Generator`); its 6 dependencies will resolve automatically from `addons.json`.
3. Enable **Ace Generator** in **Project → Project Settings → Plugins**.

### Option 2 — Install Directly from GitHub
1. Clone or download **[Anomaly-Aces-Generator](https://github.com/anomalyaces/Anomaly-Aces-Generator)** and copy `addons/anomalyAcesGenerator/` into your project's `addons/` folder.
2. Install and enable the 6 dependency plugins listed above.
3. Enable **Ace Generator** in **Project → Project Settings → Plugins**.

---

## `AceBoardGenerator` Guide

Instance `res://addons/anomalyAcesGenerator/BoardGenerator/AceBoardGenerator.tscn` (or add an `AceBoardGenerator` node) and enable **Editable Children** to configure its editors in the Inspector.

### Top-Level Inspector Properties

| Property | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `generate` | `bool` | `false` | Editor-only action toggle to regenerate the board and `AStar3D` navigation immediately. |
| `meshLibrary` | `MeshLibrary` | `null` | `MeshLibrary` containing environment tiles, base board tile (`NormalSpace`), and optional 3D building meshes. |
| `auto_generate_on_ready` | `bool` | `true` | Generates the board automatically in `_ready()` when `meshLibrary` and `regions` are configured. Set to `false` if configuring editors in code before calling `build_board()`. |
| `use_uniform_sector_quotas` | `bool` | `true` | When `true`, lays one uniform `normalSpace` tile across every passable cell and assigns logical spaces in spaced repeating sector quotas derived from `SpecialSpaceEditor`. When `false`, uses legacy tile-swapping singleton/regional placement. |
| `sector_size` | `int` | `10` | Node count per repeating sector. Any slots beyond the sum of `SpecialSpace.sector_quota` values remain `SpaceEditor.normalSpace`. |
| `min_special_spacing` | `int` | `2` | Minimum step separation preferred between rare special spaces in sector placement. |
| `perimeter_point_count` | `int` | `6` | Number of equidistant outer-perimeter passable cells computed into `perimeter_cells`. |
| `enable_debug_hotkeys` | `bool` | `false` | Enables standalone sandbox hotkeys (`ui_accept` random walk, `roll` path count debug, `obstacle` toggle). Keep `false` in production gameplay scenes. |
| `cameraManager` | `AceCameraManager` | `$AceCameraManager` | Switches between player follow camera (`PLAYER`), free board camera (`MAP`), and reticle/selection camera (`SELECT` — shares the dolly camera by default). |
| `cameraDolly` | `AceCameraDolly` | `$AceCameraDefaultDolly` | Dolly camera used for `MAP` panning/zooming and viewport POI intersection checks. |
| `character` | `AceCharacter3D` | `null` | Primary local player character tracked by navigation and camera manager. |
| `remoteCharacters` | `Array[AceCharacter3D]` | `[]` | Additional remote or AI characters on the board. |

---

### Sub-Editors & Resources

#### 1. `SpaceEditor` & `SpecialSpaceEditor`
- **`SpaceEditor` Board-Wide Space, Decal, Path Preview & Reticle Options:**
  - `environmentTileIndices` (`Array[int]`): `MeshLibrary` item indices treated as non-passable environmental ground (e.g., Grass, Snow, Lava, Swamp, Thunder, Cloud).
  - `normalSpace` (`Space`): Base passable tile placed on every track cell (e.g., `NormalSpace`).
  - **Decal Options:**
    - `enable_ground_decals` (`bool`, default `true`) — Toggle off to generate pure `GridMap` basic spaces with zero ground decals.
    - `enable_normal_space_decals` (`bool`, default `true`) — Toggle off to place ground decals on `SpecialSpace` cells only while leaving `normalSpace` tiles bare.
    - `tint_custom_ground_decals` (`bool`, default `false`) — Keep `false` for pre-colored custom decal textures; set `true` to modulate custom textures by `Space.decal_color`.
    - `enable_vertical_decals` (`bool`, default `true`) — Toggle off to suppress all upright vertical decals across the board.
  - **Path Preview Decals:** `path_step_texture`, `path_destination_texture`, `path_default_color`, `path_warning_color` (luminance-preserving hue recolor for flagged destinations), `path_emission`.
  - **Selection Reticle:** `selection_reticle_texture`, `selection_reticle_color`, `selection_reticle_scale`, `selection_reticle_pulse_enabled`, `selection_reticle_pulse_amplitude`, `selection_reticle_pulse_speed`.
- **`SpecialSpaceEditor.specialSpaces` (`Array[SpecialSpace]`):**
  - `name` — Internal space identifier (logical key in uniform mode, or `MeshLibrary` item name in legacy mode).
  - `displayName`, `short_summary`, `description` — Player-facing metadata for HUDs and tooltips.
  - `decal_texture` (`Texture2D`), `decal_color` (`Color`) — Optional custom ground decal image and accent tint for tile overlays.
  - `show_vertical_decal` (`bool`), `show_vertical_decal_label` (`bool`), `vertical_decal_label` (`String` — optional compact floating label override), `vertical_decal_texture` (`Texture2D`), `vertical_decal_tint` (`Color`), `vertical_decal_material` (`Material`) — Enables and configures an upright vertical decal directly from `SpecialSpaceEditor`.
  - `isSingleton`, `isRegional`, `sector_quota` — Placement rules during board generation.
- **`SpecialSpaceEditor.swappableSpaces` (`Array[SwappableSpace]`):**
  - A library of runtime-swappable spaces (extending `Space`) that any board cell can cleanly replace itself with at runtime—temporarily or permanently—and automatically revert back to its previous state.
  - Inherits all `Space` visual & metadata fields (supporting `{value}` substitution inside `vertical_decal_label`, e.g., `"LOCKED ({value}R)"`), plus:
    - `update_logical_space` (`bool`, default `false`) — Also swaps and restores the cell's logical `Space` in `cell_space_map` when enabled.
    - `default_duration_turns` (`int`, default `0`) — Auto-revert turn counter decremented by `board.tick_swapped_spaces()` (`0` = manual revert only).
    - `tint_ground_decal` (`bool`), `ground_emission_override` (`float`), and `feedback_message` (`String` — optional designer-editable HUD message).
- **`SpecialSpaceEditor` Shared Decal Styling & Positioning:**
  - `decal_cull_mask`, `decal_fill_opacity`, `normal_decal_fill_opacity`, `decal_emission_energy`
  - `vertical_decal_position_mode` (`OVER_NODE`, `BESIDE_NODE`, `AUTO_BY_FRAME`), `vertical_decal_over_node_height`, `vertical_decal_beside_node_height`, `vertical_decal_building_height`, `vertical_decal_position_offset`
  - `vertical_decal_material` (`Material` — defaults to an unshaded Y-billboarded `StandardMaterial3D`; assign any custom `ShaderMaterial` or `BaseMaterial3D` to customize rendering/animation), `vertical_decal_size`, `show_vertical_decal_labels` (all setters emit `visual_settings_changed` for live updates).

#### 1b. Built-In `Decals` Node (`AceBoardDecalManager`)
`AceBoardGenerator` owns a pure-runtime `Decals` (`AceBoardDecalManager`) child node that reads all styling from `SpaceEditor` / `SpecialSpaceEditor`, automatically spawns ground `Decal`s and upright vertical decals during `generate_board()` (including `@tool` editor preview), renders `SwappableSpace` stacks, movement path previews, and the animated selection reticle, and also exposes a low-level generic override and named overlay-layer API (`set_cell_ground_override`, `set_cell_vertical_override`, `set_overlay_decal`, `clear_overlay_layer`).

#### 2. `BuildingEditor` (`Building` Resources)
Each `Building` entry defines a landmark anchored adjacent to matching board spaces:

| Property | Type | Description |
| :--- | :--- | :--- |
| `buildingName` | `String` | Display name of the landmark. |
| `target_space_name` | `String` | Logical space name to attach to (e.g., `"CentralHub"`, `"SafeZone"`, `"ShopSpace"`, `"HazardTile"`). Falls back to `spaceIndex` if empty. |
| `visual_mode` | `Building.VisualMode` | Controls landmark visuals: **`BUILDING_MESH`** (3D `MeshLibrary` tile only), **`VERTICAL_DECAL`** (vertical decal anchor only), or **`BOTH`** (3D building mesh + vertical decal). |
| `buildingIndex` | `int` | `MeshLibrary` item index for the 3D building (`BUILDING_MESH` / `BOTH`). |
| `vertical_decal_texture` | `Texture2D` | Optional override texture for the vertical decal (falls back to `Space.vertical_decal_texture` if null). |
| `vertical_decal_tint` | `Color` | Optional override accent tint for the vertical decal. |

#### 3. `RegionEditor` (`Region` & `RegionProp` Resources)
- **`mapWidth` × `mapHeight`:** Grid of regions (e.g., `3 × 2 = 6` regions).
- **`subRegionOffset`:** Margin inset from each region's outer border where the rectangular passable track is laid.
- Each **`Region`** defines:
  - `environmentSpace` (`Space`), `width`, `height`
  - `minProps`, `maxProps`, `propList` (`Array[RegionProp]` with `image`, `y_pos`, `scale`, `weight`), and optional `prop_directory` (`@export_dir` folder of `.png`/`.webp`/`.svg` textures loaded automatically when `propList` is empty)
- During `generate_board()`, `_place_props()` populates non-path, non-building environmental cells in each region with weighted `RegionPropScene` billboarded `Sprite3D` props (avoiding cells directly south of buildings to preserve sightlines).

#### 4. `Navigation` (`BoardNavigationController`)
- Builds an `AStar3D` graph over all passable cells (`build_navigation()`).
- Provides `find_path(target: Vector3i)`, `find_paths_by_count(steps: int)`, and dynamic obstacle toggling (`add_obstacle`, `remove_obstacle`, `has_obstacle`).

---

### Signals & Public Query API (`AceBoardGenerator`)

#### Signals
```gdscript
signal board_generated
signal viewport_changed(spacesInView: Array[BoardGeneratorGridUtil.GridPOI])
signal camera_mode_changed(cameraMode: AceCameraManager.CAMERA_MODE)
signal space_swapped(cell: Vector3i, space_name: StringName)
signal space_reverted(cell: Vector3i, space_name: StringName)
```

#### Runtime State & Methods
```gdscript
# Trigger generation manually when auto_generate_on_ready == false
board.build_board()

# Logical space maps populated during generate_board()
board.cell_space_map            # Dictionary[Vector3i, Space]
board.space_cells_by_name       # Dictionary[String, Array]
board.sector_cells              # Array[Array] (ordered sector slices)
board.singleton_cells           # Dictionary[String, Vector3i] (singleton coordinates by Space.name)
board.perimeter_cells           # Array[Vector3i] (equidistant outer-perimeter passable cells)
board.vertical_decal_landmarks  # Dictionary[Vector3i, Dictionary] ({anchor_cell, building, space, has_building_mesh})

# Query helpers
var sp: Space = board.get_space_at_cell(cell)
var cells: Array[Vector3i] = board.get_cells_for_space("SafeZone")
var hub: Vector3i = board.get_singleton_cell("CentralHub")
var all_cells: Array[Vector3i] = board.get_all_passable_cells()
var reg: Region = board.get_region_at_cell(cell)
var has_prop: bool = board.has_prop_at_cell(cell)
var spaced: Array[Vector3i] = board.select_spaced_cells_from_space("HazardTile", 3, 8.0, hub)
var dm: AceBoardDecalManager = board.get_decal_manager()
var ground_decal: Decal = board.get_ground_decal(cell)
var vert_entry: Dictionary = board.get_vertical_decal_entry(cell)

# Dynamically promote a passable cell to a new logical space + matching BuildingEditor landmark (auto-refreshes decals)
board.set_cell_logical_space(target_cell, dynamic_space, true)

# Swap any cell to a SwappableSpace from SpecialSpaceEditor.swappableSpaces (with automatic revert!)
board.swap_space(cell, &"LockedTile", 3)                       # Swaps for 3 turns ("LOCKED (3R)")
board.tick_swapped_spaces()                                     # Decrements timers; auto-reverts at 0
board.revert_space(cell, &"LockedTile")                         # Manual revert to previous space
board.set_swapped_space_cells(&"DepletedTile", depleted_cells)  # Sync a sliding window of swapped cells

# Built-in Movement Path Preview & Animated Selection Reticle (configured on SpaceEditor)
board.show_path_preview(step_cells, destination_cells, warning_destinations)
board.clear_path_preview()
board.set_selection_reticle(cell)
board.clear_selection_reticle()
```

---

## `AceDungeonGenerator` & `AceRoomGenerator` Quick Reference

- **`AceDungeonGenerator`** (`DungeonGenerator/AceDungeonGenerator.tscn`): Configure `border_size`, `room_number`, `min_room_size`, `max_room_size`, `room_margin`, `survival_chance`, and `custom_seed`, then toggle `start` in the editor or call `generate()` at runtime.
- **`AceRoomGenerator`** (`RoomGenerator/AceRoomGenerator.tscn`): Configure `number_of_rooms`, `min_room_size`, `max_room_size`, `room_cell_scene`, `door_type`, and `mesh_library`, and listen to `RoomMesh` cardinal door signals (`north_door_opened`, `south_door_opened`, `east_door_opened`, `west_door_opened`).

---

## Directory Structure

```text
addons/anomalyAcesGenerator/
├── plugin.cfg
├── addons.json
├── ace_generator_plugin.gd
├── README.md
├── BoardGenerator/
│   ├── AceBoardGenerator.tscn
│   ├── ace_board_generator.gd
│   ├── editors/
│   │   ├── BuildingEditor/
│   │   ├── RegionEditor/
│   │   ├── SpaceEditor/
│   │   └── SpecialSpaceEditor/
│   ├── resources/
│   │   ├── building.gd
│   │   ├── region.gd
│   │   ├── region_prop.gd
│   │   ├── space.gd
│   │   ├── special_space.gd
│   │   └── swappable_space.gd
│   ├── scenes/
│   │   ├── DecalManager/
│   │   │   └── ace_board_decal_manager.gd
│   │   ├── NavigationScenes/
│   │   └── RegionPropScene/
│   └── util/GridUtil/
├── DungeonGenerator/
├── RoomGenerator/
├── Characters/
├── Constants/
└── MeshLibrary/
```
