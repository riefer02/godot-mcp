@tool
extends EditorPlugin
## Godot MCP Plugin
## Connects to the godot-mcp-server via WebSocket and executes tools.

const MCPClientScript = preload("res://addons/godot_mcp/mcp_client.gd")
const ToolExecutorScript = preload("res://addons/godot_mcp/tool_executor.gd")
const ClientConfig = preload("res://addons/godot_mcp/utils/client_config.gd")
const FileUndoScript = preload("res://addons/godot_mcp/utils/file_undo.gd")
const CLIENT_MENU_ITEM := "MCP: Connect an AI client…"

const MCP_RUNTIME_AUTOLOAD_NAME := "MCPRuntime"
const MCP_RUNTIME_AUTOLOAD_PATH := "res://addons/godot_mcp/runtime/mcp_runtime.gd"

var _mcp_client: Node  # MCPClient
var _tool_executor: Node  # ToolExecutor
var _status_label: Label
var _client_dialog: AcceptDialog
var _client_status_label: Label
var _client_menu_added := false
var _file_undo: Node

func _enter_tree() -> void:
	print("[Godot MCP] Plugin loading...")

	# Create MCP client
	_mcp_client = MCPClientScript.new()
	_mcp_client.name = "MCPClient"
	add_child(_mcp_client)

	# Create the global file-undo bridge before the executor wires its tools.
	_file_undo = FileUndoScript.new()
	_file_undo.name = "FileUndo"
	add_child(_file_undo)
	_file_undo.setup(self)

	# Create tool executor
	_tool_executor = ToolExecutorScript.new()
	_tool_executor.name = "ToolExecutor"
	add_child(_tool_executor)  # _ready() runs here, creating child tools
	_tool_executor.set_editor_plugin(self)  # Now _visualizer_tools exists
	_tool_executor.set_file_undo(_file_undo)
	if _tool_executor.has_method("set_mcp_client"):
		_tool_executor.set_mcp_client(_mcp_client)

	# Connect signals
	_mcp_client.connected.connect(_on_connected)
	_mcp_client.disconnected.connect(_on_disconnected)
	_mcp_client.tool_requested.connect(_on_tool_requested)
	_mcp_client.client_count_changed.connect(_on_client_count_changed)
	_mcp_client.runtime_status_changed.connect(_on_runtime_status_changed)

	# Add status indicator to editor
	_setup_status_indicator()

	# One-click client configuration (Project > Tools)
	_setup_client_menu()

	# Start connection
	_mcp_client.connect_to_server()

	print("[Godot MCP] Plugin loaded - connecting to MCP server...")

func _enable_plugin() -> void:
	# _enable_plugin() runs once when the user toggles the plugin ON in
	# Project > Project Settings > Plugins. _enter_tree() runs every time
	# the editor opens. We register the runtime autoload here so we don't
	# touch the user's project.godot on every editor restart.
	_register_runtime_autoload()

func _disable_plugin() -> void:
	_unregister_runtime_autoload()

func _exit_tree() -> void:
	print("[Godot MCP] Plugin unloading...")

	if _mcp_client:
		_mcp_client.disconnect_from_server()
		_mcp_client.queue_free()

	if _tool_executor:
		_tool_executor.queue_free()

	if _file_undo:
		_file_undo.queue_free()
		_file_undo = null

	if _status_label:
		remove_control_from_container(EditorPlugin.CONTAINER_TOOLBAR, _status_label)
		_status_label.queue_free()

	if _client_dialog:
		_client_dialog.queue_free()
		_client_dialog = null

	if _client_menu_added and has_method("remove_tool_menu_item"):
		remove_tool_menu_item(CLIENT_MENU_ITEM)
		_client_menu_added = false

	print("[Godot MCP] Plugin unloaded")

func _register_runtime_autoload() -> void:
	if not FileAccess.file_exists(MCP_RUNTIME_AUTOLOAD_PATH):
		push_warning("[Godot MCP] Runtime autoload script missing: %s" % MCP_RUNTIME_AUTOLOAD_PATH)
		return
	# add_autoload_singleton is idempotent for the same name+path.
	add_autoload_singleton(MCP_RUNTIME_AUTOLOAD_NAME, MCP_RUNTIME_AUTOLOAD_PATH)
	print("[Godot MCP] Registered autoload '%s' -> %s" % [MCP_RUNTIME_AUTOLOAD_NAME, MCP_RUNTIME_AUTOLOAD_PATH])

func _unregister_runtime_autoload() -> void:
	# Only remove if the autoload is ours; don't stomp a user's same-named
	# autoload pointing somewhere else.
	var key := "autoload/" + MCP_RUNTIME_AUTOLOAD_NAME
	if not ProjectSettings.has_setting(key):
		return
	var current_path := str(ProjectSettings.get_setting(key, ""))
	if current_path.lstrip("*") != MCP_RUNTIME_AUTOLOAD_PATH:
		print("[Godot MCP] Autoload '%s' points to %s; leaving it alone." % [MCP_RUNTIME_AUTOLOAD_NAME, current_path])
		return
	remove_autoload_singleton(MCP_RUNTIME_AUTOLOAD_NAME)
	print("[Godot MCP] Unregistered autoload '%s'" % MCP_RUNTIME_AUTOLOAD_NAME)

