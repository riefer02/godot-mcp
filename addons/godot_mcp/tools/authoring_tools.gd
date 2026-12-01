@tool
extends Node
class_name AuthoringTools
## Content-authoring tools: themes/UI, animation, tilemaps and particles.
##
## These are deliberately in a lazy group (`authoring`), not the core surface:
## a scene/script fix rarely needs them, and their schemas are large. Every
## mutation goes through SceneToolContext.save_scene, so an edit to the open
## scene is still one editor undo step.

const SceneToolContext = preload("res://addons/godot_mcp/utils/scene_tool_context.gd")

var _context := SceneToolContext.new()

func set_editor_plugin(plugin: EditorPlugin) -> void:
	_context.set_owner_name("AuthoringTools")
	_context.set_editor_plugin(plugin)

func set_scene_tools_ref(scene_tools: Node) -> void:
	_context.set_scene_tools_ref(scene_tools)

func _load_scene(scene_path: String) -> Array:
	return _context.load_scene(scene_path)

func _save_scene(root: Node, scene_path: String) -> Dictionary:
	return _context.save_scene(root, scene_path)

func _find_node(root: Node, node_path: String) -> Node:
	return _context.find_node(root, node_path)

func _ensure_res_path(path: String) -> String:
	return _context.ensure_res_path(path)

func _parse_value(value: Variant) -> Variant:
	return _context.parse_value(value)

func _serialize_value(value: Variant) -> Variant:
	return _context.serialize_value(value)

func _ensure_ext(path: String, ext: String) -> String:
	if path.get_extension().is_empty():
		return path + "." + ext
	return path

## Confine an agent-supplied resource path to the project. SceneToolContext
## gates scene paths, but theme/tileset/texture paths are written here with
## ResourceSaver and must be gated at this layer.
func _gate(path: String, allow_user_dir: bool = false) -> Dictionary:
	var gate := MCPPaths.confine(_ensure_res_path(path), allow_user_dir)
	return {&"ok": gate.ok, &"path": gate.path, &"error": gate.error}

func _to_vec2i(value: Variant) -> Vector2i:
	if value is Vector2i:
		return value
	if value is Vector2:
		return Vector2i(value)
	if value is Dictionary:
		return Vector2i(int(value.get("x", 0)), int(value.get("y", 0)))
	if value is Array and value.size() >= 2:
		return Vector2i(int(value[0]), int(value[1]))
	return Vector2i.ZERO

func _to_color(value: Variant, fallback: Color = Color.WHITE) -> Color:
	if value is Color:
		return value
	if value is String:
		var text: String = value
		if text.begins_with("#") or text.is_valid_html_color():
			return Color.html(text)
		return Color.from_string(text, fallback)
	if value is Dictionary:
		return Color(
			float(value.get("r", fallback.r)),
			float(value.get("g", fallback.g)),
			float(value.get("b", fallback.b)),
			float(value.get("a", fallback.a))
		)
	if value is Array and value.size() >= 3:
		return Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]) if value.size() >= 4 else fallback.a)
	return fallback

