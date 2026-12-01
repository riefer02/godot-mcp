# Competitive brief: godot-mcp vs the 2026 Godot AI tooling market

**Date:** 1 December 2026
**Product reviewed:** `tomyud1/godot-mcp` / npm `godot-mcp-server` v0.5.0 (85 tools, 15 modules)
**Method:** Repo audit + public pages of 16 competitors, checked Nov–Dec 2026. Star counts drift; treat them as scale, not score. Every claim about *our* product was verified against this checkout.

> **Status after v0.7.0 (1 Dec 2026):** P0.1–P0.4 and P1.1–P1.4 shipped. P1.3 covers theme/UI, animation, tilemap and particles; shaders, audio buses and export remain open. P2 has `scene_diff` + `impact_analysis`; the graph-as-resource, merge driver, worktree registry, zero-footprint runtime and 3D asset builder are still open. The gap table below reflects the *starting* state and is kept for the rationale.

---

## 1. TL;DR

We are a strong editor bridge with an identity problem. Technically we are ahead of most free servers on three things nobody is marketing: **numeric verification** (`probe_ui`, `probe_camera`, `assert_runtime`), **local security** (Origin rejection, bearer token, path confinement), and the **visualizer**. But we are behind on the four things buyers now use to choose:

1. **Undo.** We advertise "No undo" as a limitation. Three competitors ship editor undo; it is the single biggest trust objection to an agent that edits scenes.
2. **Context cost.** 85 always-on tools is expensive. The market has moved to lazy groups, meta-tools, and read-only profiles (~1k–10k startup tokens). We publish no number.
3. **Setup.** Competitors write the client config from inside Godot. We require manual JSON copy-paste — literally the workflow you described.
4. **Headless / CI.** Our tools require the editor to be open. Coding-Solo, Godotwright, Godot MCP Runtime and the NPGameDev toolkit all work without one.

The strategic opening is not "more tools". It is **"the Godot MCP that proves its work"**: deterministic playtests, structured evidence, and a project model the agent can query — with undo and lazy loading so it is safe and cheap to use.

**Recommendation:** ship the four P0 items (undo, one-click setup, tool profiles, headless fallback) before adding a single new content-authoring tool. Then close the diagnostics + deterministic-test gap, because that is where the free tier is converging. Only then expand animation/tilemap/particles/shaders.

---

## 2. The landscape

