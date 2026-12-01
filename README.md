# Godot MCP

**Give your AI assistant hands in the Godot editor — and evidence it can check.**

Build games faster with Claude, Cursor, Codex, or any MCP-compatible AI. The agent reads, writes, and manipulates your scenes, scripts, nodes, and project settings — then proves the change with numbers, deterministic playtests, and undoable edits.

> Godot 4.x · 98 tools · Undoable scene edits · Deterministic playtests · Headless mode · MIT license

---

## Quick Start

### 0. Install Node.js (one-time setup)

Download and run the installer from **[nodejs.org](https://nodejs.org/en/download)** (LTS version). It's a standard installer — no terminal needed.

### 1. Install the Godot plugin

Inside the Godot editor, click the **AssetLib** tab at the top → search **"mcp"** → find **"Godot AI Assistant tools MCP"** → Install.

Then go to **Project → Project Settings → Plugins** and enable the **Godot MCP** plugin.

### 2. Connect your AI client

**One click:** in Godot, open **Project → Tools → MCP: Connect an AI client…**, pick your client, then restart it. The plugin writes the entry for you and keeps a `.godot-mcp.bak` backup of any existing config. New entries default to the `core` tool profile (16 everyday tools, ~5k tokens) instead of all 97.

Prefer to edit the file yourself? The snippets are below.

**Claude Desktop** — Settings → Developer → Edit Config → open the config file and paste:

Mac / Linux:
```json
{
  "mcpServers": {
    "godot": {
      "command": "npx",
      "args": ["-y", "godot-mcp-server"]
    }
  }
}
```

Windows:
```json
{
  "mcpServers": {
    "godot": {
      "command": "cmd",
      "args": ["/c", "npx", "-y", "godot-mcp-server"]
    }
  }
}
```

**Cursor** — Settings → MCP → Add Server:

Mac / Linux:
```json
{
  "mcpServers": {
    "godot": {
      "command": "npx",
      "args": ["-y", "godot-mcp-server"]
    }
  }
}
```

Windows:
```json
{
  "mcpServers": {
    "godot": {
      "command": "cmd",
      "args": ["/c", "npx", "-y", "godot-mcp-server"]
    }
  }
}
```

**Claude Code** — run in terminal:
```bash
claude mcp add godot -- npx -y godot-mcp-server
```

Works with any MCP-compatible client (Cline, Windsurf, etc.)

### 3. Restart your AI client

Close and reopen Claude Desktop / Cursor / your client so it picks up the new config.

### 4. Restart your Godot project

Hit **Restart Project** in the Godot editor. Check the **top-right corner** — you should see **MCP Connected** in green. You're ready to go.

---

## What Can It Do?

### Tool Registry

98 tools across eight groups. New one-click installs start with the 16-tool core profile; see [Tool profiles and code mode](#tool-profiles-and-code-mode).

| Group | Tools | Examples |
|-------|------:|---------|
| **Files + scripts** | 10 | Read/search, create and edit scripts with diagnostics-on-write, rename, delete |
| **Scene** | 38 | Create scenes, add/remove/move nodes, properties, signals, spatial placement, **undo/redo** |
| **Editor** | 7 | Viewport capture, lighting, navigation baking, collision-room layout |
| **Project** | 15 | Settings, input map, collision layers, autoloads, ClassDB, console/errors |
| **Runtime** | 20 | Run/stop, screenshots, input sequences, probes, assertions, **deterministic clock**, saved scenarios |
| **Assets** | 2 | SVG asset generation, project visualizer |
| **Authoring** | 4 | Theme/UI, animation tracks, TileMap layers, particle presets |
| **Analysis** | 2 | Semantic scene diff, change-impact search |

For the exact current tool list and input schemas, see [docs/tool-catalog.md](./docs/tool-catalog.md).

### Interactive Visualizer

Run `map_project` and get a browser-based explorer at `localhost:6510`:
- Force-directed graph of all scripts and their relationships
- Click any script to see variables, functions, signals, and connections
- Edit code directly in the visualizer — changes sync to Godot in real time
- Scene view with node property editing
- Find usages before refactoring
<img width="1710" height="1107" alt="image" src="https://github.com/user-attachments/assets/a9faf163-8b8b-43da-93ec-c7a651e8ac60" />

### Limitations

AI cannot create 100% of a game by itself — it struggles with complex UI layouts, compositing scenes, and some node property manipulation. It's still in active development, so feedback is very welcome!

---

## Working with it: ask for numbers, not pixels

If you're driving this with an agent, the most useful habit is **measuring
before looking**. A screenshot cannot show whether collision worked, whether
the frame rate held, or whether two UI panels overlap — and a full-resolution
frame is expensive in context.

| Instead of a screenshot, use | To answer |
|---|---|
| `probe_ui` | Where every on-screen Control is, exactly, and which ones overlap |
| `probe_camera` | Whether a Node3D is actually in shot, and how far away it is |
| `assert_runtime` | "Did pressing jump actually move the player?" as a pass/fail with evidence |
| `get_runtime_log` / `get_errors` | What actually happened, in words |

These return small JSON, work for agents that can't see images, and give exact
values rather than a picture you'd have to squint at.

`take_screenshot` is still the right call for art, colour, composition, and
animation. It always saves to disk and returns the path; add `return: "image"`
to also get the frame inline as a real image the model can see. Frames are
downscaled to 1568px on the long edge (where vision models clamp anyway) and
oversized PNGs are refused with their path instead of being inlined.

## Undo, not vibes

Every scene edit made by the tools goes through the editor's own undo stack when the edited scene is open. The result reports `undoable: true`; `undo`, `redo` and `get_undo_history` are tools, so the agent can check whether Ctrl+Z will work before promising a change is reversible.

File operations — `create_script`, `edit_script`, `delete_file`, `rename_file` — register in the editor's **global** history. `undo` and `redo` take `scope: "auto" | "scene" | "global"`; `get_undo_history` reports both stacks separately.

Edits to a scene that is *not* open report `undoable: false` for the scene stack (there is no per-scene history), but the file write itself is still recoverable from the global history. The plugin never pretends a change is reversible when it is not.

## Deterministic playtests

`wait` is a real-time sleep: it races the game. For anything that must reproduce, use frame time:

```text
game_time({freeze: true})
input_sequence({steps: [
  {at_frame: 0, action: "jump", pressed: true},
  {at_frame: 6, action: "jump", pressed: false},
  {at_frame: 6, action: "move_right", pressed: true}
], settle_frames: 24})
runtime_state({group: "mcp_watch"})
assert_runtime({checks: [{kind: "property_equals", node_path: "Player", property: "is_on_floor", value: true}]})
```

- `game_time` freezes, steps N frames (or milliseconds), or steps until a condition holds.
- `input_sequence` applies a timeline on exact frames; same-frame steps are a valid combo.
- `runtime_state` returns sorted JSON — path, class, position, velocity, and any `_mcp_state()` dict.
- `scenario` saves that timeline + checks under `res://.godot_mcp/scenarios/` and replays it. A passing scenario is a CI regression test; commit the JSON.

Add nodes you care about to the `mcp_watch` group to include them in every state digest.

## Content authoring

A lazy `authoring` group adds the four surfaces an agent needs to build, not just wire, a game:

- **`theme_edit`** — create a Theme, set colors/constants/font sizes/styleboxes, and apply it to a Control. Covers `Button`/`Label`/`Panel` theming without hand-writing `.tres`.
- **`animation_edit`** — create an AnimationPlayer and clips, add value or method tracks with keyframes, set length/loop/autoplay. Keyed on exact times.
- **`tilemap_edit`** — create a TileSet atlas from a texture, add a TileMapLayer, set/fill/clear cells, and read them back. Cells are base64 in the `.tscn`, so this has to go through the engine.
- **`particles_edit`** — create GPUParticles2D/3D with `fire`, `smoke`, `sparkle` or `rain` presets, then tune properties.

Activate it with `activate_group({name: "authoring"})` or `GODOT_MCP_GROUPS=authoring`. Every scene edit still goes through the undo path.

## Impact analysis

Two read-only tools answer the questions that usually cost a screenshot and a guess:

- **`scene_diff({from, to})`** — compares two scenes by node path and property, ignoring resource-id renumbering. Use it to review an agent's change or to resolve a branch before merging.
- **`impact_analysis({path|symbol})`** — returns every script, scene, resource and project setting that references a path or symbol, grouped by file with `file:line` context. Use it before renaming or moving anything.

Both are in the `analysis` group and are safe in `GODOT_MCP_READ_ONLY=1`.

## Tool profiles and code mode

Every tool definition costs context on every turn, so the surface is filterable:

| Setting | Effect |
|---|---|
| `GODOT_MCP_PROFILE=core` | Advertise 16 everyday tools (~5k tokens) |
| `GODOT_MCP_PROFILE=full` | Advertise all 97 non-hidden tools (~22k tokens, default) |
| `GODOT_MCP_GROUPS=scene,runtime` | Add whole groups to the current profile |
| `GODOT_MCP_READ_ONLY=1` | Hide and refuse every mutating tool |

Three meta-tools make a small surface workable without reconnecting:

- `discover_tools({query})` searches the full registry, including tools that are not currently advertised.
- `activate_group({name})` adds a group to `tools/list` and emits `tools/list_changed` for clients that support it.
- `call_tools({calls: [...]})` runs up to 20 tool calls in one round trip. This is the batching part of "code mode" — one model turn instead of twenty — without shipping a JavaScript sandbox.

See [docs/code-mode.md](./docs/code-mode.md) for the rationale and when to use each.

## Headless mode

If no editor is connected, the server can start one itself: give it a project with `--project /path/to/game` (or set `GODOT_MCP_PROJECT`), and it spawns `godot --headless --editor --path …` and connects to that. File, scene, node, script and project tools work; screenshots and UI probes degrade with clear errors.

```json
{
  "mcpServers": {
    "godot": {
      "command": "npx",
      "args": ["-y", "godot-mcp-server", "--project", "/absolute/path/to/game"]
    }
  }
}
```

Set `GODOT_BIN` if `godot` is not on `PATH`, or `GODOT_MCP_AUTO_HEADLESS=0` to keep the server from spawning anything. When a desktop editor connects, the headless process is stopped automatically.

## Before you run the game

`rescan_filesystem` blocks until Godot has finished importing, so **one call is
enough** — it returns `synchronized: true` when your new files are visible to
`run_scene`. It used to return immediately and tell you to retry, which is why
agents used to hammer it dozens of times per session.

---

## Architecture

```
┌─────────────┐    MCP (stdio)   ┌──────────────┐   WebSocket   ┌──────────────┐
│  AI Client  │◄────────────────►│  MCP Server  │◄─────────────►│ Godot Editor │
│  (Claude,   │                  │  (Node.js)   │   port 6505   │  (Plugin)    │
│   Cursor)   │                  │              │               │              │
└─────────────┘                  │  Visualizer  │               │  MCP tools   │
                                 │  HTTP :6510  │               │  handlers    │
                                 └──────┬───────┘               └──────────────┘
                                        │
                                 ┌──────▼───────┐
                                 │   Browser    │
                                 │  Visualizer  │
                                 └──────────────┘
```

---

## Current Limitations

- **Local only** — binds loopback, no remote connections
- **One editor per port** — many MCP clients can share it through the primary/proxy bridge, but two editors on one project need separate ports
- **Scene undo is per open scene** — edits to a scene that is not open report `undoable: false`; the file operation itself is still in the global history (`scope: "global"`)
- **Save before an agent edits** — scene tools read the saved `.tscn` and reload the open scene; save the scene in the editor first so unsaved changes are not replaced
- **Headless has no eyes** — screenshots and UI probes need a display; everything numeric still works
- **AI is still limited in Godot knowledge** — it cannot create a whole game unaided, but it can debug, write scripts, and verify what it changed

---

## Security

The server listens on three local ports (6505 editor bridge, 6506 proxy API,
6510 visualizer). Any of them can drive the editor, so each is restricted:

| Surface | Protection |
|---------|------------|
| Editor bridge (6505) | Rejects handshakes carrying an `Origin` header. Browsers always send one; Godot's `WebSocketPeer` never does — so a web page cannot drive your editor. No addon update needed. |
| Proxy API (6506) | Requires `Authorization: Bearer <token>`. `/health` stays open so other instances can discover the primary. |
| Visualizer (6510) | Per-session token in the page URL, re-checked on the WebSocket upgrade. Page loads are restricted to loopback origins. |

The token comes from `GODOT_MCP_TOKEN` if set, otherwise a `0600` file at
`~/.godot-mcp/auth-token` created on first run. All instances share it, so
multi-client setups work unchanged. If neither a token nor a writable home
directory is available the server **refuses to start** rather than run open.

Set your own token in CI or containers:

```bash
export GODOT_MCP_TOKEN="$(openssl rand -hex 32)"
```

Agent-supplied file paths are confined to `res://` (and `user://` where it
makes sense); `..` traversal and absolute paths outside the project are
rejected across every tool that takes a path. Symlinks are resolved segment by
segment, so a link inside the project that points outside it is rejected; the
allowed roots are resolved too, so a project reached through a symlink still
works.

Screenshots (`take_editor_viewport_screenshot`) accept `res://`, `user://`, and
relative paths by default. Absolute paths require an explicit
`allow_absolute_output: true`, because the tool creates the output directory as
well as writing the file.

`runtime_eval` executes arbitrary GDScript in the running game and requires an
explicit `confirm: true`, as does `delete_file`.
Trailing expressions execute once. Results nested beyond 32 levels or exceeding 4,096 visited values return a
`Truncated` marker rather than overflowing the script stack; released objects
serialize as null. Use separate, bounded probes for destructive code and avoid
hot-reloading scripts while an eval coroutine is suspended. Arbitrary eval can
still block or crash the game; these tools are not a code sandbox.

`validate_script` checks the saved source through a separate headless Godot
`--check-only` process. It does not compile an anonymous copy into the live
editor's global class cache. A parser failure or child-process crash produces
`valid: false` and retains the output/exit code.

## Tests

```bash
cd mcp-server
npm test              # server-side: auth, result shaping, annotations, tool surface, parity
npm run check:parity  # TS registry vs Godot handler table vs guides
npm run check:tokens  # core/full context budgets (fails CI if they grow)
npm run verify        # build + parity + token budget + tests
```

The GDScript checks run headlessly. `project.godot` in the repo root exists
solely to give them a project to run in — it is not a game:

```bash
godot --headless --import

# plain MainLoop — no editor
godot --headless --script addons/godot_mcp/utils/test_parse.gd        # every addon script parses
godot --headless --script addons/godot_mcp/utils/test_paths.gd        # confine() rules
godot --headless --script addons/godot_mcp/utils/test_tool_paths.gd   # tools actually gate
godot --headless --script addons/godot_mcp/utils/test_client_config.gd # one-click client config writer
godot --headless --script addons/godot_mcp/utils/test_authoring.gd    # theme/animation/tilemap/particles round trip
godot --headless --script addons/godot_mcp/utils/test_analysis.gd     # scene diff and impact search
godot --headless --script addons/godot_mcp/utils/test_csharp.gd       # C# diagnostics with a fake dotnet
godot --headless --script addons/godot_mcp/runtime/test_probes.gd     # probes and assertions
godot --headless --script addons/godot_mcp/runtime/test_eval.gd       # eval lifetime/result contracts
godot --headless --script addons/godot_mcp/runtime/test_scenarios.gd  # clock, input timeline, scenarios

# loads the plugin for real, in an editor
GODOT_MCP_SELFTEST=1 godot --headless --editor --quit-after 2500
```

All of the above run in CI on every push.

### Why the editor check exists

The `--script` checks run as a plain `MainLoop` and never load the
`EditorPlugin`. That misses everything only the editor provides:
`EditorPlugin` wiring, `EditorInterface` / `EditorFileSystem`, and `@tool`
coroutines awaiting `process_frame`.

A duplicate `var _gate` in `scene_tools.gd` passed every headless check and
only broke when the editor compiled the plugin — which would have shipped a
non-loading addon. The editor self-test is what catches that class of problem.

### Two traps that have bitten this repo

**`load()` does not tell you a script failed to parse.** It returns a non-null
`GDScript` for an unparseable file, so a check written as
`if load(path) == null` reports success on a file that does not compile. Use
`script.reload()` (returns `ERR_PARSE_ERROR`) or `can_instantiate()`.

**Exit codes.** `godot --headless` reports failure only through its exit code,
and two things silently swallow it — returning `true` from `_process` before
`quit(code)` applies, and a bare `quit()` which resets the code to `0`. One of
the check scripts also had a stale copy of its failure counter that made it
structurally incapable of failing. If you add a check, confirm it exits
non-zero by deliberately breaking an assertion.

A long comment header in `project.godot` has been observed to stop the editor
enabling plugins, which silently disables the editor self-test. Keep that file
minimal.


---

## Development

To build from source instead of using npm:

```bash
cd mcp-server
npm install
npm run build
```

Then point your AI client at `mcp-server/dist/index.js` instead of using `npx`.
If you add or rename tools, update both the TypeScript tool definitions and the Godot plugin handlers, then rerun `npm run build` and restart the MCP client so the refreshed tool list is advertised.

### Installing a local build

```bash
./scripts/install-addon.sh /path/to/your/godot/project
```

It copies the addon over the existing one, keeps `cache/`, backs up under
`~/.godot_mcp_backups/`, and moves any legacy `addons/godot_mcp.bak-*`
directories out of `addons/`. Close the Godot editor first; the script refuses
to replace a running project's addon unless you pass `--force`.

**Never keep a backup at `addons/godot_mcp.bak-*`.** Godot treats every
`addons/*/plugin.cfg` as an installable plugin, so the backup appears as
another "Godot MCP" entry in Project Settings → Plugins.

---

## Release notes

Narrative write-ups of each release live in [`release-notes/`](./release-notes/) (starting with [v0.5.0](./release-notes/v0.5.0.md)). For the full change history, see [`CHANGELOG.md`](./CHANGELOG.md).

---

## License

MIT

---

**[npm package](https://www.npmjs.com/package/godot-mcp-server)** · **[Report Issues](https://github.com/tomyud1/godot-mcp/issues)**