# =============================================================================
# theme_edit
# =============================================================================
func theme_edit(args: Dictionary) -> Dictionary:
	var op := str(args.get("op", "")).to_lower()
	var path := _ensure_ext(_ensure_res_path(str(args.get("theme_path", ""))), "tres")
	if path.strip_edges().is_empty() or path == "res://.tres":
		return {&"ok": false, &"error": "Missing 'theme_path'"}
	var path_gate := _gate(path, false)
	if not path_gate.ok:
		return {&"ok": false, &"error": path_gate.error}
	path = path_gate.path

	match op:
		"create":
			if FileAccess.file_exists(path) and not bool(args.get("overwrite", false)):
				return {&"ok": false, &"error": "Theme already exists (pass overwrite=true): " + path}
			var theme := Theme.new()
			var save_error := ResourceSaver.save(theme, path)
			if save_error != OK:
				return {&"ok": false, &"error": "Failed to save theme: " + error_string(save_error)}
			_context.refresh_filesystem()
			return {&"ok": true, &"path": path, &"message": "Theme created"}
		"get":
			var theme := load(path) as Theme
			if theme == null:
				return {&"ok": false, &"error": "Not a Theme resource: " + path}
			var types: Array = []
			for type_name in theme.get_type_list():
				types.append({
					"type": type_name,
					"colors": theme.get_color_list(type_name),
					"constants": theme.get_constant_list(type_name),
					"font_sizes": theme.get_font_size_list(type_name),
					"fonts": theme.get_font_list(type_name),
					"styleboxes": theme.get_stylebox_list(type_name),
				})
			return {&"ok": true, &"path": path, &"types": types}
		"apply":
			return _theme_apply(args, path)

	var theme := load(path) as Theme
	if theme == null:
		return {&"ok": false, &"error": "Theme not found (create it first): " + path}
	var type_name := str(args.get("class_name", ""))
	var item_name := str(args.get("name", ""))
	if item_name.is_empty():
		return {&"ok": false, &"error": "Missing 'name' (the theme item to set)"}

	match op:
		"set_color":
			theme.set_color(item_name, type_name, _to_color(args.get("color", "#ffffff")))
		"set_constant":
			theme.set_constant(item_name, type_name, int(args.get("value", 0)))
		"set_font_size":
			theme.set_font_size(item_name, type_name, int(args.get("value", 16)))
		"set_stylebox_flat":
			var box := StyleBoxFlat.new()
			box.bg_color = _to_color(args.get("bg_color", "#333333"))
			box.border_color = _to_color(args.get("border_color", "#ffffff"))
			box.set_border_width_all(int(args.get("border_width", 0)))
			box.set_corner_radius_all(int(args.get("corner_radius", 0)))
			theme.set_stylebox(item_name, type_name, box)
		"set_font":
			var font_path := _ensure_res_path(str(args.get("font_path", "")))
			var font_gate := _gate(font_path, false)
			if not font_gate.ok:
				return {&"ok": false, &"error": font_gate.error}
			font_path = font_gate.path
			if font_path.is_empty() or not FileAccess.file_exists(font_path):
				return {&"ok": false, &"error": "font_path does not exist: " + font_path}
			var font := load(font_path)
			if not (font is Font):
				return {&"ok": false, &"error": "Not a Font resource: " + font_path}
			theme.set_font(item_name, type_name, font)
		_:
			return {&"ok": false, &"error": "Unknown theme op '%s'. Use create, get, apply, set_color, set_constant, set_font_size, set_stylebox_flat, set_font." % op}

	var save_error := ResourceSaver.save(theme, path)
	if save_error != OK:
		return {&"ok": false, &"error": "Failed to save theme: " + error_string(save_error)}
	_context.refresh_filesystem()
	return {&"ok": true, &"path": path, &"op": op, &"message": "Theme updated"}

func _theme_apply(args: Dictionary, theme_path: String) -> Dictionary:
	var scene_path := _ensure_res_path(str(args.get("scene_path", "")))
	var node_path := str(args.get("node_path", "."))
	var scene_gate := _gate(scene_path, false)
	if not scene_gate.ok:
		return {&"ok": false, &"error": scene_gate.error}
	scene_path = scene_gate.path
	var theme_gate := _gate(theme_path, false)
	if not theme_gate.ok:
		return {&"ok": false, &"error": theme_gate.error}
	theme_path = theme_gate.path
	if scene_path.is_empty() or not FileAccess.file_exists(scene_path):
		return {&"ok": false, &"error": "Scene not found: " + scene_path}
	var theme := load(theme_path) as Theme
	if theme == null:
		return {&"ok": false, &"error": "Theme not found: " + theme_path}
	var loaded := _load_scene(scene_path)
	if loaded[0] == null:
		return loaded[1]
	var target := _find_node(loaded[0], node_path)
	if target == null:
		loaded[0].queue_free()
		return {&"ok": false, &"error": "Node not found: " + node_path}
	if not (target is Control):
		loaded[0].queue_free()
		return {&"ok": false, &"error": "apply requires a Control node; '%s' is %s" % [node_path, target.get_class()]}
	target.theme = theme
	var save_error := _save_scene(loaded[0], scene_path)
	if not save_error.is_empty():
		return save_error
	return {&"ok": true, &"scene_path": scene_path, &"node_path": node_path, &"theme_path": theme_path}