| Server | Stars (approx) | Reaches | Tools | Price | What they do better than us |
|---|---:|---|---:|---|---|
| **Coding-Solo/godot-mcp** | 6.6k | Files + headless run | 14 | Free MIT | Default "first server". Zero install in project, `npx` only, works with editor closed. Owns the SEO/onboarding mindshare. |
| **hi-godot/godot-ai** | 3.3k | Editor-live + game runtime | 46 (120+ ops) | Free MIT | One-click config for 26 clients, undoable edits, animation/theme/tilemap/particles/shader ops, MCP resources, multi-editor sessions, `batch_execute` with rollback, diagnostics doorbell. 21k MAU. |
| **Godot MCP Pro** | ~640 | Editor + runtime | 163–187 | $15 once | AnimationTree, particles, physics, tilemaps, shaders, profiling, record-and-replay, Android deploy. Breadth as a paid moat. |
| **GDAI MCP** | ~90 | Editor + runtime | 31 | $19 once | Editor + game screenshots, input, debugger, "just works" on older 4.x. Closed source. |
| **NPGameDev Godot MCP Toolkit** | — | Editor + runtime + LSP | 113 tools / 150+ ops | Free MIT | **The benchmark for engineering.** 28 lazy groups + `discover_tools`, read-only mode, per-call nonce, audit log, rate limit, project registry for worktrees, version gating 4.2–4.7, token budgets published (9.5k / 29.1k), CI matrix incl. C#, 5 games built end-to-end. |
| **satelliteoflove/godot-mcp** | ~184 | Editor + runtime via debugger | 21 tools / 86 actions | Free MIT | **The benchmark for testing.** Freeze clock, step time, step-until-condition, frame-timed input, JSON state digests, profiler, `--read-only`, read/write tool split. No extra ports. |
| **Erodenn/godot-mcp-runtime** | ~90 | Game runtime | — | Free MIT | **Zero-footprint runtime**: injects a transient autoload, removes it on stop, restores `project.godot`. Headless editing suite, attach mode, background mode. |
| **tugcantopaloglu/godot-mcp** | ~510 | Editor + runtime | 157 | Free MIT | GDScript **and C#**, input incl. gamepad/touch, broad runtime. |
| **IvanMurzak/Godot-MCP** | ~163 | Editor + runtime (built games) | — | Free Apache-2.0 | C#/.NET depth; shares MCP/reflection stack with Unity and Unreal plugins. |
| **Godotwright** | — | Files + headless, optional editor | 55 | Free MIT | **The benchmark for correctness.** Scored review, headless check/test/play, scene merge driver, `bisect`, `.uid` sync, formatter, rename refactor, export/PCK run, screenshot baselines, 3D `.glb` builder, `--lean` 2-tool mode (~1k tokens), skills/subagents/hooks, GitHub Action. |
| **mkdevkit/godot-mcp** | — | Editor + runtime | 173 | Free | `UndoRedo` integration, reconnect backoff, heartbeat, 24 command modules. |
| **Unreal MCP (Epic, official)** | — | Editor | Toolsets | Free | **Tool search meta-tools** (`list_toolsets`, `describe_toolsets`, `describe_tools`, `call_tool`), `Skills/` directories, MCP resources, game-thread serialization. This is where the protocol is heading. |
| **Unity AI / Unity MCP** | — | Editor | — | Free + credits | Official distribution, agent runs on the developer's existing subscription, AI Gateway. |
| **Glade MCP** | ~201 | Unity + Godot | 275+ | Free/paid | Multi-engine, game-design-document project context. |
| **minimal-godot-mcp** | — | Files + LSP/DAP | — | Free | LSP diagnostics and game console over DAP, deliberately narrow. |

**Market shape in one line:** the free tier has split into *file-level* (Coding-Solo, Godotwright), *editor-live* (Godot AI, us), and *game-runtime* (satelliteoflove, Erodenn, Pro). Everyone is converging on the union of editor + runtime + diagnostics + lazy tool loading. The paid tier sells breadth and polish.

---

## 3. What they have that we do not

Verified absent in this checkout (`grep` over `addons/`, `mcp-server/src/`, `docs/`, `README.md`):

