@tool
extends Node
class_name AnalysisTools
## Read-only project analysis: semantic scene diffs and change impact.
##
## These are the first slice of the "project model" that the visualizer has
## always had in the browser but the agent could not query. They are read-only
## and safe to expose in read-only mode.

const SceneToolContext = preload("res://addons/godot_mcp/utils/scene_tool_context.gd")

const TEXT_EXTENSIONS := [".gd", ".cs", ".tscn", ".tres", ".godot", ".cfg", ".gdshader", ".gdshaderinc"]
const MAX_SCAN_FILES := 5000
const MAX_SCAN_BYTES := 2 * 1024 * 1024
const SNAPSHOT_PROPERTIES := [
	"position", "rotation", "scale", "visible", "modulate", "self_modulate",
	"text", "size", "custom_minimum_size", "theme", "material", "mesh",
	"texture", "stream", "animation", "autoplay", "amount", "lifetime",
]
## Properties that are either identity/ownership bookkeeping or a source of
## huge, meaningless diffs. `script` is captured separately.
const SNAPSHOT_SKIP_PROPERTIES := {
	"script": true, "owner": true, "unique_name_in_owner": true,
	"editor_description": true, "resource_local_to_scene": true,
	"resource_name": true, "resource_path": true,
}
const SNAPSHOT_MAX_PROPERTIES := 250

var _context := SceneToolContext.new()

func set_editor_plugin(plugin: EditorPlugin) -> void:
	_context.set_owner_name("AnalysisTools")
	_context.set_editor_plugin(plugin)

func set_scene_tools_ref(scene_tools: Node) -> void:
	_context.set_scene_tools_ref(scene_tools)

func _gate(path: String) -> Dictionary:
	var gate := MCPPaths.confine(_context.ensure_res_path(path), false)
	return {&"ok": gate.ok, &"path": gate.path, &"error": gate.error}

# =============================================================================
# scene_diff
# =============================================================================
func scene_diff(args: Dictionary) -> Dictionary:
	var from_path := _context.ensure_res_path(str(args.get("from", "")))
	var to_path := _context.ensure_res_path(str(args.get("to", "")))
	var from_gate := _gate(from_path)
	if not from_gate.ok:
		return {&"ok": false, &"error": from_gate.error}
	var to_gate := _gate(to_path)
	if not to_gate.ok:
		return {&"ok": false, &"error": to_gate.error}
	from_path = from_gate.path
	to_path = to_gate.path
	if not FileAccess.file_exists(from_path):
		return {&"ok": false, &"error": "Scene not found: " + from_path}
	if not FileAccess.file_exists(to_path):
		return {&"ok": false, &"error": "Scene not found: " + to_path}

	var loaded_from := _context.load_scene(from_path)
	if loaded_from[0] == null:
		return loaded_from[1]
	var loaded_to := _context.load_scene(to_path)
	if loaded_to[0] == null:
		loaded_from[0].queue_free()
		return loaded_to[1]

	var from_map: Dictionary = {}
	var to_map: Dictionary = {}
	var include_all := str(args.get("mode", "key")).to_lower() == "all"
	_collect_nodes(loaded_from[0], loaded_from[0], from_map, include_all)
	_collect_nodes(loaded_to[0], loaded_to[0], to_map, include_all)
	loaded_from[0].queue_free()
	loaded_to[0].queue_free()

	var added: Array = []
	var removed: Array = []
	var changed: Array = []
	for path in to_map.keys():
		if not from_map.has(path):
			added.append({"path": path, "type": to_map[path].get("type", "")})
	for path in from_map.keys():
		if not to_map.has(path):
			removed.append({"path": path, "type": from_map[path].get("type", "")})
			continue
		var before: Dictionary = from_map[path]
		var after: Dictionary = to_map[path]
		var properties: Array = []
		var keys: Dictionary = {}
		for key in before.keys():
			keys[key] = true
		for key in after.keys():
			keys[key] = true
		for key in keys.keys():
			if key == "type":
				continue
			var a = before.get(key)
			var b = after.get(key)
			if _values_differ(a, b):
				properties.append({"property": key, "from": a, "to": b})
		if not properties.is_empty():
			changed.append({"path": path, "properties": properties.slice(0, 20), "property_count": properties.size()})

	added.sort_custom(func(a, b): return str(a.get("path", "")) < str(b.get("path", "")))
	removed.sort_custom(func(a, b): return str(a.get("path", "")) < str(b.get("path", "")))
	changed.sort_custom(func(a, b): return str(a.get("path", "")) < str(b.get("path", "")))

	return {
		&"ok": true,
		&"from": from_path,
		&"to": to_path,
		&"mode": "all" if include_all else "key",
		&"added": added,
		&"removed": removed,
		&"changed": changed,
		&"summary": {
			"added": added.size(),
			"removed": removed.size(),
			"changed": changed.size(),
		},
	}