# =============================================================================
# animation_edit
# =============================================================================
func animation_edit(args: Dictionary) -> Dictionary:
	var op := str(args.get("op", "")).to_lower()
	var scene_path := _ensure_res_path(str(args.get("scene_path", "")))
	var scene_gate := _gate(scene_path, false)
	if not scene_gate.ok:
		return {&"ok": false, &"error": scene_gate.error}
	scene_path = scene_gate.path
	if scene_path.is_empty() or not FileAccess.file_exists(scene_path):
		return {&"ok": false, &"error": "Scene not found: " + scene_path}

	if op == "create_player":
		return _animation_create_player(args, scene_path)

	var loaded := _load_scene(scene_path)
	if loaded[0] == null:
		return loaded[1]
	var root: Node = loaded[0]
	var player_path := str(args.get("player_path", "."))
	var player := _find_node(root, player_path)
	if not (player is AnimationPlayer):
		root.queue_free()
		return {&"ok": false, &"error": "Node '%s' is not an AnimationPlayer" % player_path}

	if op == "get":
		var animations: Array = []
		for library_name in player.get_animation_library_list():
			var library: AnimationLibrary = player.get_animation_library(library_name)
			for animation_name in library.get_animation_list():
				var anim: Animation = library.get_animation(animation_name)
				var tracks: Array = []
				for i in anim.get_track_count():
					tracks.append({
						"index": i,
						"type": anim.track_get_type(i),
						"path": str(anim.track_get_path(i)),
						"keys": anim.track_get_key_count(i),
					})
				animations.append({
					"library": library_name,
					"name": animation_name,
					"length": anim.length,
					"loop": anim.loop_mode,
					"tracks": tracks,
				})
		var result := {
			&"ok": true,
			&"scene_path": scene_path,
			&"player_path": player_path,
			&"autoplay": player.autoplay,
			&"animations": animations,
		}
		root.queue_free()
		return result

	var library: AnimationLibrary = player.get_animation_library("") if player.has_animation_library("") else null
	if library == null:
		library = AnimationLibrary.new()
		player.add_animation_library("", library)

	if op == "create":
		var name := str(args.get("animation_name", "")).strip_edges()
		if name.is_empty():
			root.queue_free()
			return {&"ok": false, &"error": "Missing 'animation_name'"}
		if library.has_animation(name) and not bool(args.get("overwrite", false)):
			root.queue_free()
			return {&"ok": false, &"error": "Animation already exists (pass overwrite=true): " + name}
		var anim := Animation.new()
		anim.length = maxf(0.01, float(args.get("length", 1.0)))
		anim.loop_mode = Animation.LOOP_LINEAR if bool(args.get("loop", false)) else Animation.LOOP_NONE
		library.add_animation(name, anim)
		var save_error := _save_scene(root, scene_path)
		if not save_error.is_empty():
			return save_error
		return {&"ok": true, &"scene_path": scene_path, &"animation": name}
	elif op == "delete":
		var name := str(args.get("animation_name", "")).strip_edges()
		if not library.has_animation(name):
			root.queue_free()
			return {&"ok": false, &"error": "Animation not found: " + name}
		if str(player.get("autoplay")) == name:
			player.set("autoplay", "")
		library.remove_animation(name)
		var save_error := _save_scene(root, scene_path)
		if not save_error.is_empty():
			return save_error
		return {&"ok": true, &"deleted": name}
	elif op == "set":
		var name := str(args.get("animation_name", "")).strip_edges()
		var anim: Animation = library.get_animation(name)
		if anim == null:
			root.queue_free()
			return {&"ok": false, &"error": "Animation not found: " + name}
		if args.has("length"):
			anim.length = maxf(0.01, float(args.get("length")))
		if args.has("loop"):
			anim.loop_mode = Animation.LOOP_LINEAR if bool(args.get("loop")) else Animation.LOOP_NONE
		if args.has("autoplay"):
			player.set("autoplay", name if bool(args.get("autoplay")) else "")
		var save_error := _save_scene(root, scene_path)
		if not save_error.is_empty():
			return save_error
		return {&"ok": true, &"scene_path": scene_path, &"animation": name, &"autoplay": player.autoplay}
	elif op == "add_track":
		return _animation_add_track(args, root, scene_path, library)
	else:
		root.queue_free()
		return {&"ok": false, &"error": "Unknown animation op '%s'. Use create_player, create, add_track, set, get, delete." % op}