| Capability | Who has it | Why it matters | Our status |
|---|---|---|---|
| **Editor undo/redo** | Godot AI, mkdevkit, Godotwright, NPGameDev | An agent that mutates scenes without undo is a liability. We literally list "No undo" as a limitation. | ❌ none |
| **Lazy tools / read-only profile** | NPGameDev (`discover_tools`, 28 groups), Godotwright (`--lean`), Unreal (tool search), Pro (Lite Mode) | 85 schemas on every turn is a context tax and hurts tool selection. | ❌ 85 always-on |
| **Headless / no-editor mode** | Coding-Solo, Godotwright, Erodenn, NPGameDev | CI, review, and "I don't have the editor open" are huge use cases. | ❌ editor required |
| **LSP diagnostics** | NPGameDev, GoPeak, minimal-godot-mcp, Godotwright | Errors must come back *with the write*, not after a second call. | ❌ only `validate_script` (separate headless process) |
| **Deterministic playtest** | satelliteoflove (freeze/step/step-until), Godot AI (frame-timed sequences), Pro (record/replay) | `wait(ms)` races the game. Reproducible tests need a controllable clock. | ⚠️ `wait` + single `send_input`; no clock control |
| **Saved scenarios / regression tests** | Godotwright (`scenario`, JUnit), satelliteoflove | Turns a one-off check into CI. | ❌ `assert_runtime` only, no persistence |
| **Content authoring: animation, AnimationTree, tilemap, particles, shaders, theme/UI, audio buses, GridMap, CSG, scene inheritance** | Godot AI, Pro, NPGameDev, satelliteoflove | This is the actual "build a game" surface. | ❌ essentially none (only resource inspection) |
| **C# / .NET** | tugcantopaloglu, IvanMurzak, NPGameDev, Godotwright | Real segment, especially in Unity-refugee projects. | ❌ zero |
| **Profiling / perf** | satelliteoflove (`godot_profiler`), Pro, Godotwright (`perf`) | "Why is it slow?" is a top agent question. | ❌ |
| **Export / PCK / presets** | Pro, Godotwright | Ship-and-verify loop. | ❌ |
| **Multi-editor / worktree registry** | Godot AI (`session_activate`), NPGameDev (project registry) | Parallel agents and worktrees are the 2026 workflow. Our primary/proxy is single-instance. | ⚠️ multi-client, single editor |
| **One-click client config** | Godot AI (26 clients), NPGameDev (writes `.mcp.json`), Ziva | Activation friction. | ❌ manual JSON |
| **Agent guidance pack** | Godotwright (skills/subagents/hooks), Unreal (`Skills/`), satelliteoflove (CLAUDE.md template) | Makes agents use the tools well and markets the product. | ❌ no `llms.txt`, `AGENTS.md`, skill |
| **Audit log / rate limit / nonce envelope** | NPGameDev | Enterprise/classroom story. | ⚠️ auth exists, no audit log |
| **Proof: benchmarks, demo games, comparison page** | Godotwright (bench + 5 games), NPGameDev (5 games + token numbers), Godot AI (MAU + tool calls) | Buyers trust numbers, not adjectives. | ❌ no benchmark or demo |
| **Version matrix (4.2–4.7)** | NPGameDev, Godot AI (4.7+) | Compatibility is a support cost and a selling point. | ⚠️ CI tests 4.3 only |

---

## 4. Where we already win (and don't say so)

These are real differentiators. They are buried in the README and invisible on the landing page.

1. **"Ask for numbers, not pixels."** `probe_ui`, `probe_camera`, `assert_runtime` return small JSON with exact values. Most servers answer "what's on screen?" with a screenshot. This is the most agent-native idea in the category and it is *ours*.
2. **Security by default.** Editor WebSocket rejects any handshake with an `Origin` header (browsers always send one, Godot never does), token-authenticated HTTP API, per-session visualizer token, lexical path confinement, `confirm: true` for `runtime_eval` / `delete_file`, 4 MiB result cap. NPGameDev is the only free server with a comparable story.
3. **The visualizer.** Force-directed script graph, scene view, in-browser code editing, find-usages. Nobody else ships this. It is currently a browser toy disconnected from the agent loop.
4. **Runtime tool depth for a free server.** `runtime_eval`, `runtime_wait`, `runtime_await_signal`, `runtime_call_method`, `query_runtime_node`, `get_runtime_log`, plus the probes. This is already a top-5 free runtime surface.
5. **Primary/proxy architecture.** One Godot, many MCP clients, shared token, `/health` discovery, drain-on-shutdown. Closest thing in the market to a real multi-client story.
6. **Engineering discipline.** Generated tool catalog, TS↔GDScript parity check, docs-freshness check, headless GDScript suites, editor self-test. Most competitors have smoke tests, not invariants.
7. **No telemetry.** Godot AI has opt-out telemetry on by default; we collect nothing. That is a selling point for studios.

**Positioning sentence we should own:** *"The Godot MCP that proves its work: exact numbers, deterministic tests, and a project map — not a screenshot and a guess."*

---

## 5. Adversarial review

