@tool
extends RefCounted
class_name MCPScriptDiagnostics
## Isolated GDScript validation.
##
## Runs `godot --headless --check-only --script <path>` in a separate process.
## A separate engine is deliberate: compiling an anonymous copy of a script
## inside the live editor shares its global class cache and can disturb
## hot-reload state. --check-only never executes the script.
##
## Shared by validate_script and by the write tools, so a bad edit comes back
## with its error in the same response instead of costing a second round trip.

static func check(path: String) -> Dictionary:
	var output: Array = []
	var arguments := PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--check-only", "--script", path,
	])
	var exit_code: int = OS.execute(OS.get_executable_path(), arguments, output, true)
	var transcript: String = "\n".join(output)
	var valid: bool = exit_code == 0 \
			and not transcript.contains("SCRIPT ERROR:") \
			and not transcript.contains("ERROR:")

	return {
		"valid": valid,
		"path": path,
		"exit_code": exit_code,
		"transcript": transcript.substr(0, 16000),
		"diagnostics": [] if valid else _parse(transcript, path),
	}

## Best-effort parse of Godot's check-only output into {file, line, severity,
## message}. Godot does not emit structured diagnostics, so the raw transcript
## is kept too; this is an aid, not a replacement for it.
static func _parse(transcript: String, fallback_path: String) -> Array:
	var diagnostics: Array = []
	var seen: Dictionary = {}
	var pattern := RegEx.create_from_string("(res://[^:\\n]+):(\\d+)")
	var lines := transcript.split("\n")
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line.is_empty():
			continue
		if not (line.contains("SCRIPT ERROR:") or line.contains("Parse Error") or line.begins_with("ERROR:")):
			continue
		if seen.has(line):
			continue
		seen[line] = true

		var file := fallback_path
		var line_number := 0
		var direct := pattern.search(line)
		if direct:
			file = direct.get_string(1)
			line_number = int(direct.get_string(2))
		else:
			# Godot prints the message first and the source location on the
			# next line ("at: GDScript::reload (res://x.gd:3)"). Pull it
			# forward so callers get a usable line number.
			for j in range(i + 1, mini(i + 3, lines.size())):
				var next := pattern.search(lines[j])
				if next:
					file = next.get_string(1)
					line_number = int(next.get_string(2))
					break

		diagnostics.append({
			"file": file,
			"line": line_number,
			"severity": "error",
			"message": line,
		})
	return diagnostics
