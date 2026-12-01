# Tool profiles and "code mode"

## The problem

An MCP server publishes its tool schemas on every turn. This server exposes 98 tools. At roughly 220 tokens of schema per tool, advertising all of them costs ~22k tokens before the model has done anything — and some clients cap the tool list at 40 or 100.

Most of those tools are not needed for any single task. A "fix this script" turn needs files, scripts and errors, not animation authoring or navigation baking.

## What this server does

Three independent controls:

| Setting | What it changes |
|---|---|
| `GODOT_MCP_PROFILE=core` | Advertise 16 everyday tools (~5k tokens) |
| `GODOT_MCP_PROFILE=full` | Advertise all 97 non-hidden tools (~22k tokens). Default, for backwards compatibility |
| `GODOT_MCP_GROUPS=scene,runtime` | Add whole groups to the current profile |
| `GODOT_MCP_READ_ONLY=1` | Hide every mutating tool **and refuse writes at dispatch** |

`core` covers the inspect → edit → run → verify loop:

`list_dir`, `read_file`, `search_project`, `create_script`, `edit_script`, `read_scene`, `create_scene`, `add_node`, `set_scene_node_property`, `get_node_properties`, `run_scene`, `get_errors`, `get_runtime_log`, `probe_ui`, `assert_runtime`, `take_screenshot`.

The groups are `files`, `scene`, `editor`, `project`, `runtime`, `assets`, `authoring`, `analysis`.

Filtering only changes what `tools/list` advertises. A tool the model already knows by name still dispatches, so existing habits keep working. Read-only mode is the exception: it is a safety setting, so it gates dispatch too.

## The three meta-tools

- **`discover_tools({query, include_schema?, limit?})`** searches the whole registry, including tools that are not currently advertised. It returns name, group, one-line description, and whether the tool is active.
- **`activate_group({name})`** adds a group to `tools/list` for this session and emits `notifications/tools/list_changed`. Clients that process that notification see the tools immediately; clients that ignore it can still call them or use `call_tools`. With the primary/proxy bridge, activation is shared by every client connected to that server — it is process-wide, not per-connection.
- **`call_tools({calls})`** runs up to 20 tool calls in one round trip, sequentially, and returns compact JSON. This is the batching half of "code mode": one model turn instead of twenty.

Example:

```json
{"calls": [
  {"tool": "read_scene", "args": {"scene_path": "res://scenes/main.tscn"}},
  {"tool": "get_node_properties", "args": {"scene_path": "res://scenes/main.tscn", "node_path": "Player"}},
  {"tool": "run_scene", "args": {"scene": "res://scenes/main.tscn", "wait_for_runtime": true}},
  {"tool": "probe_ui", "args": {}}
]}
```

## Why not a JavaScript sandbox?

"Code mode" in the wider ecosystem means exposing two tools — *search* and *execute* — where the model writes TypeScript that calls the rest of the API. Cloudflare's Code Mode and Anthropic's "code execution with MCP" both make that trade: fewer tokens, more compositional power, at the cost of running model-written code in your process.

This server does not ship a JS sandbox, for three reasons:

1. **The win is mostly the tool list, not the language.** Discovery plus lazy groups plus batching captures the context saving without a new execution surface.
2. **The server already executes arbitrary GDScript** in the running game (`runtime_eval`) and drives the editor. Adding a second arbitrary-code path with a different threat model makes the security story worse, not better.
3. **`call_tools` covers the common composition** (read a scene, inspect a node, run it, probe it) in one turn. Anything more complex is usually better as a saved scenario or a project script.

If a real code-mode surface is ever added, it should be opt-in (`GODOT_MCP_CODE_MODE=1`), run in a separate process with a capability allow-list, and default to read-only tools. Until then, this is the pragmatic version.

## Measuring the cost

```bash
cd mcp-server
npm run check:tokens
```

It prints the two profiles and fails CI if either grows past its budget (8k for core, 24k for full, including the five builtin meta-tools). The numbers use a 4-characters-per-token estimate, which is close enough to catch a regression and needs no tokenizer dependency.
