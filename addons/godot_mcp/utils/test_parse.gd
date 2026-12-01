@tool
extends SceneTree
## Parse-checks every addon script.
##
## WHY THIS EXISTS, AND WHY IT IS NOT JUST `if load(path) == null`
##
## `load()` returns a non-null GDScript object even when the script failed to
## parse, so a check written that way reports "0 parse failures" on a file that
## does not compile. That is not theoretical: a duplicate `var _gate` in
## scene_tools.gd shipped past such a check and only surfaced when the addon
## was loaded inside a real editor.
##
## `reload()` is the reliable signal — it returns ERR_PARSE_ERROR (43) — with
## `can_instantiate()` as a corroborating check.
##
## The file list is discovered, not hard-coded: a hard-coded list is how
## plugin.gd and mcp_client.gd went unchecked (a stray line-join in
## mcp_client.gd parsed fine here and broke the whole plugin in the editor).
##
## Run: godot --headless --script addons/godot_mcp/utils/test_parse.gd

func _init() -> void:
	var failed := 0
	var scripts: Array[String] = []
	_collect("res://addons", scripts)
	scripts.sort()

	for path in scripts:
		# Reloading the script that is currently executing fails with
		# "Cannot reload script while instances exist"; it has already parsed
		# to get here, so skip it.
		if path == "res://addons/godot_mcp/utils/test_parse.gd":
			continue
		var script: GDScript = load(path)
		if script == null:
			print("  FAIL  %s  <- load() returned null" % path)
			failed += 1
			continue
		var reload_error := script.reload()
		var instantiable := script.can_instantiate()
		if reload_error != OK or not instantiable:
			print("  FAIL  %s  <- reload=%s can_instantiate=%s" % [
				path, error_string(reload_error), instantiable
			])
			failed += 1
		else:
			print("  ok    %s" % path)

	print("\n%d scripts, %d parse failures" % [scripts.size(), failed])
	quit(1 if failed > 0 else 0)

func _collect(path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := path.path_join(name)
		if dir.current_is_dir():
			_collect(full, out)
		elif name.ends_with(".gd"):
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()