func _animation_create_player(args: Dictionary, scene_path: String) -> Dictionary:
	var loaded := _load_scene(scene_path)
	if loaded[0] == null:
		return loaded[1]
	var root: Node = loaded[0]
	var parent_path := str(args.get("parent_path", "."))
	var parent := _find_node(root, parent_path)
	if parent == null:
		root.queue_free()
		return {&"ok": false, &"error": "Parent not found: " + parent_path}
	var name := str(args.get("name", "AnimationPlayer"))
	if parent.has_node(NodePath(name)):
		root.queue_free()
		return {&"ok": false, &"error": "A node named '%s' already exists under %s" % [name, parent_path]}
	var player := AnimationPlayer.new()
	player.name = name
	parent.add_child(player)
	player.owner = root
	var save_error := _save_scene(root, scene_path)
	if not save_error.is_empty():
		return save_error
	return {&"ok": true, &"scene_path": scene_path, &"player_path": _node_path(root, player)}

func _animation_add_track(args: Dictionary, root: Node, scene_path: String, library: AnimationLibrary) -> Dictionary:
	var name := str(args.get("animation_name", "")).strip_edges()
	var anim: Animation = library.get_animation(name)
	if anim == null:
		root.queue_free()
		return {&"ok": false, &"error": "Animation not found: " + name}
	var track_type := str(args.get("track_type", "value")).to_lower()
	var track_path := str(args.get("track_path", ""))
	if track_path.is_empty():
		root.queue_free()
		return {&"ok": false, &"error": "Missing 'track_path' (relative to the scene root, e.g. 'Sprite2D')"}
	var index := -1
	var keys = args.get("keys", [])
	if typeof(keys) != TYPE_ARRAY or keys.is_empty():
		root.queue_free()
		return {&"ok": false, &"error": "Missing 'keys' — pass [{time: 0, value: ...}]"}
	match track_type:
		"value":
			index = anim.add_track(Animation.TYPE_VALUE)
			anim.track_set_path(index, NodePath(track_path))
			for key in keys:
				if typeof(key) != TYPE_DICTIONARY:
					continue
				anim.track_insert_key(index, float(key.get("time", 0.0)), _parse_value(key.get("value")))
		"method":
			var method := str(args.get("method", ""))
			if method.is_empty():
				root.queue_free()
				return {&"ok": false, &"error": "method track requires 'method'"}
			index = anim.add_track(Animation.TYPE_METHOD)
			anim.track_set_path(index, NodePath(track_path))
			for key in keys:
				if typeof(key) != TYPE_DICTIONARY:
					continue
				var method_args: Array = []
				var raw_args = key.get("args", [])
				if typeof(raw_args) == TYPE_ARRAY:
					for arg in raw_args:
						method_args.append(_parse_value(arg))
				anim.track_insert_key(index, float(key.get("time", 0.0)), {"method": method, "args": method_args})
		_:
			root.queue_free()
			return {&"ok": false, &"error": "track_type must be value or method"}
	var save_error := _save_scene(root, scene_path)
	if not save_error.is_empty():
		return save_error
	return {&"ok": true, &"scene_path": scene_path, &"animation": name, &"track_index": index, &"keys": keys.size()}

func _node_path(root: Node, node: Node) -> String:
	var path := root.get_path_to(node)
	return "." if path.is_empty() else str(path)