func _collect_nodes(node: Node, root: Node, out: Dictionary, include_all: bool = false) -> void:
	var path := "." if node == root else str(root.get_path_to(node))
	var snapshot := _snapshot(node, include_all)
	# Child order is part of the scene's meaning: a reorder changes z-order and
	# UI draw order even when every property is identical.
	if node != root:
		snapshot["child_index"] = node.get_index()
	out[path] = snapshot
	for child in node.get_children():
		_collect_nodes(child, root, out, include_all)

func _snapshot(node: Node, include_all: bool = false) -> Dictionary:
	var data: Dictionary = {"type": node.get_class()}
	var groups := node.get_groups()
	if not groups.is_empty():
		var names: Array = []
		for group in groups:
			names.append(str(group))
		names.sort()
		data["groups"] = names
	var script := node.get_script()
	if script is Script and not script.resource_path.is_empty():
		data["script"] = script.resource_path

	if include_all:
		# Compare every stored property (bounded). This is the "did anything
		# change?" mode; the default key mode is the low-noise review mode.
		var stored := 0
		for prop in node.get_property_list():
			var prop_name := str(prop.get("name", ""))
			if SNAPSHOT_SKIP_PROPERTIES.has(prop_name):
				continue
			if int(prop.get("usage", 0)) & PROPERTY_USAGE_STORAGE == 0:
				continue
			data[prop_name] = _serialize_property(node.get(prop_name))
			stored += 1
			if stored >= SNAPSHOT_MAX_PROPERTIES:
				break
		return data

	var available: Dictionary = {}
	for prop in node.get_property_list():
		available[str(prop.get("name", ""))] = true
	for prop in SNAPSHOT_PROPERTIES:
		if available.has(prop):
			data[prop] = _serialize_property(node.get(prop))
	return data

func _serialize_property(value: Variant) -> Variant:
	if value is Resource:
		if value.resource_path.is_empty():
			# Inline resource (a material/shape/theme saved inside the scene):
			# a bare {class,path:""} would hide every change to it. Include its
			# stored properties, bounded.
			var inline := {"class": value.get_class(), "path": ""}
			var count := 0
			for prop in value.get_property_list():
				var prop_name := str(prop.get("name", ""))
				if SNAPSHOT_SKIP_PROPERTIES.has(prop_name):
					continue
				if int(prop.get("usage", 0)) & PROPERTY_USAGE_STORAGE == 0:
					continue
				inline[prop_name] = _context.serialize_value(value.get(prop_name))
				count += 1
				if count >= 32:
					break
			return inline
		return {"class": value.get_class(), "path": value.resource_path}
	if value is Object:
		return str(value)
	return _context.serialize_value(value)

func _values_differ(a, b) -> bool:
	if typeof(a) != typeof(b):
		return true
	if a is Dictionary or a is Array:
		return JSON.stringify(a) != JSON.stringify(b)
	return a != b

