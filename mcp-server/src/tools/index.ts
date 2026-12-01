/**
 * Tool registry - exports all tool definitions and controls which of them are
 * advertised to the model.
 *
 * The full registry is large (85+ tools). Every advertised tool costs context
 * on every turn, so the surface is deliberately filterable:
 *
 *   GODOT_MCP_PROFILE=core   only the everyday tools (~15)
 *   GODOT_MCP_PROFILE=full   everything (default, backwards compatible)
 *   GODOT_MCP_GROUPS=scene,runtime   add whole groups on top of the profile
 *   GODOT_MCP_READ_ONLY=1    hide every mutating tool
 *
 * Filtering changes what `tools/list` advertises. It does not remove a tool
 * from dispatch — an agent that already learned a name can still call it —
 * except in read-only mode, where writes are refused server-side too.
 *
 * `discover_tools` / `activate_group` let an agent widen the surface mid-session
 * without reconnecting (see index.ts). That is the cheap version of "code
 * mode": the model starts with a small list and pulls in what it needs instead
 * of paying for everything up front.
 */

import { deriveAnnotations } from './annotations.js';
import { fileTools } from './file-tools.js';
import { sceneTools } from './scene-tools.js';
import { editorSceneTools } from './editor-scene-tools.js';
import { editorViewTools } from './editor-view-tools.js';
import { layoutTools } from './layout-tools.js';
import { lightingTools } from './lighting-tools.js';
import { navigationTools } from './navigation-tools.js';
import { signalTools } from './signal-tools.js';
import { scriptTools } from './script-tools.js';
import { projectTools } from './project-tools.js';
import { assetTools } from './asset-tools.js';
import { visualizerTools } from './visualizer-tools.js';
import { runtimeTools } from './runtime-tools.js';
import { authoringTools } from './authoring-tools.js';
import { analysisTools } from './analysis-tools.js';
import type { ToolDefinition } from '../types.js';

// ---------------------------------------------------------------------------
// Registry
// ---------------------------------------------------------------------------

const MODULES: Array<{ group: ToolGroup; tools: ToolDefinition[] }> = [
  { group: 'files', tools: fileTools },
  { group: 'scene', tools: sceneTools },
  { group: 'scene', tools: editorSceneTools },
  { group: 'editor', tools: editorViewTools },
  { group: 'scene', tools: layoutTools },
  { group: 'editor', tools: lightingTools },
  { group: 'editor', tools: navigationTools },
  { group: 'scene', tools: signalTools },
  { group: 'files', tools: scriptTools },
  { group: 'project', tools: projectTools },
  { group: 'assets', tools: assetTools },
  { group: 'assets', tools: visualizerTools },
  { group: 'runtime', tools: runtimeTools },
  { group: 'authoring', tools: authoringTools },
  { group: 'analysis', tools: analysisTools },
];

/**
 * projectTools mixes editor-side project inspection with the runtime control
 * tools. Those are grouped as `runtime` so `GODOT_MCP_GROUPS=runtime` pulls
 * the whole play/test loop in one step.
 */
const RUNTIME_PROJECT_TOOLS = new Set<string>([
  'run_scene',
  'stop_scene',
  'is_playing',
  'get_runtime_status',
  'wait',
  'take_screenshot',
  'send_input',
  'query_runtime_node',
  'get_runtime_log',
]);

export const allTools: ToolDefinition[] = MODULES.flatMap((m) => m.tools);

/**
 * The full non-hidden registry, independent of profile/read-only filtering.
 * Kept for tests and tooling that want "everything this server can do".
 * Runtime advertising goes through getActiveTools() instead.
 */
export const advertisedTools: ToolDefinition[] = allTools.filter((t) => !t.hidden);

const GROUP_BY_TOOL = new Map<string, ToolGroup>();
for (const { group, tools } of MODULES) {
  for (const tool of tools) {
    GROUP_BY_TOOL.set(tool.name, RUNTIME_PROJECT_TOOLS.has(tool.name) ? 'runtime' : group);
  }
}

export type ToolGroup = 'files' | 'scene' | 'editor' | 'project' | 'runtime' | 'assets' | 'authoring' | 'analysis';

export const TOOL_GROUPS: Array<{ name: ToolGroup; description: string }> = [
  { name: 'files', description: 'Read, search, create, edit, rename and delete project files and scripts.' },
  { name: 'scene', description: 'Create and edit scenes, nodes, properties, signals, layout and spatial placement.' },
  { name: 'editor', description: 'Editor viewport, lighting, navigation baking and scene layout inspection.' },
  { name: 'project', description: 'Project settings, input map, collision layers, autoloads, ClassDB and console logs.' },
  { name: 'runtime', description: 'Run/stop the game, screenshots, input, live node queries, probes and assertions.' },
  { name: 'assets', description: 'SVG asset generation and the project visualizer/map tools.' },
  { name: 'authoring', description: 'Theme/UI, animation, tilemap and particle authoring.' },
  { name: 'analysis', description: 'Semantic scene diff and change-impact search.' },
];

export const TOOL_GROUP_NAMES: ToolGroup[] = TOOL_GROUPS.map((g) => g.name);

/**
 * The always-on everyday surface. Chosen so a normal "inspect, edit, run,
 * verify" loop works without activating anything.
 */