# =============================================================================
# tilemap_edit
# =============================================================================
func tilemap_edit(args: Dictionary) -> Dictionary:
	var op := str(args.get("op", "")).to_lower()
	if op == "create_tileset":
		return _tilemap_create_tileset(args)

	var scene_path := _ensure_res_path(str(args.get("scene_path", "")))
	var scene_gate := _gate(scene_path, false)
	if not scene_gate.ok:
		return {&"ok": false, &"error": scene_gate.error}
	scene_path = scene_gate.path
	if scene_path.is_empty() or not FileAccess.file_exists(scene_path):
		return {&"ok": false, &"error": "Scene not found: " + scene_path}
	var loaded := _load_scene(scene_path)
	if loaded[0] == null:
		return loaded[1]
	var root: Node = loaded[0]

	if op == "create_layer":
		var parent_path := str(args.get("parent_path", "."))
		var parent := _find_node(root, parent_path)
		if parent == null:
			root.queue_free()
			return {&"ok": false, &"error": "Parent not found: " + parent_path}
		var name := str(args.get("name", "TileMapLayer"))
		if parent.has_node(NodePath(name)):
			root.queue_free()
			return {&"ok": false, &"error": "A node named '%s' already exists" % name}
		var layer := TileMapLayer.new()
		layer.name = name
		parent.add_child(layer)
		layer.owner = root
		var tileset_path := str(args.get("tileset_path", ""))
		if not tileset_path.is_empty():
			var tileset := load(_ensure_res_path(tileset_path)) as TileSet
			if tileset == null:
				root.queue_free()
				return {&"ok": false, &"error": "Not a TileSet: " + tileset_path}
			layer.tile_set = tileset
		var save_error := _save_scene(root, scene_path)
		if not save_error.is_empty():
			return save_error
		return {&"ok": true, &"scene_path": scene_path, &"node_path": _node_path(root, layer)}

	var node_path := str(args.get("node_path", ""))
	var layer := _find_node(root, node_path)
	if not (layer is TileMapLayer):
		root.queue_free()
		return {&"ok": false, &"error": "Node '%s' is not a TileMapLayer" % node_path}

	match op:
		"set_tileset":
			var tileset_path := _ensure_res_path(str(args.get("tileset_path", "")))
			var tileset_gate := _gate(tileset_path, false)
			if not tileset_gate.ok:
				root.queue_free()
				return {&"ok": false, &"error": tileset_gate.error}
			var tileset := load(tileset_gate.path) as TileSet
			if tileset == null:
				root.queue_free()
				return {&"ok": false, &"error": "Not a TileSet: " + str(args.get("tileset_path", ""))}
			layer.tile_set = tileset
		"set_cell":
			var coords := _to_vec2i(args.get("coords", {}))
			var source_id := int(args.get("source_id", 0))
			var atlas := _to_vec2i(args.get("atlas_coords", {}))
			var alternative := int(args.get("alternative", 0))
			layer.set_cell(coords, source_id, atlas, alternative)
		"fill_rect":
			var from := _to_vec2i(args.get("from", {}))
			var to := _to_vec2i(args.get("to", {}))
			var source_id := int(args.get("source_id", 0))
			var atlas := _to_vec2i(args.get("atlas_coords", {}))
			for x in range(mini(from.x, to.x), maxi(from.x, to.x) + 1):
				for y in range(mini(from.y, to.y), maxi(from.y, to.y) + 1):
					layer.set_cell(Vector2i(x, y), source_id, atlas, 0)
		"clear":
			layer.clear()
		"get":
			var cells: Array = []
			for coords in layer.get_used_cells():
				cells.append({
					"coords": {"x": coords.x, "y": coords.y},
					"source_id": layer.get_cell_source_id(coords),
					"atlas_coords": {"x": layer.get_cell_atlas_coords(coords).x, "y": layer.get_cell_atlas_coords(coords).y},
					"alternative": layer.get_cell_alternative_tile(coords),
				})
			var result := {
				&"ok": true,
				&"scene_path": scene_path,
				&"node_path": node_path,
				&"tile_set": layer.tile_set.resource_path if layer.tile_set else "",
				&"cell_count": cells.size(),
				&"cells": cells,
			}
			root.queue_free()
			return result
		_:
			root.queue_free()
			return {&"ok": false, &"error": "Unknown tilemap op '%s'. Use create_tileset, create_layer, set_tileset, set_cell, fill_rect, clear, get." % op}

	var save_error := _save_scene(root, scene_path)
	if not save_error.is_empty():
		return save_error
	return {&"ok": true, &"scene_path": scene_path, &"node_path": node_path, &"op": op}

