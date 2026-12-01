# Implementation brief — godot-mcp hardening & parity

> **How to use this file:** paste everything below the line into the agent session that will do the work (or point it at this file). It is self-contained: it states the repo, the invariants, the tasks, and the acceptance tests. Do the tasks in order. Do not start new content-authoring tools until P0 is green.
>
> **Status (v0.7.0):** P0.1–P0.4 and P1.1–P1.4 are implemented and tested. P1.3 shipped theme/UI, animation, tilemap and particles; shaders, audio and export are still open. P2.1 shipped `scene_diff` + `impact_analysis` only. Treat the remaining P2 items as the next brief.

---

## Context

Repository: `tomyud1/godot-mcp` (npm `godot-mcp-server` v0.5.0).

Architecture:
- `mcp-server/` — TypeScript MCP server (stdio), Node 20+, `@modelcontextprotocol/sdk`, `ws`.
- `addons/godot_mcp/` — Godot 4.x editor plugin (`@tool`), WebSocket client, `tool_executor.gd`, per-domain tool modules under `addons/godot_mcp/tools/`.
- `addons/godot_mcp/runtime/` — `MCPRuntime` autoload used by runtime tools.
- Ports: 6505 editor bridge, 6506 primary HTTP, 6510 visualizer.
- `docs/tool-catalog.md` is generated. Never hand-edit it.

Non-negotiable invariants (CI enforces some of these):
1. Every TS tool definition has a matching GDScript handler, or is listed in `RUNTIME_ONLY_TOOLS` in the parity script. Run `npm run check:parity` after touching either side.
2. Regenerate the catalog and rebuild: `cd mcp-server && npm run build` (it runs `tsc`, the visualizer build, and the catalog generator). Commit `dist/` only if the repo already tracks it — check `git status` first.
3. Add or update a test for every behaviour change. `npm test` (vitest) is the server-side gate.
4. Run all of these before declaring done:
   ```bash
   cd mcp-server && npm run verify        # build + parity + vitest
   cd .. && godot --headless --import
   godot --headless --script addons/godot_mcp/utils/test_parse.gd
   godot --headless --script addons/godot_mcp/utils/test_paths.gd
   godot --headless --script addons/godot_mcp/utils/test_tool_paths.gd
   godot --headless --script addons/godot_mcp/runtime/test_probes.gd
   godot --headless --script addons/godot_mcp/runtime/test_eval.gd
   GODOT_MCP_SELFTEST=1 godot --headless --editor --quit-after 2500
   ```
5. Never edit a `.tscn` as text when a tool exists for it. Never bypass `confine()` for agent-supplied paths. Never add a write path without tool annotations.
6. Keep the server able to start with no token only by refusing to start. Do not weaken the auth model.
7. Do not add telemetry. Do not add a cloud dependency. Keep it localhost-only.

Repo conventions:
- Tool names `snake_case`, verb-first (`get_*`, `set_*`, `create_*`, `delete_*`).
- Descriptions are long and explicit because they are the model's only instruction. Match that style.
- Godot errors are returned as `{error: "..."}`; add a `code` + `hint` only when it changes what the agent does next.
- Prefer one tool that does a tree of work over N round trips (see `add_node.children`).

---

## P0.1 — Undo/redo for editor mutations

**Goal:** any change made to the currently open scene is one undoable editor action.

Implementation:
- In `addons/godot_mcp/` obtain the plugin's `EditorUndoRedoManager` via `EditorPlugin.get_undo_redo()`.
- Wrap each mutating handler that targets the active edited scene:
  ```gdscript
  var ur := plugin.get_undo_redo()
  ur.create_action("MCP: %s %s" % [tool_name, target_path])
  ur.add_do_method(...)
  ur.add_undo_method(...)
  ur.commit_action()
  ```
- Mutations to a scene that is **not** the active edited scene stay file-level; return `undoable: false` and a `hint` telling the agent to open it.
- Add tools:
  - `undo` (no args) → `{undone: bool, action: string}`
  - `redo` (no args) → `{redone: bool, action: string}`
  - `get_undo_history` (read-only) → `{actions: string[], current_index: int}`
- Add `dry_run: boolean` to `remove_node`, `delete_file`, `rename_file`, `update_scene_signal_connections`. `dry_run: true` returns the exact diff and `undoable` without mutating.
- Update `RUNTIME_ONLY_TOOLS` / parity table and regenerate the catalog.

Acceptance:
- Add a node with `add_node`, press Ctrl+Z in the editor: node disappears, one step.
- `remove_node` on a node with children and a signal connection, then `undo`: children and connection return.
- Two tool calls produce two undo entries with distinct labels.
- `dry_run: true` changes nothing on disk.
- A scene not open in the editor still works and reports `undoable: false`.

---

## P0.2 — One-click client setup

**Goal:** no manual JSON for the top 10 clients.

