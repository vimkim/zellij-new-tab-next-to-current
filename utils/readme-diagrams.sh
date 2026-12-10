#!/usr/bin/env bash
# Regenerate the README "How it works" diagrams from assets/readme/source/how-it-works.json.
# Usage: utils/readme-diagrams.sh
# Env:   ARCHIFY  path to the archify skill directory (default: ~/.claude/skills/archify)
set -euo pipefail

archify="${ARCHIFY:-$HOME/.claude/skills/archify}"
if [[ ! -f "$archify/bin/archify.mjs" ]]; then
  echo "archify not found at $archify (set ARCHIFY=<archify skill dir>)" >&2
  exit 1
fi

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

node "$archify/bin/archify.mjs" finalize workflow assets/readme/source/how-it-works.json \
  "$work/how-it-works.html" --repo-root . --quality showcase --out-dir "$work/receipts" >/dev/null

for theme in light dark; do
  out="assets/readme/how-it-works-$theme.svg"
  node "$archify/bin/export-svg.mjs" "$work/how-it-works.html" "$work/how-it-works-$theme.svg" "$theme"
  mv -f "$work/how-it-works-$theme.svg" "$out"
  echo "wrote $out"
done