What a skeptical reviewer (or a competitor's comparison page) will say, and whether it lands.

### 5.1 Three sentences that hurt

> "It's an editor bridge with 85 tools and no undo. That's a footgun with a nice README."

Lands. Undo is table stakes for scene mutation. Fix it or the rest doesn't matter.

> "It needs the editor open, so it can't run in CI, and it can't review a project you haven't opened. Every serious competitor can."

Lands today. Coding-Solo, Godotwright, Erodenn and NPGameDev all work headless. This excludes the CI/review buyer entirely.

> "85 tools before I've typed anything, and no way to turn them off. My client has a tool cap."

Lands. NPGameDev measures 9.5k startup tokens for 34 core tools; ours is certainly higher for 85. Some clients cap at 40–100 tools. This is an adoption cliff for small/local models.

### 5.2 Claims we can't defend

| Claim in our README | Problem |
|---|---|
| "**full access** to the Godot editor" | We cannot author animation, tilemaps, particles, shaders, themes, audio buses, or export. "Full access" invites a comparison we lose. |
| Tool table says "**Registry-defined**" for every category | Looks unfinished. Replace with real counts (e.g. "31 scene tools"). |
| "**No undo** — changes save directly" | Honest, but it is a disqualifier, not a limitation. Make it a roadmap item with a date, or fix it. |
| "**Local only** — no remote connections" | Contradicts the HTTP proxy (6506) and primary/proxy architecture. Clarify: localhost-only, multi-client. |
| "AI cannot create 100% of a game" under **Limitations** | True for everyone, but it leads the buyer to "so what does it do?" Move it below proof, not above it. |
| Visualizer screenshot with no explanation of agent value | It reads as a dev toy. Either connect it to the MCP surface (resources/impact) or de-emphasize. |
| Security section's symlink caveat | Honest, but combine with "we don't resolve symlinks" → a reviewer will call it a sandbox escape. Add a `realpath` check or state the threat model explicitly. |

### 5.3 Structural risks

- **Single Godot instance.** Worktrees and parallel agents will collide. Primary/proxy solves clients, not projects.
- **Editor-required.** No CI story, no "review this repo" story.
- **Tool sprawl without consolidation.** Adding 80 content tools makes the context problem worse, not better.
- **Visualizer as a separate surface.** It duplicates state and adds a third listener to secure, without helping the agent.
- **No usage data.** We can't say "X tool calls/month" or "Y% fewer screenshots" because we collect nothing. That's fine ethically, but we need *benchmarks* instead.
- **Name collision.** `godot-mcp`, `godot-mcp-server`, `@coding-solo/godot-mcp`, `@satelliteoflove/godot-mcp`, `godot-mcp-toolkit`. Discovery is a real problem; scoped npm name + Asset Store listing + a `/compare` page would help.

### 5.4 Things NOT worth copying

- 160+ tools as a number. Pro's own users say the breadth causes meandering; Pro ships a Lite Mode to compensate.
- Telemetry on by default.
- A custom engine (Summer) or a closed server (Pro/GDAI).
- A second AI inside the editor (Ziva). We are infrastructure; stay there.
- Rebuilding Godot's UI editor in a browser. The visualizer should be a *graph/impact* tool, not a second Inspector.

---

## 6. Prioritized roadmap

Effort is solo-dev calendar days including tests. Order is deliberate: trust and activation before breadth.

### P0 — Trust and activation (do first, ~3–4 weeks)

#### P0.1 Undo/redo for every editor mutation
- Route all edits to the **currently open scene** through `EditorUndoRedoManager` (`EditorPlugin.get_undo_redo()`), one action per tool call, labelled `MCP: <tool> <target>`.
- Add tools: `undo`, `redo`, `get_undo_history` (read-only, returns action names).
- Add `dry_run: true` to `remove_node`, `delete_file`, `rename_file`, `update_scene_signal_connections`, returning the exact diff and `undoable`.
- File-only edits (scene not open) must return `undoable: false` explicitly instead of pretending.
- **Acceptance:** add node → Ctrl+Z removes it; remove node → Ctrl+Z restores node + children + connections; two tool calls produce two undo steps; saving after undo persists the reverted state; an open scene edited by the agent while the Inspector is open does not corrupt state.
- **Why first:** removes the "footgun" objection and is a prerequisite for anyone letting an agent touch a real project.

#### P0.2 One-click client setup
- Dock panel: "Connect an AI client" listing Claude Code, Claude Desktop, Cursor, VS Code/Copilot, Codex, Windsurf, Cline, Gemini CLI, Zed, opencode. Writes the correct config (including Windows `cmd /c` wrapper) and offers "Test connection".
- `npx godot-mcp-server init` CLI: detects the Godot project, writes `.mcp.json`, prints the restart instruction.
- Keep the current manual snippets as fallback.
- **Acceptance:** fresh project → install addon → click Connect → restart client → tools listed, no JSON typed. Windows path verified.
- **Why:** this is the exact friction you described. Godot AI configures 26 clients from a dock; that is why it has 21k MAU.

#### P0.3 Tool profiles, lazy groups, read-only
- `GODOT_MCP_PROFILE=core|full` (core ≈ 12–15 tools: read/search/scene CRUD/run/probe/assert).
- `GODOT_MCP_GROUPS=scene,runtime,authoring` to opt into groups.
- `GODOT_MCP_READ_ONLY=1` hides every mutating tool server-side (annotations already exist — enforce them).
- Meta-tools: `discover_tools(query)` and `activate_group(name)`, emitting `notifications/tools/list_changed`.
- Measure schema tokens in CI and assert budgets (target: core ≤ 10k, full ≤ 30k).
- **Acceptance:** core profile ≤ 15 tools / ≤ 10k tokens; read-only exposes zero mutating tools; activating a group updates `tools/list` in Claude Code and Codex.
- **Why:** context cost is now a headline metric. NPGameDev publishes 9.5k/29.1k; we publish nothing.

#### P0.4 Headless fallback
- When the editor bridge is unavailable, serve a **file mode**: `read_file`, `list_dir`, `search_project`, `create_script`, `edit_script`, `create_scene`, `read_scene`, `add_node`, `remove_node`, `set_scene_node_property`, `attach_script` (operate on `.tscn` text with the existing resource semantics), plus `validate_script` via `godot --headless --check-only`.
- Return `mode: "headless"` in every result and a structured `EDITOR_OFFLINE` error for editor-only tools, naming the fix.
- **Acceptance:** with Godot closed, the file/scene/script subset works and `validate_script` catches a syntax error; editor-only calls fail with an actionable error, not a timeout.
- **Why:** unlocks CI, code review, and the "I just want the agent to edit files" buyer.

---

### P1 — Parity where the free tier is converging (~4–6 weeks)

#### P1.1 Diagnostics on every write
- Attach `diagnostics: [{file, line, column, severity, message}]` to `create_script` / `edit_script` / `set_scene_node_property` / `attach_script`.
- Two backends: Godot's GDScript language server (LSP, default port 6005) when available; `--headless --check-only` fallback.
- Add `check_project` (all scripts + scenes), `get_diagnostics(path?)`, `errors_since(cursor)`.
- Read `user://logs/godot.log` so errors from a user's F5 run are visible (Godotwright's `logs` pattern). Never answer "no errors" when the log is unreadable — say why.
- **Acceptance:** a script with a typo returns diagnostics in the same response, no second tool call; `check_project` returns `file:line` for every failure; an unreadable log returns a reason, not silence.

