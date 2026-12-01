import { afterEach, describe, expect, it } from 'vitest';
import {
  allTools,
  configureToolSurface,
  getActiveTools,
  activateToolGroup,
  discoverTools,
  isDispatchAllowed,
  estimateToolListTokens,
  CORE_TOOL_NAMES,
  TOOL_GROUP_NAMES,
} from '../tools/index.js';
import { deriveAnnotations } from '../tools/annotations.js';

afterEach(() => {
  configureToolSurface({ profile: 'full', groups: [], readOnly: false });
});

describe('Tool surface profiles', () => {
  it('core advertises only the core set', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    const tools = getActiveTools();
    expect(tools.length).toBe(CORE_TOOL_NAMES.size);
    for (const tool of tools) {
      expect(CORE_TOOL_NAMES.has(tool.name)).toBe(true);
    }
  });

  it('full advertises every non-hidden tool', () => {
    configureToolSurface({ profile: 'full', groups: [], readOnly: false });
    expect(getActiveTools().length).toBe(allTools.filter((t) => !t.hidden).length);
  });

  it('core plus a group widens the surface without duplicates', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    const before = getActiveTools().length;
    const result = activateToolGroup('runtime');
    expect('error' in result).toBe(false);
    if ('added' in result) {
      expect(result.added.length).toBeGreaterThan(0);
      expect(result.added).toContain('stop_scene');
    }
    const after = getActiveTools();
    expect(after.length).toBeGreaterThan(before);
    expect(new Set(after.map((t) => t.name)).size).toBe(after.length);
  });

  it('activating the same group twice is a no-op', () => {
    configureToolSurface({ profile: 'core', groups: ['scene'], readOnly: false });
    const result = activateToolGroup('scene');
    expect('error' in result).toBe(false);
    if ('already' in result) {
      expect(result.already).toBe(true);
      expect(result.added).toEqual([]);
    }
  });

  it('rejects an unknown group and lists the real ones', () => {
    const result = activateToolGroup('nonsense');
    expect('error' in result).toBe(true);
    if ('available' in result) {
      expect(result.available).toEqual(TOOL_GROUP_NAMES);
    }
  });
});

describe('Read-only mode', () => {
  it('advertises no mutating tools', () => {
    configureToolSurface({ profile: 'full', groups: [], readOnly: true });
    const tools = getActiveTools();
    expect(tools.length).toBeGreaterThan(0);
    for (const tool of tools) {
      expect(deriveAnnotations(tool).readOnlyHint).toBe(true);
    }
  });

  it('refuses dispatch of a write and allows a read', () => {
    configureToolSurface({ profile: 'full', groups: [], readOnly: true });
    expect(isDispatchAllowed('add_node')).toBe(false);
    expect(isDispatchAllowed('delete_file')).toBe(false);
    expect(isDispatchAllowed('read_file')).toBe(true);
    expect(isDispatchAllowed('probe_ui')).toBe(true);
  });

  it('does not gate dispatch when read-only is off', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    expect(isDispatchAllowed('add_node')).toBe(true);
  });
});

describe('Discovery and cost', () => {
  it('finds tools that are not currently advertised', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    const results = discoverTools('probe', false, 10);
    expect(results.length).toBeGreaterThan(0);
    expect(results.map((r) => r.name)).toContain('probe_ui');
  });

  it('marks active state correctly', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    const [listed] = discoverTools('read_file', false, 1);
    expect(listed.active).toBe(true);
  });

  it('includes a schema only when asked', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    const without = discoverTools('add_node', false, 1)[0];
    const withSchema = discoverTools('add_node', true, 1)[0];
    expect(without.input_schema).toBeUndefined();
    expect(withSchema.input_schema).toBeDefined();
  });

  it('stays inside the published context budget', () => {
    configureToolSurface({ profile: 'core', groups: [], readOnly: false });
    expect(estimateToolListTokens(getActiveTools())).toBeLessThan(8_000);
    configureToolSurface({ profile: 'full', groups: [], readOnly: false });
    expect(estimateToolListTokens(getActiveTools())).toBeLessThan(24_000);
  });
});
