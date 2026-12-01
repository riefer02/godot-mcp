@tool
extends EditorPlugin
## Editor-context self test for the godot_mcp addon.
##
## The other GDScript checks run with `godot --headless --script`, which is a
## plain MainLoop — not the editor. That misses everything that only exists in
## a real editor: EditorPlugin wiring, EditorInterface / EditorFileSystem
## access, and `@tool` coroutines awaiting `process_frame`. A duplicate
## variable in scene_tools.gd got past the headless suite and only broke here,
## because the plugin failed to compile when the editor loaded it.
##
## Inert unless GODOT_MCP_SELFTEST=1, so enabling it in project.godot does not
## disturb the headless checks.
##
## Run:
##   GODOT_MCP_SELFTEST=1 godot --headless --editor --quit-after 900
## Exits non-zero on failure, so CI can rely on it.

const ToolExecutor = preload("res://addons/godot_mcp/tool_executor.gd")

var _failures := 0
var _checks := 0

func _enter_tree() -> void:
	if OS.get_environment("GODOT_MCP_SELFTEST") != "1":
		return
	_run.call_deferred()

func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("  %s  %s%s" % ["ok  " if ok else "FAIL", label, ("  <- " + detail) if detail else ""])

func _run() -> void:
	await get_tree().process_frame
	print("--- editor-context self test ---")

	var ex = ToolExecutor.new()
	ex.name = "SelfTestExecutor"
	add_child(ex)
	ex.set_editor_plugin(self)

	# The executor used by the real plugin gets this bridge; the self-test has
	# its own executor, so wire one here too.
	var file_undo = load("res://addons/godot_mcp/utils/file_undo.gd").new()
	file_undo.name = "SelfTestFileUndo"
	add_child(file_undo)
	file_undo.setup(self)
	ex.set_file_undo(file_undo)

	# The change most likely to break outside headless: rescan_filesystem is a
	# coroutine that awaits process_frame inside an @tool EditorPlugin, and it
	# was previously the most-called tool in the whole system.
	var r = await ex.execute_tool("rescan_filesystem", {})
	_check(typeof(r) == TYPE_DICTIONARY, "rescan_filesystem returns a Dictionary (not a coroutine state)", str(typeof(r)))
	if typeof(r) == TYPE_DICTIONARY:
		_check(r.get("ok") == true, "rescan_filesystem succeeds", str(r.get("error", "")))
		_check(r.has("synchronized"), "reports synchronized")
		_check(r.get("synchronized") == true, "synchronized is true",
			"waited_ms=%s was_already_scanning=%s" % [r.get("waited_ms"), r.get("was_already_scanning")])

	var r2 = await ex.execute_tool("rescan_filesystem", {})
	_check(typeof(r2) == TYPE_DICTIONARY and r2.get("ok") == true, "second rescan succeeds")
	_check(typeof(r2) == TYPE_DICTIONARY and r2.get("synchronized") == true, "second call also reports synchronized")

	# Ordinary dispatch, to prove the executor still routes after the
	# coroutine special-case was added.
	var settings = await ex.execute_tool("get_project_settings", {"category": "application"})
	_check(typeof(settings) == TYPE_DICTIONARY and settings.get("ok") == true,
		"get_project_settings routes through the executor", str(settings.get("error", "")))

	var missing = await ex.execute_tool("no_such_tool_xyz", {})
	_check(typeof(missing) == TYPE_DICTIONARY and missing.get("ok") == false, "unknown tool is rejected cleanly")

	# Path confinement must hold in the editor context too.
	var escaped = await ex.execute_tool("read_file", {"path": "res://../../etc/passwd"})
	_check(typeof(escaped) == TYPE_DICTIONARY and escaped.get("ok") == false,
		"path confinement applies in the editor", str(escaped.get("ok")))

	# Runtime-only tools must report a clear error rather than half-working
	# when no game is running.
	var probe = await ex.execute_tool("probe_ui", {})
	_check(typeof(probe) == TYPE_DICTIONARY, "runtime tool returns a Dictionary with no game running")

	await _check_undo_round_trip(ex)
	await _check_write_diagnostics(ex)
	await _check_file_undo(ex)

	print("--- %d checks, %d failures ---" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)