#### P1.2 Deterministic playtesting and saved scenarios
- `game_time`: `{freeze, step_ms, step_frames, step_until: "<GDScript condition>"}`; required for reproducibility.
- `input_sequence`: `[{at_frame, action|key, pressed, strength}]` applied on exact frames, with `settle_frames` and `actions_pressed_at_end`.
- `runtime_state`: digest of `mcp_watch` group nodes + optional `_mcp_state()` method; structured JSON, no pixels.
- `scenario`: `save`, `list`, `run` — persist a passing sequence + assertions; emit JUnit XML for CI.
- Extend `assert_runtime` with `signal_emitted`, `frame_time_under`, `path_reached` (optional).
- **Acceptance:** the same scenario run twice returns identical digests; a 30-frame jump arc is reproducible across runs; a scenario saved in the editor runs headless in CI and fails on a deliberate regression.

#### P1.3 Content authoring, batch 1
Order by indie frequency, not by engine completeness:
1. **Theme/UI**: create/update Theme, StyleBox, font sizes, colors, anchors; `build_layout` from a small spec. UI is the #1 documented weakness in our README.
2. **Animation**: create Animation, add value/method tracks, keyframes, loop mode; AnimationPlayer autoplay; basic AnimationTree state machine (create nodes, transitions, parameters).
3. **TileMap/TileSet**: read/write TileMapLayer cells (base64 in `.tscn`), bulk fill, create atlas TileSets, set physics/terrain layers.
4. **Particles**: GPUParticles2D/3D create + main/process/draw-pass properties + presets.
5. **Shaders**: create/patch `.gdshader`, validate by headless compile, common uniform typing.
6. **Audio buses**: list/add/remove, effects, volume; save layout.
- **Acceptance per surface:** create → read back → save in editor → reopen → unchanged; round-trip test in CI; each exposed as its own lazy group.

