extends SceneTree
## Round-trips the authoring tools against a real scene: theme apply, animation
## tracks, TileMapLayer cells, and a particles preset.
##
## Run: godot --headless --script addons/godot_mcp/utils/test_authoring.gd

const SceneToolsScript = preload("res://addons/godot_mcp/tools/scene_tools.gd")
const AuthoringScript = preload("res://addons/godot_mcp/tools/authoring_tools.gd")

const SCENE_PATH := "res://.tmp_authoring_scene.tscn"
const THEME_PATH := "res://.tmp_authoring_theme.tres"
const TILESET_PATH := "res://.tmp_authoring_tiles.tres"
const TEXTURE_PATH := "res://.tmp_authoring_gradient.tres"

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
	print("--- authoring ---")
	_cleanup()
	_make_fixture()

	var scene_tools = SceneToolsScript.new()
	scene_tools.name = "SceneTools"
	get_root().add_child(scene_tools)
	var authoring = AuthoringScript.new()
	authoring.name = "AuthoringTools"
	get_root().add_child(authoring)
	authoring.set_scene_tools_ref(scene_tools)

	_test_theme(authoring)
	_test_animation(authoring)
	_test_tilemap(authoring)
	_test_particles(authoring)

	_cleanup()
	print("--- %d checks, %d failures ---" % [_checks, _failures])

func _make_fixture() -> void:
	var root := Node2D.new()
	root.name = "Root"
	var hud := Control.new()
	hud.name = "HUD"
	root.add_child(hud)
	hud.owner = root
	var sprite := Sprite2D.new()
	sprite.name = "Sprite2D"
	root.add_child(sprite)
	sprite.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, SCENE_PATH)
	root.free()

func _test_theme(authoring) -> void:
	var created = authoring.theme_edit({"op": "create", "theme_path": THEME_PATH})
	_check(created.get("ok", false), "theme create", str(created.get("error", "")))

	var color = authoring.theme_edit({
		"op": "set_color", "theme_path": THEME_PATH,
		"class_name": "Label", "name": "font_color", "color": "#ff8800",
	})
	_check(color.get("ok", false), "theme set_color", str(color.get("error", "")))

	var box = authoring.theme_edit({
		"op": "set_stylebox_flat", "theme_path": THEME_PATH,
		"class_name": "Button", "name": "normal",
		"bg_color": "#223344", "corner_radius": 4, "border_width": 1,
	})
	_check(box.get("ok", false), "theme set_stylebox_flat", str(box.get("error", "")))

	var applied = authoring.theme_edit({
		"op": "apply", "theme_path": THEME_PATH,
		"scene_path": SCENE_PATH, "node_path": "HUD",
	})
	_check(applied.get("ok", false), "theme apply to Control", str(applied.get("error", "")))

	var scene := load(SCENE_PATH) as PackedScene
	var root := scene.instantiate()
	var hud := root.get_node_or_null("HUD")
	_check(hud != null and hud.theme != null, "applied theme is saved in the scene")
	if hud and hud.theme:
		_check(hud.theme.resource_path == THEME_PATH, "applied theme points at the .tres", hud.theme.resource_path)
	root.free()

	var got = authoring.theme_edit({"op": "get", "theme_path": THEME_PATH})
	var types: Array = got.get("types", [])
	var found_label := false
	for entry in types:
		if entry.get("type", "") == "Label":
			found_label = entry.get("colors", []).has("font_color")
	_check(got.get("ok", false) and found_label, "theme get lists the Label color", str(got))

