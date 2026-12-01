/**
 * Content-authoring tools (lazy `authoring` group).
 *
 * These are the surfaces the 0.6 brief identified as missing: themes/UI,
 * animation, tilemaps and particles. They are one tool per domain with an
 * `op` discriminator, so four schemas cover ~30 operations and the core
 * profile does not pay for them.
 */

import type { ToolDefinition } from '../types.js';

export const authoringTools: ToolDefinition[] = [
  {
    name: 'theme_edit',
    description: 'Create and edit a Theme resource and apply it to a Control. Ops: create, get, set_color, set_constant, set_font_size, set_stylebox_flat, set_font, apply. `class_name` is the themed type (empty = default), `name` is the item (e.g. "font_color"). `apply` assigns the theme to a Control in a .tscn and saves it. Writes to the open scene are undoable; edits to a closed scene report undoable=false.',
    inputSchema: {
      type: 'object',
      properties: {
        op: { type: 'string', enum: ['create', 'get', 'set_color', 'set_constant', 'set_font_size', 'set_stylebox_flat', 'set_font', 'apply'] },
        theme_path: { type: 'string', description: 'Theme .tres path (created if missing for create).' },
        class_name: { type: 'string', description: 'Themed type, e.g. "Button". Empty means the default type.' },
        name: { type: 'string', description: 'Theme item name, e.g. "font_color", "normal", "font_size".' },
        color: { type: 'string', description: 'Color for set_color: "#ff8800", "red", or {r,g,b,a}.' },
        value: { type: 'number', description: 'Integer value for set_constant / set_font_size.' },
        bg_color: { type: 'string', description: 'StyleBoxFlat background color.' },
        border_color: { type: 'string', description: 'StyleBoxFlat border color.' },
        border_width: { type: 'number', description: 'StyleBoxFlat border width on all sides (default 0).' },
        corner_radius: { type: 'number', description: 'StyleBoxFlat corner radius on all corners (default 0).' },
        font_path: { type: 'string', description: 'Font resource path for set_font.' },
        scene_path: { type: 'string', description: 'For apply: the .tscn containing the Control.' },
        node_path: { type: 'string', description: 'For apply: Control node path (default ".").' },
        overwrite: { type: 'boolean', description: 'Allow create to replace an existing theme.' },
      },
      required: ['op', 'theme_path'],
    },
  },
  {
    name: 'animation_edit',
    description: 'Create and edit animations on an AnimationPlayer in a scene. Ops: create_player, create, add_track, set, get, delete. Value tracks take keys [{time, value}]; method tracks take {time, args?} plus `method`. Also sets length, loop and autoplay. Changes save to the .tscn and join the editor undo stack when the scene is open.',
    inputSchema: {
      type: 'object',
      properties: {
        op: { type: 'string', enum: ['create_player', 'create', 'add_track', 'set', 'get', 'delete'] },
        scene_path: { type: 'string', description: 'Scene .tscn path.' },
        player_path: { type: 'string', description: 'AnimationPlayer node path (default ".").' },
        parent_path: { type: 'string', description: 'For create_player: parent node path (default ".").' },
        name: { type: 'string', description: 'For create_player: node name (default "AnimationPlayer").' },
        animation_name: { type: 'string', description: 'Animation clip name.' },
        length: { type: 'number', description: 'Clip length in seconds.' },
        loop: { type: 'boolean', description: 'Loop the clip (linear).' },
        autoplay: { type: 'boolean', description: 'For set: set/clear autoplay for this clip.' },
        overwrite: { type: 'boolean', description: 'Replace an existing clip on create.' },
        track_type: { type: 'string', enum: ['value', 'method'], description: 'Track kind for add_track.' },
        track_path: { type: 'string', description: 'Animated node/property path relative to the scene root, e.g. "Sprite2D:position" or "Sprite2D".' },
        method: { type: 'string', description: 'Method name for a method track.' },
        keys: {
          type: 'array',
          items: { type: 'object' },
          description: 'Keyframes: [{time: 0, value: {type:"Vector2",x:0,y:0}}] or for method tracks [{time: 0.5, args: []}].',
        },
      },
      required: ['op', 'scene_path'],
    },
  },
  {
    name: 'tilemap_edit',
    description: 'Read and edit TileMapLayer cells, and build a TileSet atlas from a texture. Ops: create_tileset, create_layer, set_tileset, set_cell, fill_rect, clear, get. Cells are stored as base64 in the .tscn, which is why this has to go through the engine rather than hand-editing the file.',
    inputSchema: {
      type: 'object',
      properties: {
        op: { type: 'string', enum: ['create_tileset', 'create_layer', 'set_tileset', 'set_cell', 'fill_rect', 'clear', 'get'] },
        scene_path: { type: 'string', description: 'Scene .tscn path.' },
        node_path: { type: 'string', description: 'TileMapLayer node path.' },
        tileset_path: { type: 'string', description: 'TileSet .tres path.' },
        texture_path: { type: 'string', description: 'For create_tileset: atlas texture (PNG etc).' },
        tile_size: { type: 'object', description: 'For create_tileset: {x,y} tile size in pixels (default 16x16).' },
        coords: { type: 'object', description: 'For set_cell: {x,y} cell coordinates.' },
        atlas_coords: { type: 'object', description: 'Atlas tile coordinates {x,y}.' },
        source_id: { type: 'number', description: 'TileSet source id (default 0).' },
        alternative: { type: 'number', description: 'Alternative tile id (default 0).' },
        from: { type: 'object', description: 'For fill_rect: {x,y} start cell.' },
        to: { type: 'object', description: 'For fill_rect: {x,y} end cell (inclusive).' },
        parent_path: { type: 'string', description: 'For create_layer: parent node path (default ".").' },
        name: { type: 'string', description: 'For create_layer: node name (default "TileMapLayer").' },
      },
      required: ['op'],
    },
  },
  {
    name: 'particles_edit',
    description: 'Create and tune GPUParticles2D/3D with presets (fire, smoke, sparkle, rain) or explicit properties. Ops: create, set, get, restart. `create` adds the node to a scene and saves it; `set` writes properties such as amount, lifetime, one_shot, emitting and process_material params.',
    inputSchema: {
      type: 'object',
      properties: {
        op: { type: 'string', enum: ['create', 'set', 'get', 'restart'] },
        scene_path: { type: 'string', description: 'Scene .tscn path.' },
        parent_path: { type: 'string', description: 'For create: parent node path (default ".").' },
        node_path: { type: 'string', description: 'Particles node path for set/get/restart.' },
        name: { type: 'string', description: 'For create: node name (default "Particles").' },
        node_type: { type: 'string', enum: ['GPUParticles2D', 'GPUParticles3D'], description: 'Particle node type (default GPUParticles2D).' },
        preset: { type: 'string', enum: ['fire', 'smoke', 'sparkle', 'rain'], description: 'Optional starting preset.' },
        texture_path: { type: 'string', description: 'Optional particle texture.' },
        quad_size: { type: 'number', description: 'For 3D quads: quad size in metres (default 0.5).' },
        properties: { type: 'object', description: 'For set: {amount: 64, lifetime: 2.0, ...}.' },
      },
      required: ['op', 'scene_path'],
    },
  },
];
