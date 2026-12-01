#!/usr/bin/env node
/**
 * Context-budget gate for the advertised tool surface.
 *
 * Every tool definition is sent to the model on every turn. This script
 * measures the two shipped profiles and fails CI if either grows past its
 * budget, so "just add one more tool" cannot silently double the cost.
 *
 * Usage:
 *   node scripts/tool-token-budget.mjs
 *   node scripts/tool-token-budget.mjs --json
 *
 * Tokens are estimated at 4 characters per token, which is the conventional
 * approximation and close enough to catch regressions. It is not a tokenizer.
 */

import {
  configureToolSurface,
  getActiveTools,
  estimateToolListTokens,
} from '../dist/tools/index.js';

const BUDGETS = {
  core: 8_000,
  full: 24_000,
  // The five builtins (status, guide, discover, activate, call_tools) are
  // defined in index.ts, not the registry. Their schemas are small; this
  // allowance keeps the number honest rather than pretending they are free.
  builtins: 1_500,
};

function measure(profile) {
  configureToolSurface({ profile, groups: [], readOnly: false });
  const tools = getActiveTools();
  const tokens = estimateToolListTokens(tools) + BUDGETS.builtins;
  return { profile, tools: tools.length, tokens };
}

const core = measure('core');
const full = measure('full');

const json = process.argv.includes('--json');
if (json) {
  console.log(JSON.stringify({ core, full, budgets: BUDGETS }, null, 2));
} else {
  console.log('Advertised tool surface');
  console.log(`  core  ${String(core.tools).padStart(3)} tools  ~${core.tokens.toLocaleString()} tokens  (budget ${BUDGETS.core.toLocaleString()})`);
  console.log(`  full  ${String(full.tools).padStart(3)} tools  ~${full.tokens.toLocaleString()} tokens  (budget ${BUDGETS.full.toLocaleString()})`);
}

const failures = [];
if (core.tokens > BUDGETS.core) failures.push(`core ${core.tokens} > ${BUDGETS.core}`);
if (full.tokens > BUDGETS.full) failures.push(`full ${full.tokens} > ${BUDGETS.full}`);

if (failures.length > 0) {
  console.error('\nToken budget exceeded: ' + failures.join(', '));
  console.error('Trim descriptions, hide aliases, or move tools into a lazy group.');
  process.exit(1);
}
