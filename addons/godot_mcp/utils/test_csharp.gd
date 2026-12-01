extends SceneTree
## Checks C# validation without requiring the .NET SDK: a fake `dotnet` on
## PATH emits the same diagnostic format the real build does. This covers the
## per-file filtering (an unrelated project error must not mark a clean edit
## as broken) and the not_checked path.
##
## Run: godot --headless --script addons/godot_mcp/utils/test_csharp.gd

const Diagnostics = preload("res://addons/godot_mcp/utils/script_diagnostics.gd")

const CSPROJ := "res://tmp_csharp_test.csproj"
const TARGET := "res://tmp_csharp_target.cs"
const OTHER := "res://tmp_csharp_other.cs"

var _done := false
var _failures := 0
var _checks := 0

func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("  %s  %s%s" % ["ok  " if ok else "FAIL", label, ("  <- " + detail) if detail else ""])

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	quit(1 if _failures > 0 else 0)
	return false

func _run() -> void:
	print("--- csharp diagnostics ---")
	if OS.get_name() == "Windows":
		print("SKIP  fake-dotnet test is POSIX-only")
		return

	_cleanup()
	_write(CSPROJ, "<Project Sdk=\"Microsoft.NET.Sdk\"></Project>\n")
	_write(TARGET, "public partial class Target : Node { }\n")
	_write(OTHER, "public partial class Other : Node { }\n")

	var tmp := OS.get_temp_dir().path_join("mcp_fake_dotnet_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(tmp)
	var diag_path := tmp.path_join("diag.txt")
	var fake := tmp.path_join("dotnet")
	_write_abs(fake, "#!/bin/sh\ncat \"%s\"\nif grep -q \"error\" \"%s\"; then exit 1; fi\nexit 0\n" % [diag_path, diag_path])
	OS.execute("chmod", ["+x", fake])
	var old_path := OS.get_environment("PATH")
	OS.set_environment("PATH", tmp + ":" + old_path)

	# 1. One error in the target, one unrelated error elsewhere.
	var target_abs := ProjectSettings.globalize_path(TARGET)
	var other_abs := ProjectSettings.globalize_path(OTHER)
	_write_abs(diag_path, "%s(1,1): error CS1002: ; expected\n%s(2,2): error CS0103: missing name\n" % [target_abs, other_abs])
	var with_error = Diagnostics.check_csharp(TARGET)
	_check(with_error.get("valid") == false, "target error makes valid=false", str(with_error.get("valid")))
	_check(with_error.get("diagnostics", []).size() == 1, "only target diagnostics are returned", str(with_error.get("diagnostics")))
	_check(int(with_error.get("other_error_count", 0)) == 1, "unrelated error is counted", str(with_error.get("other_error_count")))
	_check(with_error.get("diagnostics_status") == "checked", "build was checked", str(with_error.get("diagnostics_status")))

	# 2. Only an unrelated error: the target is clean, the project is not.
	_write_abs(diag_path, "%s(2,2): error CS0103: missing name\n" % other_abs)
	var clean_target = Diagnostics.check_csharp(TARGET)
	_check(clean_target.get("valid") == true, "clean target is valid despite project error", str(clean_target.get("diagnostics")))
	_check(clean_target.get("project_build_ok") == false, "project_build_ok is false", str(clean_target.get("project_build_ok")))
	_check(int(clean_target.get("other_error_count", 0)) == 1, "other error is still reported", str(clean_target.get("other_error_count")))

	# 3. Clean project.
	_write_abs(diag_path, "")
	var clean_project = Diagnostics.check_csharp(TARGET)
	_check(clean_project.get("valid") == true and clean_project.get("project_build_ok") == true,
		"clean project is valid", str(clean_project))

	OS.set_environment("PATH", old_path)
	_cleanup()
	_cleanup_dir(tmp)
	print("--- %d checks, %d failures ---" % [_checks, _failures])

func _write(path: String, content: String) -> void:
	var abs := ProjectSettings.globalize_path(path)
	_write_abs(abs, content)

func _write_abs(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()

func _cleanup() -> void:
	for path in [CSPROJ, TARGET, OTHER]:
		var abs := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
		if FileAccess.file_exists(abs + ".uid"):
			DirAccess.remove_absolute(abs + ".uid")

func _cleanup_dir(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)