func _test_animation(authoring) -> void:
	var player = authoring.animation_edit({
		"op": "create_player", "scene_path": SCENE_PATH,
		"parent_path": ".", "name": "Anim",
	})
	_check(player.get("ok", false), "animation create_player", str(player.get("error", "")))

	var created = authoring.animation_edit({
		"op": "create", "scene_path": SCENE_PATH, "player_path": "Anim",
		"animation_name": "bob", "length": 1.0, "loop": true,
	})
	_check(created.get("ok", false), "animation create", str(created.get("error", "")))

	var track = authoring.animation_edit({
		"op": "add_track", "scene_path": SCENE_PATH, "player_path": "Anim",
		"animation_name": "bob", "track_type": "value", "track_path": "Sprite2D:position",
		"keys": [
			{"time": 0.0, "value": {"type": "Vector2", "x": 0, "y": 0}},
			{"time": 1.0, "value": {"type": "Vector2", "x": 0, "y": 16}},
		],
	})
	_check(track.get("ok", false), "animation add value track", str(track.get("error", "")))

	var autoplay = authoring.animation_edit({
		"op": "set", "scene_path": SCENE_PATH, "player_path": "Anim",
		"animation_name": "bob", "autoplay": true,
	})
	_check(autoplay.get("ok", false) and autoplay.get("autoplay") == "bob", "animation autoplay", str(autoplay))

	var got = authoring.animation_edit({"op": "get", "scene_path": SCENE_PATH, "player_path": "Anim"})
	var clips: Array = got.get("animations", [])
	var bob: Dictionary = {}
	for clip in clips:
		if clip.get("name", "") == "bob":
			bob = clip
	_check(not bob.is_empty(), "animation get lists the clip", str(got))
	_check(bob.get("length", 0.0) == 1.0, "animation length persisted", str(bob.get("length")))
	_check(bob.get("tracks", []).size() == 1, "animation has one track", str(bob.get("tracks")))
	_check(bob.get("tracks", [{}])[0].get("keys", 0) == 2, "animation track has two keys", str(bob.get("tracks")))

func _test_tilemap(authoring) -> void:
	var texture := GradientTexture2D.new()
	texture.width = 32
	texture.height = 32
	var tex_error := ResourceSaver.save(texture, TEXTURE_PATH)
	_check(tex_error == OK, "fixture texture saved", str(tex_error))

	var tileset = authoring.tilemap_edit({
		"op": "create_tileset", "tileset_path": TILESET_PATH,
		"texture_path": TEXTURE_PATH, "tile_size": {"x": 16, "y": 16},
	})
	_check(tileset.get("ok", false) and tileset.get("tiles", 0) == 4,
		"tilemap create_tileset makes 4 tiles", str(tileset))

	var layer = authoring.tilemap_edit({
		"op": "create_layer", "scene_path": SCENE_PATH,
		"parent_path": ".", "name": "Ground", "tileset_path": TILESET_PATH,
	})
	_check(layer.get("ok", false), "tilemap create_layer", str(layer.get("error", "")))
	var layer_path := str(layer.get("node_path", "Ground"))

	var cell = authoring.tilemap_edit({
		"op": "set_cell", "scene_path": SCENE_PATH, "node_path": layer_path,
		"coords": {"x": 0, "y": 0}, "source_id": 0, "atlas_coords": {"x": 0, "y": 0},
	})
	_check(cell.get("ok", false), "tilemap set_cell", str(cell.get("error", "")))

	var filled = authoring.tilemap_edit({
		"op": "fill_rect", "scene_path": SCENE_PATH, "node_path": layer_path,
		"from": {"x": 0, "y": 0}, "to": {"x": 1, "y": 1},
		"source_id": 0, "atlas_coords": {"x": 1, "y": 1},
	})
	_check(filled.get("ok", false), "tilemap fill_rect", str(filled.get("error", "")))

	var got = authoring.tilemap_edit({
		"op": "get", "scene_path": SCENE_PATH, "node_path": layer_path,
	})
	_check(got.get("ok", false) and got.get("cell_count", 0) == 4,
		"tilemap get returns 4 cells", str(got.get("cell_count")))

func _test_particles(authoring) -> void:
	var created = authoring.particles_edit({
		"op": "create", "scene_path": SCENE_PATH, "parent_path": ".",
		"name": "Fire", "node_type": "GPUParticles2D", "preset": "fire",
	})
	_check(created.get("ok", false), "particles create", str(created.get("error", "")))
	var node_path := str(created.get("node_path", "Fire"))

	var set_result = authoring.particles_edit({
		"op": "set", "scene_path": SCENE_PATH, "node_path": node_path,
		"properties": {"amount": 64, "lifetime": 1.5},
	})
	_check(set_result.get("ok", false), "particles set", str(set_result.get("error", "")))

	var got = authoring.particles_edit({
		"op": "get", "scene_path": SCENE_PATH, "node_path": node_path,
	})
	_check(got.get("ok", false) and int(got.get("amount", 0)) == 64,
		"particles amount persisted", str(got.get("amount")))
	_check(got.get("class", "") == "GPUParticles2D", "particles class", str(got.get("class")))

func _cleanup() -> void:
	for path in [SCENE_PATH, THEME_PATH, TILESET_PATH, TEXTURE_PATH]:
		var abs := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
		var uid := abs + ".uid"
		if FileAccess.file_exists(uid):
			DirAccess.remove_absolute(uid)
