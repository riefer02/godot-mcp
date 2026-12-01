#!/usr/bin/env bash
# Install this checkout's addon into a Godot project without creating a second
# plugin entry.
#
# WHY THIS EXISTS
# Godot treats every `addons/*/plugin.cfg` as an installable plugin. A backup
# left at `addons/godot_mcp.bak-*` therefore shows up as another "Godot MCP"
# row in Project Settings → Plugins. Backups must live outside the project.
#
# Usage:
#   ./scripts/install-addon.sh /path/to/godot/project
#
# The active addon is copied over in place so `cache/` (screenshots) survives.
# Any legacy `addons/godot_mcp.bak-*` directories are moved out of the project.

set -euo pipefail

PROJECT="${1:-}"
FORCE="${2:-}"
if [[ -z "$PROJECT" || ! -f "$PROJECT/project.godot" ]]; then
  echo "usage: $0 /path/to/godot/project [--force]" >&2
  exit 1
fi

if [[ "$FORCE" != "--force" ]] && ps ax -o command= | grep -F -- "--path $PROJECT" | grep -v "grep" >/dev/null; then
  echo "error: Godot is running for $PROJECT." >&2
  echo "Close the editor first (replacing addon files under a running plugin disconnects it), or pass --force." >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/addons/godot_mcp"
DEST="$PROJECT/addons/godot_mcp"
BACKUP_ROOT="${GODOT_MCP_BACKUP_DIR:-$HOME/.godot_mcp_backups}/$(basename "$(dirname "$PROJECT")")-$(basename "$PROJECT")"
STAMP="$(date +%Y%m%d-%H%M%S)"

if [[ ! -f "$SRC/plugin.cfg" ]]; then
  echo "error: $SRC/plugin.cfg not found" >&2
  exit 1
fi

mkdir -p "$BACKUP_ROOT"
shopt -s nullglob
for legacy in "$PROJECT"/addons/godot_mcp.bak-*; do
  echo "moving legacy backup out of addons/: $(basename "$legacy")"
  mv "$legacy" "$BACKUP_ROOT/"
done
shopt -u nullglob

if [[ -d "$DEST" ]]; then
  cp -R "$DEST" "$BACKUP_ROOT/godot_mcp.$STAMP"
  echo "backup: $BACKUP_ROOT/godot_mcp.$STAMP"
fi

# Replace the addon cleanly (so files removed upstream disappear), but keep
# the generated screenshot cache.
TMP_CACHE="$(mktemp -d)"
if [[ -d "$DEST/cache" ]]; then
  cp -R "$DEST/cache" "$TMP_CACHE/cache"
fi
rm -rf "$DEST"
mkdir -p "$DEST"
cp -R "$SRC"/. "$DEST"/
if [[ -d "$TMP_CACHE/cache" ]]; then
  rm -rf "$DEST/cache"
  cp -R "$TMP_CACHE/cache" "$DEST/cache"
fi
rm -rf "$TMP_CACHE"

VERSION="$(grep '^version=' "$DEST/plugin.cfg" | cut -d'"' -f2)"
echo "installed Godot MCP $VERSION into $DEST"

COUNT="$(find "$PROJECT/addons" -mindepth 2 -maxdepth 2 -name plugin.cfg -path "*/godot_mcp*/plugin.cfg" | wc -l | tr -d ' ')"
if [[ "$COUNT" -ne 1 ]]; then
  echo "warning: found $COUNT godot_mcp plugin.cfg files under addons/; only one should exist:" >&2
  find "$PROJECT/addons" -mindepth 2 -maxdepth 2 -name plugin.cfg -path "*/godot_mcp*/plugin.cfg" >&2
fi

echo "restart the Godot editor to load the new version"
