@tool
extends RefCounted
class_name MCPClientConfig
## Writes MCP client configuration for the godot-mcp server.
##
## The plugin owns this instead of asking the user to hand-edit JSON. Every
## writer merges into the existing file and takes a `.godot-mcp.bak` backup
## first, so a bad merge can never destroy an unrelated server entry.
##
## `base_dir` is injectable for tests; in the editor it defaults to the user's
## home directory. Project-scoped clients get the project directory instead.

const SERVER_NAME := "godot"
const SERVER_PACKAGE := "godot-mcp-server"

## Clients whose config is a file we can write safely.
## kind: "json" (path, root key) or "command" (nothing to write, show a command)
static func clients() -> Array:
	var list := [
		{
			"id": "claude_code",
			"name": "Claude Code (project .mcp.json)",
			"kind": "json",
			"scope": "project",
			"path": ".mcp.json",
			"root": "mcpServers",
		},
		{
			"id": "claude_desktop",
			"name": "Claude Desktop",
			"kind": "json",
			"scope": "home",
			"path": _claude_desktop_path(),
			"root": "mcpServers",
		},
		{
			"id": "cursor",
			"name": "Cursor",
			"kind": "json",
			"scope": "home",
			"path": ".cursor/mcp.json",
			"root": "mcpServers",
		},
		{
			"id": "vscode",
			"name": "VS Code / Copilot (project .vscode/mcp.json)",
			"kind": "json",
			"scope": "project",
			"path": ".vscode/mcp.json",
			"root": "servers",
		},
		{
			"id": "windsurf",
			"name": "Windsurf",
			"kind": "json",
			"scope": "home",
			"path": ".codeium/windsurf/mcp_config.json",
			"root": "mcpServers",
		},
		{
			"id": "gemini",
			"name": "Gemini CLI",
			"kind": "json",
			"scope": "home",
			"path": ".gemini/settings.json",
			"root": "mcpServers",
		},
		{
			"id": "opencode",
			"name": "opencode (project opencode.json)",
			"kind": "json",
			"scope": "project",
			"path": "opencode.json",
			"root": "mcp",
		},
		{
			"id": "codex",
			"name": "Codex CLI",
			"kind": "command",
			"command": "codex mcp add godot -- npx -y godot-mcp-server",
		},
	]
	# A development checkout cannot use the published npm package (it is a
	# different version). If the user points at a built dist, offer it.
	var dev_server := OS.get_environment("GODOT_MCP_DEV_SERVER").strip_edges()
	if not dev_server.is_empty():
		list.push_front({
			"id": "local_dev",
			"name": "Local build (GODOT_MCP_DEV_SERVER)",
			"kind": "json",
			"scope": "project",
			"path": ".mcp.json",
			"root": "mcpServers",
		})
	return list

static func _claude_desktop_path() -> String:
	match OS.get_name():
		"macOS":
			return "Library/Application Support/Claude/claude_desktop_config.json"
		"Windows":
			return "Claude/claude_desktop_config.json"
		_:
			return ".config/Claude/claude_desktop_config.json"

## The entry every client needs. `npx -y` means no global install.
static func server_entry(client_id: String = "") -> Dictionary:
	if client_id == "local_dev":
		return {
			"command": "node",
			"args": [OS.get_environment("GODOT_MCP_DEV_SERVER").strip_edges()],
			"env": {"GODOT_MCP_PROFILE": "core"},
		}
	var entry := {
		"command": "npx",
		"args": ["-y", SERVER_PACKAGE],
		"env": {"GODOT_MCP_PROFILE": "core"},
	}
	if OS.get_name() == "Windows":
		entry["command"] = "cmd"
		entry["args"] = ["/c", "npx", "-y", SERVER_PACKAGE]
	if client_id == "vscode":
		entry["type"] = "stdio"
	if client_id == "opencode":
		entry = {
			"type": "local",
			"command": ["npx", "-y", SERVER_PACKAGE],
			"enabled": true,
			"environment": {"GODOT_MCP_PROFILE": "core"},
		}
	return entry

static func resolve_base(base_dir: String, scope: String, project_dir: String) -> String:
	if scope == "project":
		return project_dir
	if not base_dir.is_empty():
		return base_dir
	if OS.get_name() == "Windows":
		var appdata := OS.get_environment("APPDATA")
		if not appdata.is_empty():
			return appdata
	return OS.get_environment("HOME")

static func target_path(client: Dictionary, base_dir: String, project_dir: String) -> String:
	var base := resolve_base(base_dir, str(client.get("scope", "home")), project_dir)
	return base.path_join(str(client.get("path", "")))

## Write (or merge) one client's config. Returns {ok, path, message} or
## {ok:false, error}. Never throws; invalid existing JSON is reported rather
## than overwritten.
static func write_client(client_id: String, project_dir: String, base_dir: String = "") -> Dictionary:
	var client: Dictionary = {}
	for c in clients():
		if c.get("id", "") == client_id:
			client = c
			break
	if client.is_empty():
		return {"ok": false, "error": "Unknown client: " + client_id}

	if client.get("kind", "") == "command":
		return {
			"ok": true,
			"path": "",
			"command": client.get("command", ""),
			"message": "Run this once in a terminal, then restart the client:\n\n" + str(client.get("command", "")),
		}

	var path := target_path(client, base_dir, project_dir)
	var root := str(client.get("root", "mcpServers"))
	var data: Dictionary = {}
	if FileAccess.file_exists(path):
		var reader := FileAccess.open(path, FileAccess.READ)
		if reader == null:
			return {"ok": false, "error": "Cannot read existing config: " + path}
		var text := reader.get_as_text()
		reader.close()
		if not text.strip_edges().is_empty():
			var json := JSON.new()
			if json.parse(text) != OK:
				return {"ok": false, "error": "Existing config is not valid JSON; refusing to overwrite: " + path}
			var parsed = json.data
			if parsed == null or not parsed is Dictionary:
				return {"ok": false, "error": "Existing config is not a JSON object; refusing to overwrite: " + path}
			data = parsed
		var backup := path + ".godot-mcp.bak"
		DirAccess.copy_absolute(path, backup)

	var container: Dictionary = data.get(root, {})
	if not container is Dictionary:
		return {"ok": false, "error": "Existing config has a non-object '%s' key; refusing to overwrite: %s" % [root, path]}
	container[SERVER_NAME] = server_entry(client_id)
	data[root] = container

	var dir_error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if dir_error != OK:
		return {"ok": false, "error": "Cannot create config directory for " + path}

	var writer := FileAccess.open(path, FileAccess.WRITE)
	if writer == null:
		return {"ok": false, "error": "Cannot write config: " + path}
	writer.store_string(JSON.stringify(data, "\t"))
	writer.close()

	return {
		"ok": true,
		"path": path,
		"message": "Wrote %s. Restart the client to pick it up." % path,
	}