#### P1.4 C# (text + build)
- `create_script`/`edit_script` accept `.cs`; `validate_script` runs `dotnet build` and returns compiler errors by `file:line`; `attach_script` works on .NET editors.
- Scene→C# connection check: a signal connected to a method that no longer exists is flagged.
- Non-.NET editor returns a clear "this build has no .NET support" error.
- **Acceptance:** a `.cs` with a type error returns build diagnostics in the write response; a clean build attaches and runs.

---

### P2 — Moat: things only we can do (~6–10 weeks, parallelizable)

#### P2.1 Turn the visualizer into the agent's project model
- Expose the graph as MCP **resources** (not just a browser): `godot://graph`, `godot://node/{path}`, `godot://scripts`, `godot://signals`, `godot://unused`.
- Tools: `impact_analysis(path)` → every scene/resource/test reached; `find_usages(symbol)`; `rename_symbol(old,new, dry_run)` → updates code, `.tscn` connections, `.uid` files; `scene_diff(from,to)` by meaning (nodes/properties/connections, not ids).
- **Acceptance:** renaming a signal updates the emitter, the `.tscn` connection, and reports every call site; `impact_analysis` matches a hand-checked fixture; `scene_diff` ignores resource-id renumbering.
- **Why:** this is the one thing no competitor has. It converts the visualizer from a toy into the reason to choose us.

#### P2.2 Multi-agent / worktree support
- Replace the single global token/port with a per-project registry entry (hash of project path), so N worktrees get N isolated editors.
- Keep primary/proxy for multiple clients on the *same* project.
- **Acceptance:** two worktrees, two editors, two clients, no cross-talk; a client reconnects to the right editor after a restart.

#### P2.3 Zero-footprint runtime (optional install)
- On `run_scene`, inject a transient autoload, connect over the same bridge, remove it and restore `project.godot` on stop.
- Keep the committed-addon path for teams that prefer it; default to transient for one-off runs.
- **Acceptance:** run/stop leaves `project.godot` byte-identical; a crash still cleans up on next start.
- **Why:** removes the "don't commit AI tooling to my repo" objection that Erodenn leans on.

#### P2.4 3D asset from code
- Build `.glb` from a JSON spec (primitives, extrusions, materials, collision), plus `model_inspect` (triangles, bounds, parts), `model_view` (text front/side/top for non-vision agents), `model_lint`.
- Start with 10–15 archetypes (crate, barrel, chair, table, wall, stairs, tree, rock, vehicle kit). Godotwright has 65; parity is not required, usefulness is.
- **Acceptance:** generated `.glb` imports into Godot, has correct scale/AABB, passes collision auto-fit.