# =============================================================================
# impact_analysis
# =============================================================================
func impact_analysis(args: Dictionary) -> Dictionary:
	var needle := str(args.get("path", "")).strip_edges()
	var symbol := str(args.get("symbol", "")).strip_edges()
	if needle.is_empty() and symbol.is_empty():
		return {&"ok": false, &"error": "Pass 'path' (a res:// file) or 'symbol' (a name to find)."}

	var pattern: RegEx = null
	if not symbol.is_empty():
		var escaped := symbol.replace("\\", "\\\\").replace(".", "\\.").replace("*", "\\*") \
			.replace("+", "\\+").replace("?", "\\?").replace("(", "\\(").replace(")", "\\)") \
			.replace("[", "\\[").replace("]", "\\]").replace("{", "\\{").replace("}", "\\}") \
			.replace("^", "\\^").replace("$", "\\$").replace("|", "\\|")
		pattern = RegEx.create_from_string("\\b%s\\b" % escaped)

	var files: Array[String] = []
	var prefix := _context.ensure_res_path(str(args.get("path_prefix", "res://")))
	var prefix_gate := _gate(prefix)
	if not prefix_gate.ok:
		return {&"ok": false, &"error": prefix_gate.error}
	prefix = prefix_gate.path
	var max_files := clampi(int(args.get("max_files", 5000)), 1, 20000)
	_collect_text_files(prefix, files, 0, max_files)
	files.sort()

	var offset := maxi(0, int(args.get("offset", 0)))
	var limit := clampi(int(args.get("limit", 200)), 1, 500)
	var want := offset + limit + 1
	var collected: Array = []
	var scanned := 0
	var skipped_large := 0
	for file in files:
		if collected.size() >= want:
			break
		var handle := FileAccess.open(file, FileAccess.READ)
		if handle == null:
			continue
		if handle.get_length() > MAX_SCAN_BYTES:
			handle.close()
			skipped_large += 1
			continue
		var text := handle.get_as_text()
		handle.close()
		scanned += 1
		var line_number := 0
		for line in text.split("\n"):
			line_number += 1
			var matched := false
			if pattern != null:
				matched = pattern.search(line) != null
			else:
				matched = line.contains(needle)
			if not matched:
				continue
			collected.append({
				"file": file,
				"line": line_number,
				"kind": _kind_for(file),
				"text": line.strip_edges().substr(0, 240),
			})
			if collected.size() >= want:
				break

	var hits: Array = collected.slice(offset, offset + limit)
	var file_hits: Dictionary = {}
	for hit in hits:
		var hit_file := str(hit.get("file", ""))
		file_hits[hit_file] = int(file_hits.get(hit_file, 0)) + 1

	var grouped: Array = []
	for file in file_hits.keys():
		grouped.append({"file": file, "hits": file_hits[file], "kind": _kind_for(file)})
	grouped.sort_custom(func(a, b): return int(a.get("hits", 0)) > int(b.get("hits", 0)))

	var has_more := collected.size() > offset + limit
	var scan_truncated := files.size() >= max_files
	return {
		&"ok": true,
		&"query": needle if not needle.is_empty() else symbol,
		&"kind": "path" if not needle.is_empty() else "symbol",
		&"path_prefix": prefix,
		&"offset": offset,
		&"limit": limit,
		&"returned": hits.size(),
		&"has_more": has_more,
		&"next_offset": offset + hits.size() if has_more else null,
		&"total_hits": offset + collected.size(),
		&"scanned_files": scanned,
		&"skipped_large_files": skipped_large,
		&"scan_truncated": scan_truncated,
		&"files": grouped,
		&"hits": hits,
		&"truncated": has_more or scan_truncated,
	}

func _kind_for(path: String) -> String:
	match path.get_extension():
		"tscn", "scn":
			return "scene"
		"gd", "cs":
			return "script"
		"tres", "res":
			return "resource"
		"godot", "cfg":
			return "project"
		"gdshader", "gdshaderinc":
			return "shader"
		_:
			return "file"

func _collect_text_files(path: String, out: Array[String], depth: int, max_files: int = MAX_SCAN_FILES) -> void:
	if depth > 20:
		return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := path.path_join(name)
		if dir.current_is_dir():
			# Do not report the MCP addon itself as an impact of a game change.
			if full != "res://addons/godot_mcp":
				_collect_text_files(full, out, depth + 1, max_files)
		elif TEXT_EXTENSIONS.has("." + name.get_extension()):
			out.append(full)
			if out.size() >= max_files:
				dir.list_dir_end()
				return
		name = dir.get_next()
	dir.list_dir_end()
