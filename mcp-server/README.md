# godot-mcp-server (developer notes)

This is the TypeScript side of [godot-mcp](../README.md): an MCP stdio server that bridges to the Godot editor plugin over a local WebSocket.

User-facing install, features and security live in the [root README](../README.md). This file is for working on the server itself.

## Build

```bash
npm install
npm run build     # tsc + visualizer + docs/tool-catalog.md
npm run verify    # build + parity + token budget + vitest
npm test          # vitest only
```

`npm run build` regenerates `../docs/tool-catalog.md`; commit it with any tool change.

## Layout

```
src/index.ts           entrypoint, stdio MCP server, primary/proxy modes, meta-tools
src/godot-bridge.ts    WebSocket server, editor/runtime routing
src/tools/index.ts     registry, groups, profiles, discovery
src/tools/*.ts         tool definitions by domain
src/visualizer-server.ts  localhost:6510 visualizer
scripts/               parity check, token budget, visualizer/catalog generators
```

## Adding a tool

1. Define it in `src/tools/<domain>.ts`.
2. Add a handler in `../addons/godot_mcp/tools/<domain>.gd`.
3. Register it in `../addons/godot_mcp/tool_executor.gd`.
4. If it runs in the game rather than the editor, add it to `RUNTIME_ONLY_TOOLS` in `src/godot-bridge.ts` and to the runtime dispatcher.
5. Add annotations by name prefix in `src/tools/annotations.ts` (or an override in the tool).
6. `npm run verify` — parity will fail if any of the above is missing.
7. Add it to the right group in `src/tools/index.ts`; core tools are the exception, not the default.

## Invariants

- `docs/tool-catalog.md` is generated; never hand-edit.
- Read-only mode (`GODOT_MCP_READ_ONLY=1`) must hide and refuse every mutating tool.
- The core/full token budgets are enforced by `npm run check:tokens`.
- The server refuses to start without an auth token; do not weaken that.
- No telemetry, no cloud calls.
