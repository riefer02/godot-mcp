@tool
extends SceneTree
## Exercises the deterministic playtest helpers with a real node tree:
## game_time freeze/step, frame-timed input_sequence, runtime_state digests,
## and scenario save/list/run.
##
## Run: godot --headless --script addons/godot_mcp/runtime/test_scenarios.gd

const Runtime = preload("res://addons/godot_mcp/runtime/mcp_runtime.gd")

var rt: Node
var player: CharacterBody2D
var _started := false
var _frames := 0
var _failures := 0
var _checks := 0

func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("  %s  %s%s" % ["ok  " if ok else "FAIL", label, ("  <- " + detail) if detail else ""])

func _make_tree() -> void:
	var root := Node2D.new()
	root.name = "TestRoot"
	player = CharacterBody2D.new()
	player.name = "Player"
	player.position = Vector2(12, 34)
	root.add_child(player)
	get_root().add_child(root)

func _process(_delta: float) -> bool:
	# Never return true: that ends the main loop and kills the coroutine
	# mid-await. The coroutine calls quit() when it is finished.
	_frames += 1
	if not _started:
		_started = true
		_run()
	if _frames > 1200:
		push_error("scenario test did not finish within 1200 frames")
		quit(2)
	return false

func _run() -> void:
	_make_tree()
	rt = Runtime.new()
	rt.name = "MCPRuntime"
	get_root().add_child(rt)

	# Freeze: the tree is paused, so gameplay does not advance.
	var frozen = await rt._game_time({"freeze": true})
	_check(frozen.get("ok", false) and frozen.get("frozen") == true, "freeze pauses the game", str(frozen))
	_check(paused == true, "SceneTree.paused is true after freeze")

	# Step: exactly N frames, then pause again.
	var stepped = await rt._game_time({"step_frames": 3})
	_check(stepped.get("ok", false), "step_frames succeeds", str(stepped.get("error", "")))
	_check(int(stepped.get("stepped_frames", 0)) == 3, "reports the requested frame count", str(stepped.get("stepped_frames")))
	_check(paused == true, "step re-pauses the frozen game")

	# step_until with a condition that is already true must stop on frame 1.
	var until = await rt._game_time({
		"step_until": {"kind": "node_exists", "node_path": "/root/TestRoot/Player"},
		"max_frames": 10,
	})
	_check(until.get("reached") == true and int(until.get("frames", 0)) >= 1,
		"step_until stops when the condition holds", str(until))

	# Structured state, sorted and numeric.
	var state = rt._runtime_state({"nodes": ["/root/TestRoot/Player", "/root/TestRoot/Missing"]})
	_check(state.get("ok", false) and int(state.get("count", 0)) == 2, "runtime_state returns both entries")
	var nodes: Array = state.get("nodes", [])
	_check(str(nodes[0].get("path", "")).ends_with("Missing"), "runtime_state sorts by path", str(nodes))
	_check(str(nodes[1].get("class", "")) == "CharacterBody2D", "runtime_state reports the class")
	var pos: Dictionary = nodes[1].get("position", {})
	_check(abs(float(pos.get("x", 0)) - 12.0) < 0.001, "runtime_state reports position.x", str(pos))

	# Frame-timed input: two steps, one press and one release.
	var seq = await rt._input_sequence({
		"steps": [
			{"at_frame": 0, "action": "jump", "pressed": true},
			{"at_frame": 2, "action": "jump", "pressed": false},
		],
		"settle_frames": 1,
	})
	_check(seq.get("ok", false) and int(seq.get("steps_applied", 0)) == 2,
		"input_sequence applies both steps", str(seq))
	_check(seq.get("actions_pressed_at_end", [null]).is_empty(),
		"input_sequence reports the key was released", str(seq.get("actions_pressed_at_end")))
	_check(int(seq.get("frames_elapsed", 0)) == 4, "frames_elapsed covers steps + settle", str(seq.get("frames_elapsed")))

	# Scenario round trip.
	var scenario_name := "selftest_scenario"
	var saved = rt._scenario({
		"op": "save",
		"name": scenario_name,
		"steps": [{"at_frame": 0, "action": "jump", "pressed": true}, {"at_frame": 1, "action": "jump", "pressed": false}],
		"checks": [{"kind": "node_exists", "node_path": "/root/TestRoot/Player"}],
		"settle_frames": 1,
	})
	_check(saved.get("ok", false), "scenario saves", str(saved.get("error", "")))
	_check(FileAccess.file_exists(str(saved.get("path", ""))), "scenario file exists")

	var listed = rt._scenario({"op": "list"})
	_check(listed.get("scenarios", []).has(str(saved.get("path", ""))), "scenario list includes it")

	var ran = await rt._scenario({"op": "run", "name": scenario_name})
	_check(ran.get("ok", false) and ran.get("passed") == true, "scenario run passes its checks", str(ran))

	# Bad names must be rejected, not written outside the directory.
	var bad = rt._scenario({"op": "save", "name": "../escape"})
	_check(bad.get("ok") == false, "scenario name traversal is rejected")

	if FileAccess.file_exists(str(saved.get("path", ""))):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(str(saved.get("path", ""))))

	# A pause the user set (menu) must survive stepping and a freeze cycle.
	await rt._game_time({"freeze": false})
	paused = false
	paused = true
	await rt._game_time({"step_frames": 1})
	_check(paused == true, "step preserves a user pause")
	await rt._game_time({"freeze": true})
	await rt._game_time({"freeze": false})
	_check(paused == true, "unfreeze restores a user pause")
	paused = false

	# Leave the tree running for the next test / CI process.
	paused = false
	print("--- %d checks, %d failures ---" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
