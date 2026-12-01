extends SceneTree
## Checks semantic scene diff and impact search.
## Run: godot --headless --script addons/godot_mcp/utils/test_analysis.gd

const SceneToolsScript = preload("res://addons/godot_mcp/tools/scene_tools.gd")
const AnalysisScript = preload("res://addons/godot_mcp/tools/analysis_tools.gd")

const FROM_SCENE := "res://tmp_diff_from.tscn"
const TO_SCENE := "res://tmp_diff_to.tscn"
const TARGET_SCRIPT := "res://tmp_impact_target.gd"
const REF_SCRIPT := "res://tmp_impact_ref.gd"
const REF_SCENE := "res://tmp_impact_ref.tscn"

var _done := false
var _failures := 0
var _checks := 0

func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("  %s  %s%s" % ["ok  " if ok else "FAIL", label, ("  <- " + detail) if detail else ""])

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	quit(1 if _failures > 0 else 0)
	return false

func _run() -> void:
	print("--- analysis ---")
	_cleanup()
	_make_scenes()
	_make_references()

	var scene_tools = SceneToolsScript.new()
	get_root().add_child(scene_tools)
	var analysis = AnalysisScript.new()
	get_root().add_child(analysis)
	analysis.set_scene_tools_ref(scene_tools)

	_test_scene_diff(analysis)
	_test_impact(analysis)

	_cleanup()
	print("--- %d checks, %d failures ---" % [_checks, _failures])

func _make_scenes() -> void:
	for pair in [[FROM_SCENE, Vector2(0, 0), false], [TO_SCENE, Vector2(10, 20), true]]:
		var root := Node2D.new()
		root.name = "Root"
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		sprite.position = pair[1]
		var material := CanvasItemMaterial.new()
		if pair[0] == TO_SCENE:
			material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		sprite.material = material
		if pair[0] == TO_SCENE:
			sprite.z_index = 3
		root.add_child(sprite)
		sprite.owner = root
		if pair[2]:
			var label := Label.new()
			label.name = "NewLabel"
			label.text = "hello"
			root.add_child(label)
			label.owner = root
		var packed := PackedScene.new()
		packed.pack(root)
		ResourceSaver.save(packed, pair[0])
		root.free()

func _make_references() -> void:
	var target := FileAccess.open(TARGET_SCRIPT, FileAccess.WRITE)
	target.store_string("extends Node\n\nfunc _ready() -> void:\n\tpass\n")
	target.close()

	var ref := FileAccess.open(REF_SCRIPT, FileAccess.WRITE)
	ref.store_string("extends Node\n\nconst TARGET = preload(\"res://tmp_impact_target.gd\")\n")
	ref.close()

	var root := Node2D.new()
	root.name = "Root"
	var holder := Node2D.new()
	holder.name = "Holder"
	holder.set_script(load(REF_SCRIPT))
	root.add_child(holder)
	holder.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, REF_SCENE)
	root.free()

func _test_scene_diff(analysis) -> void:
	var result = analysis.scene_diff({"from": FROM_SCENE, "to": TO_SCENE})
	_check(result.get("ok", false), "scene_diff succeeds", str(result.get("error", "")))
	var summary: Dictionary = result.get("summary", {})
	_check(int(summary.get("added", 0)) >= 1, "detects the added Label", str(summary))
	var added: Array = result.get("added", [])
	var found_label := false
	for node in added:
		if str(node.get("path", "")).ends_with("NewLabel"):
			found_label = true
	_check(found_label, "added node path is reported", str(added))
	var changed: Array = result.get("changed", [])
	var position_changed := false
	for node in changed:
		if str(node.get("path", "")).ends_with("Sprite2D"):
			for prop in node.get("properties", []):
				if prop.get("property", "") == "position":
					position_changed = true
	_check(position_changed, "detects the changed Sprite2D position", str(changed))

	# "all" mode includes stored properties the key list deliberately omits.
	var full = analysis.scene_diff({"from": FROM_SCENE, "to": TO_SCENE, "mode": "all"})
	_check(full.get("mode") == "all", "scene_diff reports all mode", str(full.get("mode")))
	var full_changed: Array = full.get("changed", [])
	var found_z := false
	var found_inline_material := false
	for node in full_changed:
		if str(node.get("path", "")).ends_with("Sprite2D"):
			for prop in node.get("properties", []):
				if prop.get("property", "") == "z_index":
					found_z = true
				if prop.get("property", "") == "material":
					found_inline_material = true
	_check(found_z, "all mode detects z_index", str(full_changed))
	_check(found_inline_material, "all mode detects an inline material change", str(full_changed))

func _test_impact(analysis) -> void:
	var by_path = analysis.impact_analysis({"path": TARGET_SCRIPT})
	_check(by_path.get("ok", false), "impact_analysis by path succeeds", str(by_path.get("error", "")))
	var files: Array = by_path.get("files", [])
	var found_ref := false
	for entry in files:
		if str(entry.get("file", "")) == REF_SCRIPT:
			found_ref = true
	_check(found_ref, "path impact finds the preload owner", str(files))
	_check(int(by_path.get("total_hits", 0)) >= 1, "path impact has hits", str(by_path.get("total_hits")))

	var by_symbol = analysis.impact_analysis({"symbol": "_ready"})
	_check(by_symbol.get("ok", false), "impact_analysis by symbol succeeds", str(by_symbol.get("error", "")))
	var symbol_hits: Array = by_symbol.get("hits", [])
	var found_target := false
	for hit in symbol_hits:
		if str(hit.get("file", "")) == TARGET_SCRIPT:
			found_target = true
	_check(found_target, "symbol impact finds _ready in the target script", str(symbol_hits.size()))

	# Pagination must not lose hits.
	var page1 = analysis.impact_analysis({"symbol": "_ready", "limit": 1})
	_check(page1.get("ok", false) and page1.get("hits", []).size() == 1, "page 1 returns one hit", str(page1.get("returned")))
	_check(page1.get("has_more") == true and page1.get("next_offset") != null, "page 1 reports more", str(page1.get("next_offset")))
	var page2 = analysis.impact_analysis({"symbol": "_ready", "limit": 1, "offset": int(page1.get("next_offset"))})
	_check(page2.get("ok", false) and page2.get("hits", []).size() >= 1, "page 2 returns the next hit", str(page2.get("returned")))
	_check(str(page2.get("hits", [{}])[0].get("text", "")) != str(page1.get("hits", [{}])[0].get("text", "")) or str(page2.get("hits", [{}])[0].get("file", "")) != str(page1.get("hits", [{}])[0].get("file", "")),
		"page 2 is a different hit", str(page2.get("hits")))

func _cleanup() -> void:
	for path in [FROM_SCENE, TO_SCENE, TARGET_SCRIPT, REF_SCRIPT, REF_SCENE]:
		var abs := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
		if FileAccess.file_exists(abs + ".uid"):
			DirAccess.remove_absolute(abs + ".uid")
