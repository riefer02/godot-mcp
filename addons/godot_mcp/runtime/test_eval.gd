extends SceneTree
## Real runtime eval checks. Run in a separate process, never the user's editor:
## godot --headless --script addons/godot_mcp/runtime/test_eval.gd

const Runtime = preload("res://addons/godot_mcp/runtime/mcp_runtime.gd")
const Codec = preload("res://addons/godot_mcp/utils/variant_codec.gd")

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	create_timer(30.0).timeout.connect(_on_timeout)
	_run.call_deferred()


func _on_timeout() -> void:
	print("EVAL_CHECKS FAILED: setup or execution timeout")
	quit(1)


func _check(passed: bool, detail: String) -> void:
	_checks += 1
	if not passed:
		_failures += 1
	print("PASS " if passed else "FAIL ", detail)


func _run() -> void:
	var runtime: Node = Runtime.new()
	root.add_child(runtime)
	runtime.set_process(false)
	var cases: Array = [
		["1 + 2", 3],
		["var items = [1, 2, 3]\nitems.pop_front()", 1],
		["await get_tree().create_timer(0.001).timeout\nreturn 7", 7],
		["if true:\n\treturn 9\nreturn 0", 9],
		["var answer = 4\nanswer", 4],
		["if true:\n\t5", 5],
	]
	for row: Array in cases:
		var result: Dictionary = await runtime._runtime_eval({"code": row[0], "confirm": true})
		_check(result.get("ok", false) and result.get("result") == row[1],
				"eval returns %s once: %s" % [row[1], result])
	var unconfirmed: Dictionary = await runtime._runtime_eval({"code": "return 1"})
	_check(not unconfirmed.get("ok", true), "confirmation gate remains enforced")
	var script_tools: Node = load("res://addons/godot_mcp/tools/script_tools.gd").new()
	var validation_path: String = "res://.godot/mcp_validation_contract.gd"
	var file: FileAccess = FileAccess.open(validation_path, FileAccess.WRITE)
	file.store_string("class_name MCPValidationFixture\nextends Node\nfunc _ready():\n\tpush_error(\"MUST NOT RUN\")\n")
	file.close()
	var validation: Dictionary = script_tools.validate_script({"path": validation_path})
	_check(validation.get("valid", false) and validation.get("exit_code") == 0,
			"saved class_name script validates without execution in a child engine")
	file = FileAccess.open(validation_path, FileAccess.WRITE)
	file.store_string("extends Node\nfunc broken(\n")
	file.close()
	validation = script_tools.validate_script({"path": validation_path})
	_check(not validation.get("valid", true) and validation.has("exit_code")
			and not validation.get("errors", []).is_empty(),
			"invalid saved script retains child errors even if Godot exits zero")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(validation_path))
	script_tools.free()
	# Keep the pre-fix run useful without overflowing the engine's script stack.
	if not OS.get_cmdline_user_args().has("--baseline"):
		var cycle: Dictionary = {}
		cycle["self"] = cycle
		var result: Dictionary = await runtime._runtime_eval({
				"code": "var d = {}\nd[\"self\"] = d\nreturn d", "confirm": true})
		_check(JSON.stringify(result).length() < 4096,
				"cyclic eval result is bounded before JSON serialization")
		cycle.clear()
		result = await runtime._runtime_eval({
				"code": "var d = {}\nd[\"left\"] = d\nd[\"right\"] = d\nreturn d", "confirm": true})
		_check(JSON.stringify(result).length() < 4096,
				"branching cyclic result cannot grow exponentially")
		var packed := PackedByteArray()
		packed.resize(10000)
		_check(Codec.serialize_value(packed).get("type") == &"Truncated",
				"oversized packed arrays obey the result budget")
		var node: Node = Node.new()
		node.free()
		_check(Codec.serialize_value(node) == null, "released object serializes as null")
		_check(Codec.serialize_value({"v": Vector3.ONE})["v"]["x"] == 1.0,
				"normal nested vector results are preserved")
	runtime.queue_free()
	await process_frame
	print("EVAL_CHECKS ", _checks, " failures=", _failures)
	quit(1 if _failures else 0)
