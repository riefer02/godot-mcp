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

## Validate a C# file through the project's real build. A C# file is only
## executable after `dotnet build`, so text-level checks are not enough.
## Returns not_checked (not a failure) when dotnet or a .csproj is missing —
## the agent needs to know it could not verify, not that the code is clean.
static func check_csharp(path: String) -> Dictionary:
	var project_dir := ProjectSettings.globalize_path("res://")
	var project_file := ""
	var dir := DirAccess.open(project_dir)
	if dir:
		for file in dir.get_files():
			if file.ends_with(".csproj"):
				project_file = project_dir.path_join(file)
				break
	if project_file.is_empty():
		return {
			"valid": true,
			"path": path,
			"diagnostics": [],
			"diagnostics_status": "not_checked",
			"reason": "No .csproj in the project root; nothing to build.",
		}

	var output: Array = []
	var arguments := PackedStringArray(["build", project_file, "--nologo", "-v:q"])
	var exit_code: int = OS.execute("dotnet", arguments, output, true, false)
	var transcript: String = "\n".join(output)

	# OS.execute reports a missing executable as 127 on POSIX and -1 in some
	# builds. Treat both, and the tell-tale message, as "could not check".
	if exit_code == 127 or exit_code == -1 or transcript.contains("No such file or directory"):
		return {
			"valid": true,
			"path": path,
			"diagnostics": [],
			"diagnostics_status": "not_checked",
			"reason": "dotnet was not found on PATH; install the .NET SDK to build C# projects.",
			"transcript": transcript.substr(0, 8000),
		}

	var diagnostics := _parse_csharp(transcript)
	var target_abs := _abs_path(path)
	var file_diagnostics: Array = []
	var other_diagnostics: Array = []
	var other_errors := 0
	for entry in diagnostics:
		if _abs_path(str(entry.get("file", ""))) == target_abs:
			file_diagnostics.append(entry)
		else:
			other_diagnostics.append(entry)
			if entry.get("severity", "") == "error":
				other_errors += 1

	var file_has_error := false
	for entry in file_diagnostics:
		if entry.get("severity", "") == "error":
			file_has_error = true
			break

	return {
		# `valid` answers "did this file compile?", not "did the whole project
		# build?" — an unrelated pre-existing error must not mark a clean edit
		# as broken. `project_build_ok` and `other_error_count` carry the rest.
		"valid": not file_has_error,
		"path": path,
		"exit_code": exit_code,
		"project_build_ok": exit_code == 0,
		"diagnostics": file_diagnostics,
		"other_error_count": other_errors,
		"other_diagnostics": other_diagnostics.slice(0, 10),
		"diagnostics_status": "checked",
		"transcript": transcript.substr(0, 16000),
	}

static func _abs_path(path: String) -> String:
	if path.is_empty():
		return path
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path).simplify_path()
	if path.begins_with("/") or (path.length() >= 2 and path[1] == ":"):
		return path.simplify_path()
	return ProjectSettings.globalize_path("res://").path_join(path).simplify_path()

static func _parse_csharp(transcript: String) -> Array:
	var diagnostics: Array = []
	var pattern := RegEx.create_from_string("^(.+?)\\((\\d+),(\\d+)\\):\\s+(error|warning)\\s+(CS\\d+):\\s*(.+)$")
	for raw_line in transcript.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty():
			continue
		var match := pattern.search(line)
		if not match:
			continue
		var file_path := match.get_string(1)
		if file_path.begins_with(ProjectSettings.globalize_path("res://")):
			file_path = ProjectSettings.localize_path(file_path)
		diagnostics.append({
			"file": file_path,
			"line": int(match.get_string(2)),
			"column": int(match.get_string(3)),
			"severity": match.get_string(4),
			"code": match.get_string(5),
			"message": match.get_string(6),
		})
	return diagnostics
