extends SceneTree
## Checks the one-click client config writer without opening an editor.
## Run: godot --headless --script addons/godot_mcp/utils/test_client_config.gd

const ClientConfig = preload("res://addons/godot_mcp/utils/client_config.gd")

var _failures := 0
var _checks := 0

func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("  %s  %s%s" % ["ok  " if ok else "FAIL", label, ("  <- " + detail) if detail else ""])

func _initialize() -> void:
	print("--- client config ---")
	# Unique base per run: a failed earlier run must not poison this one.
	var base := OS.get_temp_dir().path_join("godot_mcp_client_config_test_%d" % Time.get_ticks_usec())
	var project := base.path_join("project")
	_cleanup(base)
	DirAccess.make_dir_recursive_absolute(project)

	# Fresh write, then read it back.
	var first := ClientConfig.write_client("cursor", project, base)
	_check(first.get("ok", false), "writes a fresh Cursor config", str(first.get("error", "")))
	var path: String = first.get("path", "")
	_check(path == base.path_join(".cursor/mcp.json"), "target path is the Cursor config", path)
	var data := _read_json(path)
	_check(data.get("mcpServers", {}).has("godot"), "entry is under mcpServers.godot")
	var entry: Dictionary = data.get("mcpServers", {}).get("godot", {})
	_check(entry.get("command", "") != "", "entry has a command")
	_check(entry.get("env", {}).get("GODOT_MCP_PROFILE", "") == "core", "new entries default to the core profile")

	# Merging must keep unrelated servers.
	var existing := {"mcpServers": {"other": {"command": "keep-me"}}}
	_write_json(path, existing)
	var merged := ClientConfig.write_client("cursor", project, base)
	_check(merged.get("ok", false), "merges into an existing config")
	var after := _read_json(path)
	_check(after.get("mcpServers", {}).has("other"), "existing server survives the merge")
	_check(after.get("mcpServers", {}).has("godot"), "godot entry was added")
	_check(FileAccess.file_exists(path + ".godot-mcp.bak"), "a backup is written before merging")

	# Invalid JSON must be refused, not overwritten.
	var bad_path := base.path_join(".cursor/mcp.json")
	var writer := FileAccess.open(bad_path, FileAccess.WRITE)
	writer.store_string("{ this is not json")
	writer.close()
	var refused := ClientConfig.write_client("cursor", project, base)
	_check(not refused.get("ok", true), "invalid JSON is refused")
	_check(FileAccess.file_exists(bad_path), "refused write leaves the file in place")

	# Project-scoped client.
	var project_write := ClientConfig.write_client("claude_code", project, base)
	_check(project_write.get("ok", false), "writes a project .mcp.json")
	_check(FileAccess.file_exists(project.path_join(".mcp.json")), "project config exists at the project root")

	# VS Code uses the "servers" root and a stdio type.
	var vscode := ClientConfig.write_client("vscode", project, base)
	_check(vscode.get("ok", false), "writes VS Code config")
	var vs := _read_json(project.path_join(".vscode/mcp.json"))
	_check(vs.has("servers"), "VS Code uses the servers key")
	_check(vs.get("servers", {}).get("godot", {}).get("type", "") == "stdio", "VS Code entry is type=stdio")

	# Command-only clients return a copyable command and write nothing.
	var codex := ClientConfig.write_client("codex", project, base)
	_check(codex.get("ok", false), "codex returns a command")
	_check(str(codex.get("command", "")).contains("codex mcp add"), "command is the codex form")

	# A local checkout can point the client at its built dist instead of npm.
	OS.set_environment("GODOT_MCP_DEV_SERVER", "/tmp/fake-godot-mcp.js")
	var local = ClientConfig.write_client("local_dev", project, base)
	_check(local.get("ok", false), "writes the local-dev client", str(local.get("error", "")))
	var local_data := _read_json(project.path_join(".mcp.json"))
	var local_entry: Dictionary = local_data.get("mcpServers", {}).get("godot", {})
	_check(local_entry.get("command", "") == "node", "local-dev uses node", str(local_entry))
	_check(local_entry.get("args", [""])[0] == "/tmp/fake-godot-mcp.js", "local-dev uses the configured path", str(local_entry))
	OS.unset_environment("GODOT_MCP_DEV_SERVER")

	# Unknown client is rejected.
	var unknown := ClientConfig.write_client("nope", project, base)
	_check(not unknown.get("ok", true), "unknown client is rejected")

	_cleanup(base)
	print("--- %d checks, %d failures ---" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var handle := FileAccess.open(path, FileAccess.READ)
	var parsed = JSON.parse_string(handle.get_as_text())
	handle.close()
	return parsed if parsed is Dictionary else {}

func _write_json(path: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var handle := FileAccess.open(path, FileAccess.WRITE)
	handle.store_string(JSON.stringify(data))
	handle.close()

func _cleanup(dir: String) -> void:
	var abs := dir
	if not DirAccess.dir_exists_absolute(abs):
		return
	for child in DirAccess.get_directories_at(abs):
		_cleanup(abs.path_join(child))
	for file in DirAccess.get_files_at(abs):
		DirAccess.remove_absolute(abs.path_join(file))
	DirAccess.remove_absolute(abs)