func _tilemap_create_tileset(args: Dictionary) -> Dictionary:
	var path := _ensure_ext(_ensure_res_path(str(args.get("tileset_path", ""))), "tres")
	if path.strip_edges().is_empty() or path == "res://.tres":
		return {&"ok": false, &"error": "Missing 'tileset_path'"}
	var path_gate := _gate(path, false)
	if not path_gate.ok:
		return {&"ok": false, &"error": path_gate.error}
	path = path_gate.path
	var texture_path := _ensure_res_path(str(args.get("texture_path", "")))
	var texture_gate := _gate(texture_path, false)
	if not texture_gate.ok:
		return {&"ok": false, &"error": texture_gate.error}
	texture_path = texture_gate.path
	var texture := load(texture_path) as Texture2D
	if texture == null:
		return {&"ok": false, &"error": "Texture not found or not a Texture2D: " + texture_path}
	var tile_size := _to_vec2i(args.get("tile_size", {"x": 16, "y": 16}))
	if tile_size.x <= 0 or tile_size.y <= 0:
		return {&"ok": false, &"error": "tile_size must be positive"}
	var tileset := TileSet.new()
	tileset.tile_size = tile_size
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = tile_size
	var coords_list = args.get("coords", [])
	if typeof(coords_list) != TYPE_ARRAY or coords_list.is_empty():
		var columns := maxi(1, texture.get_width() / tile_size.x)
		var rows := maxi(1, texture.get_height() / tile_size.y)
		for x in columns:
			for y in rows:
				source.create_tile(Vector2i(x, y))
	else:
		for coords in coords_list:
			source.create_tile(_to_vec2i(coords))
	tileset.add_source(source)
	var save_error := ResourceSaver.save(tileset, path)
	if save_error != OK:
		return {&"ok": false, &"error": "Failed to save TileSet: " + error_string(save_error)}
	_context.refresh_filesystem()
	return {&"ok": true, &"path": path, &"tile_size": {"x": tile_size.x, "y": tile_size.y}, &"tiles": source.get_tiles_count()}

# =============================================================================
# particles_edit
# =============================================================================
func particles_edit(args: Dictionary) -> Dictionary:
	var op := str(args.get("op", "")).to_lower()
	if op == "create":
		return _particles_create(args)
	var scene_path := _ensure_res_path(str(args.get("scene_path", "")))
	var scene_gate := _gate(scene_path, false)
	if not scene_gate.ok:
		return {&"ok": false, &"error": scene_gate.error}
	scene_path = scene_gate.path
	if scene_path.is_empty() or not FileAccess.file_exists(scene_path):
		return {&"ok": false, &"error": "Scene not found: " + scene_path}
	var loaded := _load_scene(scene_path)
	if loaded[0] == null:
		return loaded[1]
	var root: Node = loaded[0]
	var node_path := str(args.get("node_path", ""))
	var node := _find_node(root, node_path)
	if not (node is GPUParticles2D or node is GPUParticles3D):
		root.queue_free()
		return {&"ok": false, &"error": "Node '%s' is not a GPUParticles2D/3D" % node_path}
	var applied: Array = []
	var ignored: Array = []
	if op == "get":
		var result := {
			&"ok": true,
			&"scene_path": scene_path,
			&"node_path": node_path,
			&"class": node.get_class(),
			&"amount": node.get("amount"),
			&"lifetime": node.get("lifetime"),
			&"one_shot": node.get("one_shot"),
			&"emitting": node.get("emitting"),
		}
		var process_material = node.get("process_material")
		if process_material is ParticleProcessMaterial:
			result["process_material"] = _serialize_value({
				"direction": process_material.direction,
				"spread": process_material.spread,
				"gravity": process_material.gravity,
				"initial_velocity_min": process_material.initial_velocity_min,
				"initial_velocity_max": process_material.initial_velocity_max,
			})
		root.queue_free()
		return result
	elif op == "set":
		var properties = args.get("properties", {})
		if typeof(properties) != TYPE_DICTIONARY:
			root.queue_free()
			return {&"ok": false, &"error": "'properties' must be an object"}
		var available: Dictionary = {}
		for prop in node.get_property_list():
			available[str(prop.get("name", ""))] = true
		for key in properties:
			if not available.has(str(key)):
				ignored.append(str(key))
				continue
			node.set(str(key), _parse_value(properties[key]))
			applied.append(str(key))
	elif op == "restart":
		node.call("restart")
	else:
		root.queue_free()
		return {&"ok": false, &"error": "Unknown particles op '%s'. Use create, set, get, restart." % op}
	var save_error := _save_scene(root, scene_path)
	if not save_error.is_empty():
		return save_error
	return {&"ok": true, &"scene_path": scene_path, &"node_path": node_path, &"op": op,
		&"applied": applied, &"ignored": ignored}