export const CORE_TOOL_NAMES: ReadonlySet<string> = new Set([
  'list_dir',
  'read_file',
  'search_project',
  'create_script',
  'edit_script',
  'read_scene',
  'create_scene',
  'add_node',
  'set_scene_node_property',
  'get_node_properties',
  'run_scene',
  'get_errors',
  'get_runtime_log',
  'probe_ui',
  'assert_runtime',
  'take_screenshot',
]);

// ---------------------------------------------------------------------------
// Surface configuration
// ---------------------------------------------------------------------------

export type ToolProfile = 'core' | 'full';

export interface ToolSurfaceOptions {
  profile?: ToolProfile;
  groups?: string[];
  readOnly?: boolean;
}

function envProfile(): ToolProfile {
  return (process.env.GODOT_MCP_PROFILE || '').trim().toLowerCase() === 'core' ? 'core' : 'full';
}

function envGroups(): string[] {
  return (process.env.GODOT_MCP_GROUPS || '')
    .split(',')
    .map((g) => g.trim())
    .filter((g) => g.length > 0);
}

function envReadOnly(): boolean {
  const v = (process.env.GODOT_MCP_READ_ONLY || '').trim().toLowerCase();
  return v === '1' || v === 'true' || v === 'yes';
}

let surface: Required<ToolSurfaceOptions> = {
  profile: envProfile(),
  groups: envGroups(),
  readOnly: envReadOnly(),
};

/** Replace the surface configuration (used by tests and by `activate_group`). */
export function configureToolSurface(options: ToolSurfaceOptions): void {
  surface = {
    profile: options.profile ?? surface.profile,
    groups: options.groups ? [...options.groups] : surface.groups,
    readOnly: options.readOnly ?? surface.readOnly,
  };
}

export function getToolSurface(): Required<ToolSurfaceOptions> {
  return { profile: surface.profile, groups: [...surface.groups], readOnly: surface.readOnly };
}

export function toolExists(toolName: string): boolean {
  return allTools.some((t) => t.name === toolName);
}

export function toolGroup(toolName: string): ToolGroup | undefined {
  return GROUP_BY_TOOL.get(toolName);
}

function isAdvertised(tool: ToolDefinition): boolean {
  if (tool.hidden) return false;

  const group = GROUP_BY_TOOL.get(tool.name);
  const inProfile = surface.profile === 'full' || CORE_TOOL_NAMES.has(tool.name);
  const inGroup = group ? surface.groups.includes(group) : false;
  if (!inProfile && !inGroup) return false;

  if (surface.readOnly && deriveAnnotations(tool).readOnlyHint !== true) return false;
  return true;
}

/** Tools currently advertised via `tools/list`. */
export function getActiveTools(): ToolDefinition[] {
  return allTools.filter(isAdvertised);
}

/**
 * Whether a tool may be dispatched.
 *
 * Profile/group filtering only affects advertising — existing callers keep
 * working. Read-only mode is a hard gate: it is a safety setting, not a
 * context setting.
 */
export function isDispatchAllowed(toolName: string): boolean {
  if (!surface.readOnly) return true;
  const tool = allTools.find((t) => t.name === toolName);
  if (!tool) return true; // builtin meta tools are handled by the caller
  return deriveAnnotations(tool).readOnlyHint === true;
}

export interface ActivatedGroup {
  name: string;
  added: string[];
  already: boolean;
  active_tools: number;
}

/**
 * Turn a group on for the current session. Returns the tools it added so the
 * caller can tell the model what became available.
 */
export function activateToolGroup(rawName: string): ActivatedGroup | { error: string; available: string[] } {
  const name = rawName.trim().toLowerCase();
  if (!TOOL_GROUP_NAMES.includes(name as ToolGroup)) {
    return { error: `Unknown group: ${rawName}`, available: TOOL_GROUP_NAMES };
  }
  const before = new Set(getActiveTools().map((t) => t.name));
  const already = surface.groups.includes(name);
  if (!already) surface.groups.push(name);
  const added = getActiveTools()
    .map((t) => t.name)
    .filter((n) => !before.has(n));
  return {
    name,
    added,
    already,
    active_tools: getActiveTools().length,
  };
}

export interface DiscoveredTool {
  name: string;
  group: string;
  description: string;
  active: boolean;
  input_schema?: ToolDefinition['inputSchema'];
}

/**
 * Search the whole registry, not just the advertised subset, so an agent can
 * find a tool it has not activated yet.
 */
export function discoverTools(query: string, includeSchema = false, limit = 25): DiscoveredTool[] {
  const q = query.trim().toLowerCase();
  const active = new Set(getActiveTools().map((t) => t.name));
  const matches = allTools
    .filter((t) => !t.hidden)
    .filter((t) => {
      if (!q) return true;
      return t.name.toLowerCase().includes(q)
        || t.description.toLowerCase().includes(q)
        || (GROUP_BY_TOOL.get(t.name) || '').includes(q);
    })
    .slice(0, Math.max(1, Math.min(limit, 100)));

  return matches.map((t) => ({
    name: t.name,
    group: GROUP_BY_TOOL.get(t.name) || 'unknown',
    description: t.description.split('\n')[0].slice(0, 240),
    active: active.has(t.name),
    ...(includeSchema ? { input_schema: t.inputSchema } : {}),
  }));
}

/**
 * Rough token cost of a tool list. The 4-chars-per-token estimate is the
 * conventional one; it is close enough to catch a surface that has doubled,
 * and it needs no tokenizer dependency.
 */
export function estimateToolListTokens(tools: ToolDefinition[]): number {
  return Math.ceil(JSON.stringify(tools).length / 4);
}
