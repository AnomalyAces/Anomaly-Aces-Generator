@tool
class_name SpecialSpace extends Space
## Configuration for a logical special/sector space placed by [AceBoardGenerator].

@export_group("Special Space Config")
## Should this space be present once in every region (legacy regional mode).
@export var isRegional: bool = false
## Space should only occur once in the entire map (e.g., a central hub or headquarters).
@export var isSingleton: bool = false
## Per-sector quota count used when [member AceBoardGenerator.use_uniform_sector_quotas] is enabled.
@export_range(0, 50, 1) var sector_quota: int = 0


func _to_string() -> String:
	return "{name: %s, displayName: %s, isRegional: %s, isSingleton: %s, sector_quota: %d}" % [
		name,
		displayName,
		isRegional,
		isSingleton,
		sector_quota
	]
