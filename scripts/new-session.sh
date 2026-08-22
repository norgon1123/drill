#!/usr/bin/env bash
# Scaffold a drill session directory. Prints the path to session.html.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# Seeding the page needs python3. Check before anything is created, so a machine
# without it fails clean instead of leaving an empty session directory behind.
if ! command -v python3 >/dev/null 2>&1; then
  echo "new-session.sh needs python3 on PATH; nothing was created" >&2
  exit 3
fi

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

# The agent reads the ledger and lists past sessions from this path, so announce
# the resolved value. stderr, again, because stdout is the page path alone.
echo "DRILL_ROOT=$DRILL_ROOT" >&2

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

# Read "status" out of an existing page's session-data block. Anything the
# checker would reject is reported as "live", so a half-written page is resumed
# and repaired rather than abandoned for a new directory.
page_status() {
  python3 - "$1" <<'PY'
import json, re, sys
try:
    html = open(sys.argv[1], encoding="utf-8").read()
    m = re.search(
        r'<script id="session-data" type="application/json">([\s\S]*?)</script>',
        html,
    )
    status = json.loads(m.group(1)).get("status") if m else None
    print(status if status in ("live", "final") else "live")
except Exception:
    print("live")
PY
}

# Pick the session directory. First run of the day for this topic gets
# "<date>-<slug>". A same-day re-drill of a finished session gets the next
# numbered sibling ("-2", "-3", ...) so the earlier page survives intact. A
# session that is still live is returned as-is, which is what makes re-running
# the scaffolder mid-drill (after a crash, say) idempotent.
n=1
while :; do
  if [ "$n" -eq 1 ]; then
    session_id="$today-$slug"
  else
    session_id="$today-$slug-$n"
  fi
  dir="$DRILL_ROOT/$session_id"
  page="$dir/session.html"
  [ -f "$page" ] || break
  if [ "$(page_status "$page")" != "final" ]; then
    printf '%s\n' "$page"
    exit 0
  fi
  n=$((n + 1))
done

mkdir -p "$dir" "$DRILL_ROOT/_assets"

# Vendored mermaid, copied once per drill root.
if [ ! -f "$DRILL_ROOT/_assets/mermaid.min.js" ]; then
  cp "$SKILL_DIR/assets/mermaid.min.js" "$DRILL_ROOT/_assets/mermaid.min.js"
fi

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

printf '%s\n' "$page"