## File create/delete/rename/edit go to the global history.
func _check_file_undo(ex) -> void:
	var path := "res://.godot_mcp_selftest_file_undo.gd"
	var renamed := "res://.godot_mcp_selftest_file_renamed.gd"
	for p in [path, renamed]:
		var abs := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)

	var created = await ex.execute_tool("create_script", {
		"path": path, "content": "extends Node\n", "validate": false,
	})
	_check(typeof(created) == TYPE_DICTIONARY and created.get("ok") == true,
		"file undo: create_script", str(created.get("error", "")))
	var history = await ex.execute_tool("get_undo_history", {})
	_check(typeof(history) == TYPE_DICTIONARY and history.get("global", {}).get("can_undo") == true,
		"file undo: global history has the create", str(history.get("global")))

	var undone = await ex.execute_tool("undo", {"scope": "global"})
	_check(typeof(undone) == TYPE_DICTIONARY and undone.get("undone") == true,
		"file undo: undo create", str(undone.get("error", "")))
	_check(not FileAccess.file_exists(ProjectSettings.globalize_path(path)), "file undo: create was reverted")

	var redone = await ex.execute_tool("redo", {"scope": "global"})
	_check(typeof(redone) == TYPE_DICTIONARY and redone.get("redone") == true,
		"file undo: redo create", str(redone.get("error", "")))
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(path)), "file undo: create was restored")

	var edited = await ex.execute_tool("edit_script", {
		"edit": {"file": path, "type": "snippet_replace",
			"old_snippet": "extends Node", "new_snippet": "extends Node # touched"},
		"validate": false,
	})
	_check(typeof(edited) == TYPE_DICTIONARY and edited.get("ok") == true,
		"file undo: edit_script", str(edited.get("error", "")))
	await ex.execute_tool("undo", {"scope": "global"})
	_check(not _file_contains(path, "# touched"), "file undo: edit was reverted")
	await ex.execute_tool("redo", {"scope": "global"})
	_check(_file_contains(path, "# touched"), "file undo: edit was restored")

	var renamed_result = await ex.execute_tool("rename_file", {"old_path": path, "new_path": renamed})
	_check(typeof(renamed_result) == TYPE_DICTIONARY and renamed_result.get("ok") == true,
		"file undo: rename_file", str(renamed_result.get("error", "")))
	await ex.execute_tool("undo", {"scope": "global"})
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(path)) and not FileAccess.file_exists(ProjectSettings.globalize_path(renamed)),
		"file undo: rename was reverted")

	var deleted = await ex.execute_tool("delete_file", {"path": path, "confirm": true, "create_backup": false})
	_check(typeof(deleted) == TYPE_DICTIONARY and deleted.get("ok") == true,
		"file undo: delete_file", str(deleted.get("error", "")))
	await ex.execute_tool("undo", {"scope": "global"})
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(path)), "file undo: delete was reverted")

	for p in [path, renamed]:
		var abs := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
		if FileAccess.file_exists(abs + ".uid"):
			DirAccess.remove_absolute(abs + ".uid")
		if FileAccess.file_exists(abs + ".bak"):
			DirAccess.remove_absolute(abs + ".bak")

## A syntax error must arrive with the write, not after a second tool call.
func _check_write_diagnostics(ex) -> void:
	var path := "res://.godot_mcp_selftest_bad.gd"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var created = await ex.execute_tool("create_script", {
		"path": path,
		"content": "extends Node\nfunc _ready():\n\tvar x: int = \"nope\"\n",
	})
	_check(typeof(created) == TYPE_DICTIONARY and created.get("ok") == true,
		"create_script writes even when the code is bad", str(created.get("error", "")))
	_check(typeof(created) == TYPE_DICTIONARY and created.get("valid") == false,
		"create_script reports valid=false", str(created.get("valid")))
	var diagnostics: Array = created.get("diagnostics", []) if typeof(created) == TYPE_DICTIONARY else []
	_check(diagnostics.size() > 0, "create_script returns diagnostics", str(diagnostics.size()))

	var abs := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs):
		DirAccess.remove_absolute(abs)

	# C# without a .csproj must say "could not check", never "clean".
	var cs_path := "res://.godot_mcp_selftest.cs"
	var cs_abs := ProjectSettings.globalize_path(cs_path)
	if FileAccess.file_exists(cs_abs):
		DirAccess.remove_absolute(cs_abs)
	var cs = await ex.execute_tool("create_script", {
		"path": cs_path,
		"content": "public partial class SelfTest : Node { }\n",
	})
	_check(typeof(cs) == TYPE_DICTIONARY and cs.get("ok") == true,
		"create_script writes a .cs file", str(cs.get("error", "")))
	_check(typeof(cs) == TYPE_DICTIONARY and cs.get("diagnostics_status") == "not_checked",
		"C# without a csproj reports not_checked", str(cs.get("diagnostics_status")))
	_check(typeof(cs) == TYPE_DICTIONARY and str(cs.get("diagnostics_reason", "")).contains(".csproj"),
		"C# not_checked explains the missing project", str(cs.get("diagnostics_reason")))
	if FileAccess.file_exists(cs_abs):
		DirAccess.remove_absolute(cs_abs)

