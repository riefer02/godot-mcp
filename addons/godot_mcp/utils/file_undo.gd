@tool
extends Node
class_name MCPFileUndo
## Registers file operations in the editor's global undo history.
##
## Scene edits use the per-scene history (see SceneTools). Files are not part
## of a scene, so they go to `EditorUndoRedoManager.GLOBAL_HISTORY`; the
## `undo`/`redo` tools take `scope: "scene" | "global" | "auto"` so either can
## be reached. This is what makes create/delete/rename recoverable instead of
## "use version control".

var _history: UndoRedo = null
var _plugin: EditorPlugin = null

func setup(plugin: EditorPlugin) -> void:
	_plugin = plugin
	if plugin == null:
		_history = null
		return
	var manager: EditorUndoRedoManager = plugin.get_undo_redo()
	_history = manager.get_history_undo_redo(EditorUndoRedoManager.GLOBAL_HISTORY) if manager else null

func is_ready() -> bool:
	return _history != null

func register_create(path: String, bytes_b64: String) -> void:
	if not is_ready():
		return
	_history.create_action("MCP: create " + path.get_file(), UndoRedo.MERGE_DISABLE)
	_history.add_do_method(Callable(self, "write_bytes").bind(path, bytes_b64))
	_history.add_undo_method(Callable(self, "delete_paths").bind(path))
	_history.commit_action(false)

func register_delete(path: String, bytes_b64: String, uid_bytes_b64: String = "") -> void:
	if not is_ready():
		return
	_history.create_action("MCP: delete " + path.get_file(), UndoRedo.MERGE_DISABLE)
	_history.add_do_method(Callable(self, "delete_paths").bind(path))
	_history.add_undo_method(Callable(self, "write_bytes_and_uid").bind(path, bytes_b64, uid_bytes_b64))
	_history.commit_action(false)

func register_rename(old_path: String, new_path: String) -> void:
	if not is_ready():
		return
	_history.create_action("MCP: rename " + old_path.get_file(), UndoRedo.MERGE_DISABLE)
	_history.add_do_method(Callable(self, "move_path_with_uid").bind(old_path, new_path))
	_history.add_undo_method(Callable(self, "move_path_with_uid").bind(new_path, old_path))
	_history.commit_action(false)

func register_edit(path: String, old_bytes_b64: String, new_bytes_b64: String) -> void:
	if not is_ready():
		return
	_history.create_action("MCP: edit " + path.get_file(), UndoRedo.MERGE_DISABLE)
	_history.add_do_method(Callable(self, "write_bytes").bind(path, new_bytes_b64))
	_history.add_undo_method(Callable(self, "write_bytes").bind(path, old_bytes_b64))
	_history.commit_action(false)

func write_bytes(path: String, bytes_b64: String) -> void:
	var abs := _abs(path)
	var handle := FileAccess.open(abs, FileAccess.WRITE)
	if handle == null:
		push_error("[MCP] file undo could not write %s" % abs)
		return
	handle.store_buffer(Marshalls.base64_to_raw(bytes_b64))
	handle.close()
	_refresh()

func delete_path(path: String) -> void:
	var abs := _abs(path)
	if FileAccess.file_exists(abs):
		DirAccess.remove_absolute(abs)
		_refresh()

func delete_paths(path: String) -> void:
	delete_path(path)
	# Godot 4.4+ keeps a .uid sidecar next to scripts/shaders. Leaving it
	# behind on delete is an orphan; leaving it behind on undo is a stale id.
	delete_path(path + ".uid")

func write_bytes_and_uid(path: String, bytes_b64: String, uid_bytes_b64: String) -> void:
	write_bytes(path, bytes_b64)
	if uid_bytes_b64.is_empty():
		return
	var handle := FileAccess.open(_abs(path) + ".uid", FileAccess.WRITE)
	if handle == null:
		push_error("[MCP] file undo could not write .uid for %s" % path)
		return
	handle.store_buffer(Marshalls.base64_to_raw(uid_bytes_b64))
	handle.close()
	_refresh()

func move_path_with_uid(from_path: String, to_path: String) -> void:
	move_path(from_path, to_path)
	move_path(from_path + ".uid", to_path + ".uid")

func move_path(from_path: String, to_path: String) -> void:
	var from_abs := _abs(from_path)
	var to_abs := _abs(to_path)
	if not FileAccess.file_exists(from_abs):
		return
	DirAccess.make_dir_recursive_absolute(to_abs.get_base_dir())
	DirAccess.rename_absolute(from_abs, to_abs)
	_refresh()

func _abs(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path

func _refresh() -> void:
	if _plugin:
		var filesystem := _plugin.get_editor_interface().get_resource_filesystem()
		if filesystem and not filesystem.is_scanning():
			filesystem.scan()