func _on_runtime_status_changed(connected: bool) -> void:
	if not _status_label:
		return
	if connected:
		var current := _status_label.text
		if current.find(" + Runtime") < 0:
			_status_label.text = current + " + Runtime"
	else:
		_status_label.text = _status_label.text.replace(" + Runtime", "")

func _setup_status_indicator() -> void:
	"""Add a small status label to the editor toolbar."""
	_status_label = Label.new()
	_status_label.text = "MCP: Connecting..."
	_status_label.add_theme_color_override("font_color", Color.YELLOW)
	_status_label.add_theme_font_size_override("font_size", 20)
	add_control_to_container(EditorPlugin.CONTAINER_TOOLBAR, _status_label)

func _on_connected() -> void:
	print("[Godot MCP] Connected to MCP server")
	if _status_label:
		_status_label.text = "MCP: No Agent"
		_status_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.0))  # orange

func _on_disconnected() -> void:
	print("[Godot MCP] Disconnected from MCP server")
	if _status_label:
		_status_label.text = "MCP: Disconnected"
		_status_label.add_theme_color_override("font_color", Color.RED)

func _on_client_count_changed(count: int) -> void:
	if not _status_label:
		return
	if count > 0:
		_status_label.text = "MCP: Agent Active" if count == 1 else "MCP: Agents (%d)" % count
		_status_label.add_theme_color_override("font_color", Color.GREEN)
	else:
		_status_label.text = "MCP: No Agent"
		_status_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.0))  # orange

func _on_tool_requested(request_id: String, tool_name: String, args: Dictionary) -> void:
	"""Handle incoming tool request from MCP server.

	execute_tool is a coroutine (at least one tool — `wait` — uses `await`),
	so we MUST await it here. For non-coroutine tools the await returns
	immediately with the Dictionary, so there is no overhead for the common
	case."""
	print("[Godot MCP] Executing tool: ", tool_name)

	var result: Dictionary = await _tool_executor.execute_tool(tool_name, args)

	var success: bool = result.get(&"ok", false)
	# We keep the full dict and ship it as `result` regardless of success so
	# structured failure details (open_in_editor, where, clamped, …) survive
	# the round-trip to the agent. The top-level `error` string is kept on
	# failure for clients that only read that field.
	if success:
		result.erase(&"ok")
		_mcp_client.send_tool_result(request_id, true, result)
	else:
		var error: String = result.get(&"error", "Unknown error")
		_mcp_client.send_tool_result(request_id, false, result, error)


# =============================================================================
# One-click client configuration
# =============================================================================
func _setup_client_menu() -> void:
	if not has_method("add_tool_menu_item"):
		return
	add_tool_menu_item(CLIENT_MENU_ITEM, _show_client_dialog)
	_client_menu_added = true

func _show_client_dialog() -> void:
	if _client_dialog == null:
		_build_client_dialog()
	_client_dialog.popup_centered(Vector2i(600, 480))

func _build_client_dialog() -> void:
	_client_dialog = AcceptDialog.new()
	_client_dialog.title = "Connect an AI client"
	_client_dialog.min_size = Vector2i(560, 420)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var intro := Label.new()
	intro.text = "Writes the godot-mcp server entry into the client's config. Existing entries are kept and a .godot-mcp.bak backup is made first. Restart the client afterwards."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(intro)

	for client in ClientConfig.clients():
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = str(client.get("name", ""))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var button := Button.new()
		button.text = "Copy command" if str(client.get("kind", "")) == "command" else "Connect"
		button.pressed.connect(_on_client_button.bind(str(client.get("id", ""))))
		row.add_child(label)
		row.add_child(button)
		box.add_child(row)

	_client_status_label = Label.new()
	_client_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_client_status_label.add_theme_color_override("font_color", Color(0.65, 0.9, 0.65))
	box.add_child(_client_status_label)

	_client_dialog.add_child(box)
	add_child(_client_dialog)

func _on_client_button(client_id: String) -> void:
	var result := ClientConfig.write_client(client_id, ProjectSettings.globalize_path("res://"))
	if not result.get("ok", false):
		_client_status_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
		_client_status_label.text = "Failed: " + str(result.get("error", "unknown error"))
		return

	_client_status_label.add_theme_color_override("font_color", Color(0.65, 0.9, 0.65))
	if result.has("command"):
		DisplayServer.clipboard_set(str(result.get("command", "")))
		_client_status_label.text = "Copied to clipboard:\n" + str(result.get("command", ""))
	else:
		_client_status_label.text = str(result.get("message", "Done"))
