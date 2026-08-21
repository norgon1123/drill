#!/usr/bin/env bash
# Scaffold a drill session directory. Prints the path to session.html.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# DRILL_VAULT exists so the fallback branch below is testable without touching
# the real vault. It is not something the user needs to set.
VAULT="${DRILL_VAULT:-/Users/neilorgon/Sync/Obsidian Vault/Interview Prep}"

# Default to the vault; fall back to the working directory when it isn't there
# (e.g. a different machine, or the Sync folder isn't mounted). The notice goes
# to stderr because stdout is reserved for the path.
if [ -n "${DRILL_ROOT:-}" ]; then
  :
elif [ -d "$VAULT" ]; then
  DRILL_ROOT="$VAULT/Drills"
else
  DRILL_ROOT="$PWD/Drills"
  echo "note: Interview Prep vault not found; writing to $DRILL_ROOT" >&2
fi

topic="${1:-}"
if [ -z "$topic" ]; then
  echo "usage: new-session.sh \"<topic>\"" >&2
  exit 2
fi

# slug: lowercase, non-alphanumerics to dashes, collapse and trim dashes
slug="$(printf '%s' "$topic" \
  | tr '[:upper:]' '[:lower:]' \
  | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-//' -e 's/-$//')"
[ -n "$slug" ] || { echo "topic produced an empty slug: $topic" >&2; exit 2; }

today="$(date +%F)"
session_id="$today-$slug"
dir="$DRILL_ROOT/$session_id"
page="$dir/session.html"

mkdir -p "$dir" "$DRILL_ROOT/_assets"

# Vendored mermaid, copied once per drill root.
if [ ! -f "$DRILL_ROOT/_assets/mermaid.min.js" ]; then
  cp "$SKILL_DIR/assets/mermaid.min.js" "$DRILL_ROOT/_assets/mermaid.min.js"
fi

# Never clobber an in-progress or finished session.
if [ ! -f "$page" ]; then
  TOPIC="$topic" DATE="$today" SESSION_ID="$session_id" \
  python3 - "$SKILL_DIR/assets/template.html" "$page" <<'PY'
import json, os, re, sys

src, dst = sys.argv[1], sys.argv[2]
html = open(src, encoding="utf-8").read()

seed = {
    "sessionId": os.environ["SESSION_ID"],
    "topic": os.environ["TOPIC"],
    "date": os.environ["DATE"],
    "status": "live",
    "timeline": [],
    "concepts": [],
    "quiz": [],
}
block = re.compile(
    r'(<script id="session-data" type="application/json">)[\s\S]*?(</script>)'
)
html, n = block.subn(
    lambda m: m.group(1) + "\n" + json.dumps(seed, indent=2) + "\n" + m.group(2),
    html,
    count=1,
)
if n != 1:
    sys.exit("template.html has no session-data block")
open(dst, "w", encoding="utf-8").write(html)
PY
fi

printf '%s\n' "$page"
