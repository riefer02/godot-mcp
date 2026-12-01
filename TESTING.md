# Testing

## Running tests

```bash
cd mcp-server

# Run all tests once
npm test

# Run tests in watch mode (re-runs on file changes)
npm run test:watch
```

Tests use [Vitest](https://vitest.dev/) and run against real servers on high ports (16505+) — no mocks for networking code.

---

## Automated tests

### GodotBridge (`src/tests/godot-bridge.test.ts`)

**Lifecycle**
- [ ] `isListening()` is false before start
- [ ] `isListening()` is true after start
- [ ] `isListening()` is false after stop
- [ ] `isListening()` is false after failed start (port occupied)
- [ ] `stop()` is idempotent
- [ ] `isConnected()` is false when no client is connected
- [ ] `getStatus()` reflects initial state (port, connected, pendingRequests)

**Connection management**
- [ ] Accepts a WebSocket connection and reports `isConnected()`
- [ ] `onConnectionChange(true)` fires when a client connects
- [ ] `onConnectionChange(false)` fires when a client disconnects
- [ ] `offConnectionChange` removes the callback
- [ ] Rejects a second simultaneous connection (close code 4000)

**WebSocket protocol**
- [ ] Handles `godot_ready` message and sets `projectPath`
- [ ] `invokeTool` sends `tool_invoke` and resolves on success result
- [ ] `invokeTool` rejects on error result
- [ ] `invokeTool` rejects on timeout
- [ ] `invokeTool` throws if Godot is not connected
- [ ] Pending requests are rejected on client disconnect
- [ ] Pending requests are rejected on server stop
- [ ] `sendClientStatus` sends `client_status` message to connected client

### PrimaryHttpServer (`src/tests/primary-http.test.ts`)

**Lifecycle**
- [ ] `isListening()` is false before start
- [ ] `isListening()` is true after start
- [ ] `isListening()` is false after stop
- [ ] `stop()` is idempotent
- [ ] `proxyClientCount` starts at 0

**HTTP endpoints**
- [ ] `GET /health` returns `{ server, version }`
- [ ] `GET /health` updates `lastActivityTime`
- [ ] `POST /tool` calls the executor and returns result
- [ ] `POST /tool` with missing `name` returns 400
- [ ] `POST /tool` with no `args` defaults to empty object
- [ ] `POST /client/register` increments proxy client count
- [ ] `POST /client/unregister` decrements proxy client count
- [ ] `POST /client/unregister` does not go below 0
- [ ] Client count change callback fires on register/unregister
- [ ] Unknown route returns 404
- [ ] Executor error returns 500

### Proxy client (`src/tests/proxy-client.test.ts`)

**probeExistingServer**
- [ ] Returns `alive:true` when a primary server is running
- [ ] Returns `alive:false` when no server is running

**proxyToolCall**
- [ ] Forwards a tool call and returns the result
- [ ] Rejects when no server is running

**register / unregister**
- [ ] Register increments and unregister decrements the count
- [ ] Register does not throw when server is down
- [ ] Unregister does not throw when server is down

### Tool registry (`src/tests/tool-registry.test.ts`)

- [ ] Exports a non-empty list of tools
- [ ] Every tool has `name`, `description`, and `inputSchema`
- [ ] Tool names are unique
- [ ] `toolExists` returns true for known tools
- [ ] `toolExists` returns false for unknown tools

---

## Manual tests (pre-release)

These require a running Godot editor with the MCP plugin enabled.

### Server startup
- [ ] Server starts in PRIMARY mode when no existing instance is running
- [ ] Server starts in PROXY mode when a primary is already running
- [ ] Server exits with code 1 when WebSocket server fails to bind (non-EADDRINUSE)
- [ ] Server recovers from EADDRINUSE by killing zombie and retrying
- [ ] `--no-force` flag prevents killing existing processes on the port

### Godot connection
- [ ] Godot plugin auto-connects when the MCP server is running
- [ ] Toolbar shows correct status: `MCP: Connecting...` → `MCP: Agent Active`
- [ ] Reconnects after Godot editor restart
- [ ] Reconnects after MCP server restart

### Tool execution (spot check — pick 3-5 tools per release)
- [ ] `get_godot_status` returns connection info, `headless`, and `project_dir`
- [ ] File tools: `list_dir`, `read_file`, `search_project`
- [ ] Scene tools: `read_scene`, `add_node`, `get_node_properties`
- [ ] Script tools: `create_script`, `edit_script`, `validate_script`
- [ ] Project tools: `get_project_settings`, `map_project`

### v0.6 features (manual)
- [ ] **Undo:** open a scene, `add_node`, confirm `undoable: true` in the result, press Ctrl+Z in the editor — node is gone; `redo` restores it
- [ ] **Undo, closed scene:** edit a scene that is not open — result says `undoable: false`
- [ ] **Diagnostics:** `create_script` with a type error returns `valid: false` and a non-empty `diagnostics` array in the same response
- [ ] **One-click config:** Project → Tools → MCP: Connect an AI client… writes the entry; an existing unrelated server survives; a `.godot-mcp.bak` exists
- [ ] **Profiles:** `GODOT_MCP_PROFILE=core` advertises ~16+5 tools; `discover_tools` finds `set_mesh`; `activate_group("scene")` adds it to the list
- [ ] **Read-only:** `GODOT_MCP_READ_ONLY=1` hides `add_node` and a direct call returns `code: READ_ONLY`
- [ ] **Batching:** `call_tools` runs two read tools in one call and returns both results
- [ ] **Headless:** start the server with `--project <game>` and no editor open; `get_godot_status` reports `connected: true, headless: true`; `list_dir` works; screenshots fail with a clear error
- [ ] **Determinism:** freeze, run the same `input_sequence` twice, compare `runtime_state` digests — identical
- [ ] **Scenario:** save a scenario, run it, then deliberately break the assertion and confirm it fails; commit the JSON and run it again from a clean checkout
- [ ] **Theme:** create a theme, set a Button stylebox and Label color, apply to a Control, reopen the scene — the theme is assigned
- [ ] **Animation:** create a player and clip, add a position track with two keys, reopen — the track and keys survive
- [ ] **Tilemap:** create a TileSet from a texture, add a TileMapLayer, set/fill cells, reopen — cells survive
- [ ] **Particles:** create a fire preset, set amount=64, reopen — amount and material survive
- [ ] **C#:** with dotnet installed, a `.cs` type error returns `valid:false` with CS diagnostics; without dotnet it returns `not_checked` and a reason; an unrelated project error leaves the file `valid:true` with `other_error_count > 0`
- [ ] **Scene diff:** compare a scene before/after a node move — one changed property, no false resource-id churn; `mode:"all"` catches a `z_index` change the key mode ignores
- [ ] **Impact:** `impact_analysis` on a script path lists the scenes/scripts that preload it; `limit:1` + `next_offset` paginates without losing hits
- [ ] **File undo:** create/edit/rename/delete a script, then `undo({scope:"global"})` restores it and `redo` reapplies it
- [ ] **Symlink confinement:** create `res://link_out` → `/tmp`; `read_file` on `res://link_out/x` is refused

### Multi-session
- [ ] Second AI client connects as proxy
- [ ] Proxy tool calls reach Godot and return results
- [ ] Toolbar shows correct agent count (`MCP: Agents (N)`)
- [ ] Primary stays alive after direct client disconnects (idle timeout)
- [ ] Primary shuts down after idle timeout with no connections

### Addon (only when `addons/godot_mcp/` changed)
- [ ] Plugin enables/disables cleanly in Project Settings → Plugins
- [ ] Plugin works on a fresh Godot project (no prior config)
- [ ] Plugin works across Godot versions (4.3 and 4.7 tested)
- [ ] Client dock menu appears under Project → Tools and writes a valid config
- [ ] `GODOT_MCP_PORT=6599` is honoured by both a manual editor and the auto-spawned headless editor
