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
    description: 'Compare two .tscn files by meaning, not by text: nodes added/removed, and per-node property changes (position, rotation, scale, visible, modulate, text, script, material, groups, ...). Ignores resource-id renumbering, so a rebased branch does not look like a rewrite. Read-only. Use before merging or to review what an agent changed.',
    inputSchema: {
      type: 'object',
      properties: {
        from: { type: 'string', description: 'Baseline scene path (res://...).' },
        to: { type: 'string', description: 'Comparison scene path (res://...).' },
      },
      required: ['from', 'to'],
    },
  },
  {
    name: 'impact_analysis',
    description: 'Find what a change reaches: every script, scene, resource or project setting that references a res:// path, or every occurrence of a symbol (function, signal, node name). Returns grouped hit counts plus file:line context. Read-only. Use before renaming/moving a file or changing a signal, and to answer "what uses this?".',
    inputSchema: {
      type: 'object',
      properties: {
        path: { type: 'string', description: 'A res:// path to find references to (e.g. res://scripts/player.gd).' },
        symbol: { type: 'string', description: 'A symbol to find (word-boundary match). Use instead of path.' },
        limit: { type: 'number', description: 'Max hits (default 200, max 500).' },
      },
    },
  },
];
