@tool
class_name Space extends Resource
## Logical and visual definition for a board tile or environmental terrain space.

## Internal identifier (matches MeshLibrary item name for base/environment tiles, or logical space ID for decal spaces).
@export var name: String
## Canonical player-facing space title (Standard A).
@export var displayName: String
## Concise one-line player-facing summary shown in compact HUDs and forecasts.
@export var short_summary: String = ""
## Full player-facing description shown in AceDetailPanel tooltips and board inspection.
@export_multiline var description: String

@export_group("Visuals")
## Optional custom ground decal texture for this space; game overlays may supply a procedural fallback if null.
@export var decal_texture: Texture2D = null
## Accent color used for ground decal tinting or procedural fallback generation.
@export var decal_color: Color = Color(1.0, 1.0, 1.0, 1.0)

@export_group("Vertical Decal")
## When true, AceBoardGenerator reserves an adjacent landmark anchor for an upright vertical decal beside this space.
@export var show_vertical_decal: bool = false
## When true, displays a floating label above this space's vertical decal.
@export var show_vertical_decal_label: bool = true
## Optional compact floating label text above this space's vertical decal (falls back to displayName.to_upper() when empty).
@export_multiline var vertical_decal_label: String = ""
## Optional custom upright vertical decal texture anchored beside this space.
@export var vertical_decal_texture: Texture2D = null
## Accent tint color applied to the vertical decal when shown.
@export var vertical_decal_tint: Color = Color(1.0, 1.0, 1.0, 1.0)
## Optional per-space Material (ShaderMaterial or StandardMaterial3D) overriding SpecialSpaceEditor.vertical_decal_material.
@export var vertical_decal_material: Material = null