Implementation:
- Add an editor dock panel (or a Tools menu item) "MCP → Connect an AI client".
- Buttons/rows for: Claude Code, Claude Desktop, Cursor, VS Code (Copilot), Codex, Windsurf, Cline, Gemini CLI, Zed, opencode.
- Write the right file per client:
  - Project `.mcp.json` for Claude Code / Cursor / VS Code where supported.
  - `~/Library/Application Support/Claude/claude_desktop_config.json` (macOS), `%APPDATA%\Claude\claude_desktop_config.json` (Windows) for Claude Desktop.
  - Print the exact `claude mcp add` / `codex mcp add` command where a file is not the mechanism.
- Detect Windows and emit `{"command": "cmd", "args": ["/c", "npx", "-y", "godot-mcp-server"]}`.
- Add a "Test connection" button that calls the primary `/health` and reports the Godot version.
- Add `npx godot-mcp-server init` (CLI): find `project.godot` upward from cwd, write `.mcp.json`, print next steps, exit non-zero if no project.
- Keep the README snippets, but make them the fallback.

Acceptance:
- Fresh Godot project + addon + "Connect" → restart client → tools listed, zero JSON typed, on macOS and Windows.
- `npx godot-mcp-server init` in a project writes a valid `.mcp.json`.
- No secret is written into a world-readable file.

---

## P0.3 — Tool profiles, lazy groups, read-only

**Goal:** startup cost under control and a safe mode that actually hides writes.

Implementation:
- Env/flags:
  - `GODOT_MCP_PROFILE=core|full` (default `core` for new installs, `full` for existing).
  - `GODOT_MCP_GROUPS=scene,runtime,authoring,...` additive.
  - `GODOT_MCP_READ_ONLY=1` filters out every tool whose annotation is not `readOnlyHint: true`.
- Define groups in one place (a `TOOL_GROUPS` map in `mcp-server/src/tools/index.ts`) and reuse it for the parity script and docs.
- Core profile target (12–15 tools): `get_godot_status`, `list_dir`, `read_file`, `search_project`, `create_script`, `edit_script`, `read_scene`, `create_scene`, `add_node`, `set_scene_node_property`, `run_scene`, `get_errors`, `take_screenshot`, `probe_ui`, `assert_runtime`.
- Meta-tools, always present:
  - `discover_tools({query?})` → matching tool names + one-line descriptions.
  - `activate_group({name})` → registers that group and emits `notifications/tools/list_changed`.
- Add a `scripts/tool-token-budget.mjs` that serializes the advertised tool list and counts tokens (use a simple `chars/4` estimate, document it). Fail CI if core > 10,000 or full > 30,000.
- Publish both numbers in the README.

Acceptance:
- `GODOT_MCP_PROFILE=core` lists ≤ 15 tools and ≤ 10k estimated tokens.
- `GODOT_MCP_READ_ONLY=1` lists zero mutating tools, and a direct call to a mutating tool returns an explicit refusal (not "unknown tool").
- `activate_group("runtime")` makes runtime tools available without a reconnect in Claude Code, and on a second client that ignores `list_changed` the docs say to reconnect.
- CI fails if the budget is exceeded.

---

## P0.4 — Headless fallback

**Goal:** the file/scene/script subset works with Godot closed, and CI can use it.

Implementation:
- At startup, detect whether port 6505 has a live editor (handshake with timeout). If not, enter `mode: "headless-file"`.
- Implement a file backend that operates directly on `.tscn`/`.tres`/`.gd`:
  - Reuse existing `.tscn` parsing/serialization logic where possible. If the only implementation lives in GDScript, port the minimum to TS or shell out to Godot.
  - Preferred: shell out to `godot --headless --editor --quit` only for imports, and use `--check-only` for scripts. Do not spawn Godot per file operation.
- Tools available in this mode: `list_dir`, `read_file`, `search_project`, `create_script`, `edit_script`, `create_scene`, `read_scene`, `add_node`, `remove_node`, `set_scene_node_property`, `attach_script`, `validate_script`.
- Every result includes `mode: "editor" | "headless-file"`.
- Editor-only tools return `{error, code: "EDITOR_OFFLINE", hint: "Open the project in Godot, or use the file-mode tools listed in discover_tools."}` immediately — never hang.
- Add a CI job that runs a scene-edit + `validate_script` flow with no editor.

Acceptance:
- With Godot closed: create a scene, add a CharacterBody2D with a script, read it back, validate a deliberately broken script → `valid:false` with the parse error.
- `run_scene` with no editor returns `EDITOR_OFFLINE` in < 1s.
- CI green on the headless job.

---

## P1.1 — Diagnostics on every write

Implementation:
- Add a diagnostics provider with two backends, in order: GDScript LSP (`127.0.0.1:6005`, `textDocument/didOpen` + `publishDiagnostics`) if reachable; otherwise `godot --headless --check-only --script <path>`.
- Attach to `create_script`, `edit_script`, `attach_script`, `set_scene_node_property` (for script-bearing nodes) as:
  ```json
  {"diagnostics": [{"file":"res://x.gd","line":3,"column":1,"severity":"error","message":"..."}],
   "diagnostics_status": "checked|partial|not_checked"}
  ```