#### P2.5 Agent pack
- `llms.txt`, `AGENTS.md`, a Claude Code skill (`godot-mcp`) with recipes: "measure before looking", "prove a gameplay change", "build a HUD with theme tokens", "run a regression scenario".
- Add a hook that runs `check_project` after every write.
- **Acceptance:** a fresh agent completes "add a jump and prove it works" using the skill with fewer tool calls than without (measure it).

#### P2.6 Proof
- Benchmark: same 5 tasks (HUD, platformer controller, inventory UI, bug fix, regression test) with and without the server; publish tool calls, tokens, wall time, pass rate.
- Three validation games built end-to-end, with repos and GIFs.
- A `/compare` page with an honest table (including where we lose).
- Security write-up: threat model + the Origin trick + token design.
- **Acceptance:** numbers reproducible from a script in the repo; claims in README link to the benchmark.

---

## 7. Recommended order (what I would actually do)

1. **Week 1–2:** undo/redo + `dry_run`; one-click config.
2. **Week 3–4:** tool profiles + read-only + token budget CI; headless file mode.
3. **Week 5–6:** diagnostics on write; `check_project`; F5 log reading.
4. **Week 7–8:** deterministic clock + input sequences + saved scenarios/JUnit.
5. **Week 9–10:** theme/UI + animation authoring (the two highest-value gaps).
6. **Week 11+:** project graph/impact/rename, then tilemap/particles/shaders, then C#, then 3D assets.
7. **Throughout:** `llms.txt` + skill + benchmark harness; publish numbers as they land.

Do **not** start with more scene tools. The scene surface is already competitive; the missing trust and context story is what loses deals.

---

## 8. Positioning changes for the README

- **Headline:** "The Godot MCP that proves its work." Subhead: "Exact numbers, deterministic playtests, and a project map — for Claude, Cursor, Codex, or any MCP client."
- **Replace "Registry-defined"** with real counts per category.
- **Move Limitations below Proof.** Lead with what it does and the evidence, not the disclaimer.
- **Add a 30-second install GIF** and the one-click dock path.
- **Add "Works headless"** once P0.4 ships.
- **Publish the token cost** of core vs full profiles.
- **Add a security table** comparing Origin rejection, token, path confinement, confirm gates, no telemetry.
- **Add a `/compare` page** with the honest matrix above; being explicit about gaps builds more trust than hiding them.

---

## 9. Sources

- Godot MCP servers compared (godotlearning.com, 2026-10-23)
- Godot MCP: servers, AI plugins, setup and safety (oryn.dev, 2026-10-25)
- Godot MCP comparison (Erodenn/godot-mcp-runtime `docs/comparison.md`, Jul 2026)
- Godot MCP: which server to use (voyager.so, 2026-10-20)
- Best Godot MCP servers (plugandship.dev, updated 2026-11-23)
- The best Godot MCP server in 2026 (dev.to, 2026-10-23)
- Best Godot AI coding assistants and MCP plugins (dev.to, 2026-11-15)
- I tested every Godot AI plugin (dev.to, 2026-05-20)
- NPGameDev/godot-mcp-server README (Nov 2026)
- satelliteoflove/godot-mcp README (Nov 2026)
- hi-godot/godot-ai `docs/TOOLS.md` (Nov 2026)
- laaielichter/Godotwright README (v0.10, Nov 2026)
- Epic: Unreal MCP in Unreal Editor 5.9 docs
- Unity AI / MCP docs (2026)
- Local repo: `README.md`, `CHANGELOG.md`, `docs/tool-catalog.md`, `mcp-server/src/tools/*`, `addons/godot_mcp/*`, `.github/workflows/ci.yml`