## Verify the promise the README now makes: an edit to the open scene is one
## editor undo step, and undo/redo actually restores the file.
func _check_undo_round_trip(ex) -> void:
	var path := "res://.godot_mcp_selftest_undo.tscn"
	# Clean any leftover from a crashed previous run.
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var created = await ex.execute_tool("create_scene", {
		"scene_path": path,
		"root_node_type": "Node3D",
		"root_node_name": "UndoRoot",
	})
	_check(typeof(created) == TYPE_DICTIONARY and created.get("ok") == true,
		"undo fixture scene created", str(created.get("error", "")))
	if typeof(created) != TYPE_DICTIONARY or created.get("ok") != true:
		return

	get_editor_interface().open_scene_from_path(path)
	await get_tree().process_frame
	await get_tree().process_frame

	var added = await ex.execute_tool("add_node", {
		"scene_path": path,
		"node_name": "UndoProbe",
		"node_type": "Node3D",
		"parent_path": ".",
	})
	_check(typeof(added) == TYPE_DICTIONARY and added.get("ok") == true,
		"add_node succeeds", str(added.get("error", "")))
	_check(typeof(added) == TYPE_DICTIONARY and added.get("undoable") == true,
		"add_node reports undoable on the open scene", str(added.get("undoable")))
	_check(_file_contains(path, "UndoProbe"), "node is present on disk after add")

	var history = await ex.execute_tool("get_undo_history", {})
	_check(typeof(history) == TYPE_DICTIONARY and history.get("can_undo") == true,
		"undo history reports an available action", str(history))

	var undone = await ex.execute_tool("undo", {})
	_check(typeof(undone) == TYPE_DICTIONARY and undone.get("undone") == true,
		"undo succeeds", str(undone.get("error", "")))
	_check(not _file_contains(path, "UndoProbe"), "undo removed the node from disk")

	var redone = await ex.execute_tool("redo", {})
	_check(typeof(redone) == TYPE_DICTIONARY and redone.get("redone") == true,
		"redo succeeds", str(redone.get("error", "")))
	_check(_file_contains(path, "UndoProbe"), "redo restored the node")

	# A scene that is not open must say so rather than pretend.
	get_editor_interface().close_scene()
	await get_tree().process_frame
	var other_path := "res://.godot_mcp_selftest_other.tscn"
	var other = await ex.execute_tool("create_scene", {
		"scene_path": other_path,
		"root_node_type": "Node3D",
	})
	var other_add = await ex.execute_tool("add_node", {
		"scene_path": other_path,
		"node_name": "NotOpen",
		"node_type": "Node3D",
	})
	_check(typeof(other_add) == TYPE_DICTIONARY and other_add.get("ok") == true,
		"edit to a closed scene still succeeds")
	_check(typeof(other_add) == TYPE_DICTIONARY and other_add.get("undoable") == false,
		"edit to a closed scene reports undoable=false", str(other_add.get("undoable")))

	for p in [path, other_path]:
		var abs := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)

func _file_contains(path: String, needle: String) -> bool:
	var handle := FileAccess.open(path, FileAccess.READ)
	if not handle:
		return false
	var text := handle.get_as_text()
	handle.close()
	return text.contains(needle)
