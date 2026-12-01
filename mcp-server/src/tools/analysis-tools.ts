/**
 * Read-only project analysis: semantic scene diff and change impact.
 *
 * These expose the first part of the visualizer's project model to the agent:
 * what changed between two scenes (by node path and property, not resource
 * ids), and which files reference a path or symbol.
 */

import type { ToolDefinition } from '../types.js';

export const analysisTools: ToolDefinition[] = [
  {
    name: 'scene_diff',
    description: 'Compare two .tscn files by meaning, not by text: nodes added/removed, and per-node property changes. `mode: "key"` (default) compares the properties that usually matter (transform, visibility, text, script, groups, resources) and child order; `mode: "all"` compares every stored property (bounded to 250 per node). Ignores resource-id renumbering, so a rebased branch does not look like a rewrite. Read-only.',
    inputSchema: {
      type: 'object',
      properties: {
        from: { type: 'string', description: 'Baseline scene path (res://...).' },
        to: { type: 'string', description: 'Comparison scene path (res://...).' },
        mode: { type: 'string', enum: ['key', 'all'], description: 'key = low-noise review (default); all = every stored property.' },
      },
      required: ['from', 'to'],
    },
  },
  {
    name: 'impact_analysis',
    description: 'Find what a change reaches: every script, scene, resource or project setting that references a res:// path, or every occurrence of a symbol (function, signal, node name). Returns grouped hit counts plus file:line context. Paginates with offset/limit and next_offset; narrow with path_prefix. Read-only. Use before renaming/moving a file or changing a signal, and to answer "what uses this?".',
    inputSchema: {
      type: 'object',
      properties: {
        path: { type: 'string', description: 'A res:// path to find references to (e.g. res://scripts/player.gd).' },
        symbol: { type: 'string', description: 'A symbol to find (word-boundary match). Use instead of path.' },
        path_prefix: { type: 'string', description: 'Only scan under this res:// directory (defaults to the whole project).' },
        limit: { type: 'number', description: 'Max hits in this page (default 200, max 500).' },
        offset: { type: 'number', description: 'Hit offset for pagination. Use next_offset from the previous result.' },
        max_files: { type: 'number', description: 'Max files to scan (default 5000, max 20000).' },
      },
    },
  },
];
