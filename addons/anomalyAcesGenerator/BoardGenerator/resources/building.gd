@tool
class_name Building extends Resource
## Defines a 3D building landmark (and optional vertical decal attachment) anchored beside a board space.

enum VisualMode {
	## Spawns only the 3D MeshLibrary building tile beside the space.
	BUILDING_MESH,
	## Spawns only an upright vertical decal landmark beside the space.
	VERTICAL_DECAL,
	## Spawns both the 3D MeshLibrary building tile and a vertical decal landmark.
	BOTH
}

## Display name of the landmark/building.
@export var buildingName: String = ""
## Logical space name (e.g., "CentralHub", "SafeZone", "ShopSpace", "HazardTile").
## When set, AceBoardGenerator looks up cells from the logical space map instead of requiring distinct GridMap tile IDs.
@export var target_space_name: String = ""
## Controls whether this landmark renders a 3D building mesh, a vertical decal, or both.
@export var visual_mode: VisualMode = VisualMode.BUILDING_MESH
## Building Tile Index from Mesh Library (used when visual_mode is BUILDING_MESH or BOTH).
@export var buildingIndex: int = -1
## Legacy Space Index from Mesh Library (fallback when target_space_name is empty).
@export var spaceIndex: int = -1

@export_group("Vertical Decal")
## Optional custom texture override for the vertical decal; falls back to Space.vertical_decal_texture if null.
@export var vertical_decal_texture: Texture2D
## Accent tint color applied to the vertical decal (used if Space.vertical_decal_tint is default white).
@export var vertical_decal_tint: Color = Color(1.0, 1.0, 1.0, 1.0)

@export_group("Transparency")
## Transparency Building Tile Index from Mesh Library.
@export var buildingTransparentIndex: int = -1
@export_subgroup("Ranges")
## If a player is east of this building within the listed range, the building will be transparent.
@export var eastTransparencyRange: int = 0
## If a player is west of this building within the listed range, the building will be transparent.
@export var westTransparencyRange: int = 0
## If a player is north of this building within the listed range, the building will be transparent.
@export var northTransparencyRange: int = 0
## If a player is south of this building within the listed range, the building will be transparent.
@export var southTransparencyRange: int = 0