func _particles_create(args: Dictionary) -> Dictionary:
	var scene_path := _ensure_res_path(str(args.get("scene_path", "")))
	var scene_gate := _gate(scene_path, false)
	if not scene_gate.ok:
		return {&"ok": false, &"error": scene_gate.error}
	scene_path = scene_gate.path
	if scene_path.is_empty() or not FileAccess.file_exists(scene_path):
		return {&"ok": false, &"error": "Scene not found: " + scene_path}
	var loaded := _load_scene(scene_path)
	if loaded[0] == null:
		return loaded[1]
	var root: Node = loaded[0]
	var parent_path := str(args.get("parent_path", "."))
	var parent := _find_node(root, parent_path)
	if parent == null:
		root.queue_free()
		return {&"ok": false, &"error": "Parent not found: " + parent_path}
	var node_type := str(args.get("node_type", "GPUParticles2D"))
	if node_type != "GPUParticles2D" and node_type != "GPUParticles3D":
		root.queue_free()
		return {&"ok": false, &"error": "node_type must be GPUParticles2D or GPUParticles3D"}
	var name := str(args.get("name", "Particles"))
	if parent.has_node(NodePath(name)):
		root.queue_free()
		return {&"ok": false, &"error": "A node named '%s' already exists" % name}
	var node: Node = ClassDB.instantiate(node_type)
	node.name = name
	parent.add_child(node)
	node.owner = root
	_apply_particle_preset(node, str(args.get("preset", "")))
	if args.has("texture_path"):
		var texture_path := _ensure_res_path(str(args.get("texture_path")))
		var texture_gate := _gate(texture_path, false)
		if not texture_gate.ok:
			root.queue_free()
			return {&"ok": false, &"error": texture_gate.error}
		var texture := load(texture_gate.path) as Texture2D
		if texture != null:
			if node is GPUParticles2D:
				node.texture = texture
			else:
				var material := StandardMaterial3D.new()
				material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.albedo_texture = texture
				var mesh := QuadMesh.new()
				mesh.size = Vector2(float(args.get("quad_size", 0.5)), float(args.get("quad_size", 0.5)))
				mesh.material = material
				node.set("draw_pass_1", mesh)
	var save_error := _save_scene(root, scene_path)
	if not save_error.is_empty():
		return save_error
	return {&"ok": true, &"scene_path": scene_path, &"node_path": _node_path(root, node), &"preset": str(args.get("preset", ""))}

func _apply_particle_preset(node: Node, preset: String) -> void:
	var material := ParticleProcessMaterial.new()
	node.set("amount", 32)
	node.set("lifetime", 1.0)
	match preset.to_lower():
		"fire":
			material.direction = Vector3(0, 1, 0)
			material.spread = 25.0
			material.initial_velocity_min = 1.0
			material.initial_velocity_max = 2.5
			material.gravity = Vector3(0, 2, 0)
			material.scale_min = 0.5
			material.scale_max = 1.5
			material.color = Color(1.0, 0.55, 0.15)
			node.set("lifetime", 0.8)
		"smoke":
			material.direction = Vector3(0, 1, 0)
			material.spread = 20.0
			material.initial_velocity_min = 0.3
			material.initial_velocity_max = 0.8
			material.gravity = Vector3(0, 0.4, 0)
			material.scale_min = 1.0
			material.scale_max = 2.0
			material.color = Color(0.35, 0.35, 0.35, 0.6)
			node.set("lifetime", 2.5)
		"sparkle":
			material.direction = Vector3(0, 1, 0)
			material.spread = 180.0
			material.initial_velocity_min = 0.5
			material.initial_velocity_max = 2.0
			material.gravity = Vector3(0, -1, 0)
			material.scale_min = 0.1
			material.scale_max = 0.4
			material.color = Color(1.0, 0.95, 0.5)
			node.set("lifetime", 1.2)
		"rain":
			material.direction = Vector3(0, -1, 0)
			material.spread = 5.0
			material.initial_velocity_min = 6.0
			material.initial_velocity_max = 8.0
			material.gravity = Vector3(0, -9.8, 0)
			material.scale_min = 0.05
			material.scale_max = 0.1
			material.color = Color(0.6, 0.8, 1.0, 0.7)
			node.set("amount", 128)
			node.set("lifetime", 2.0)
		_:
			pass
	node.set("process_material", material)
	if node is GPUParticles3D:
		var mesh := QuadMesh.new()
		mesh.size = Vector2(0.2, 0.2)
		var mat := StandardMaterial3D.new()
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = material.color
		mesh.material = mat
		node.set("draw_pass_1", mesh)