- `check_project` → walk `res://` for `.gd`/`.tscn`, return `file:line` failures and a summary.
- `get_diagnostics(path?)`, `errors_since(cursor)`.
- Read `user://logs/godot.log` for F5 runs. If the file is missing or unreadable, return `{errors: [], reason: "..."}`, never a bare empty success.

Acceptance:
- Write a script with `var x: int = "a"` → diagnostics in the same response.
- `check_project` catches a broken scene script.
- `errors_since` returns only entries after the cursor.
- No "no errors" answer when the log cannot be read.

---

## P1.2 — Deterministic playtesting

Implementation:
- `game_time({freeze?: bool, step_ms?: number, step_frames?: number, step_until?: string})`
  - Freeze via `Engine.time_scale = 0` **or** a runtime pause that still ticks input; document which. Prefer pausing the scene tree while stepping manually, so physics is deterministic.
  - `step_until` evaluates a bounded GDScript expression per frame with a max frame cap (e.g. 3600) and a timeout.
- `input_sequence({steps: [{at_frame, action?|key?, pressed, strength?}], settle_frames?: number})`
  - Apply on exact frames, not wall-clock. Return `{completed, steps_applied, frames_elapsed, applied, actions_pressed_at_end}`.
- `runtime_state({nodes?: string[], digest?: bool})`
  - Default: every node in group `mcp_watch`, plus optional `_mcp_state()` dictionary.
  - Return positions/velocities/animation state/custom data as JSON, with a stable ordering so two runs compare byte-for-byte.
- `scenario({op: "save"|"list"|"run", name?, steps?, assertions?})`
  - Save to `res://.godot_mcp/scenarios/<name>.json` (or `user://`), run returns pass/fail per assertion, optional JUnit XML to a path.
- Extend `assert_runtime` kinds: `signal_emitted`, `frame_time_under`, `property_changed`.

Acceptance:
- Freeze, step 30 frames with a jump at frame 0, read state: same digest across two runs.
- A scenario saved from an editor run executes headless and fails when a deliberate regression is introduced.
- `actions_pressed_at_end` correctly reports a held key.

---

## P1.3 — Content authoring, batch 1

Add as **lazy groups**, not core. Each surface: create, read, update, delete/clear, and a round-trip test.

1. `theme` / `ui`: create Theme, set stylebox/color/font size/constant, apply to a Control, `build_layout(spec)` for common HBox/VBox/Grid/Margin patterns, anchor presets.
2. `animation`: create Animation, add value/method tracks and keyframes, set length/loop; AnimationPlayer autoplay; AnimationTree state machine create/connect/transition/parameters.
3. `tilemap`: read/write TileMapLayer cells (base64), bulk rect fill, erase, create atlas TileSet, set physics/terrain layers.
4. `particles`: create GPUParticles2D/3D, set main/process/draw-pass properties, presets (fire, smoke, sparkle).
5. `shader`: create/patch `.gdshader`, validate by headless compile, common uniform typing.
6. `audio`: bus list/add/remove, effect add/set/remove, bus layout save.

Acceptance per surface:
- Create → read back → save in editor → close/reopen → values unchanged.
- The change is undoable when it targets the open scene.
- A fixture test runs the round trip in CI.

---

## P1.4 — C# text + build

- `create_script`/`edit_script` accept `.cs`.
- `validate_script` runs `dotnet build` when a `.csproj` is present; return `{valid, errors:[{file,line,column,message}]}`.
- `attach_script` works on .NET editors; on a non-.NET build return `CSHARP_UNSUPPORTED` with a hint.
- Add a scene→C# connection check: a connection to a missing method is reported by `check_project`.

Acceptance: a `.cs` type error comes back in the write response with `file:line`; a clean build attaches and runs.

---

## P2 — Moat (start only after P0/P1 are green)

1. **Graph/impact resources:** `godot://graph`, `godot://signals`, `godot://unused`; `impact_analysis(path)`, `find_usages(symbol)`, `rename_symbol(old,new,dry_run)`, `scene_diff(from,to)`. Rename must update `.gd`, `.tscn` connections, and `.uid`.
2. **Per-project registry** for worktrees/multi-editor; keep primary/proxy for multi-client on one project.
3. **Zero-footprint runtime:** transient autoload injection + restore `project.godot`; byte-identical after stop.
4. **3D from code:** `.glb` builder from a JSON spec + `model_inspect` + text view + lint.
5. **Agent pack:** `llms.txt`, `AGENTS.md`, a `godot-mcp` skill with recipes, a post-write hook that runs `check_project`.
6. **Proof:** benchmark script (tool calls, tokens, wall time, pass rate on 5 tasks), 3 validation games, `/compare` page, security write-up.

---

## Definition of done for this brief

- [ ] P0.1–P0.4 shipped, documented, and covered by tests.
- [ ] P1.1–P1.2 shipped (diagnostics + deterministic scenarios).
- [ ] Core/full token counts published in the README and enforced in CI.
- [ ] Headless CI job green.
- [ ] README rewritten around "proves its work", with real counts, a 30s demo, and the security table.
- [ ] `docs/competitive/2026-12-01-competitive-brief.md` linked from the README as the roadmap rationale.
