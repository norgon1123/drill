#!/usr/bin/env bash
# Scaffold a drill session directory. Prints the path to session.html.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# --- the research dispatch ----------------------------------------------------
# Protocol §2 dispatches a research subagent before the first scenario. That
# prompt used to live in a reference doc, which meant reading the brief into the
# drill's context and then retyping it verbatim. Printing it here costs the
# drill nothing: the agent pipes stdout straight into the subagent.
#
#   new-session.sh --research-prompt "<topic>" [path-or-url ...]
#
# Creates nothing. Any trailing arguments are material the user handed over --
# job description, notes, URLs. Passing them here is what keeps a 50 KB brief
# out of the drill's context; the subagent reads it and returns the ten bullets
# that mattered.
if [ "${1:-}" = "--research-prompt" ]; then
  shift
  topic="${1:-}"
  if [ -z "$topic" ]; then
    echo "usage: new-session.sh --research-prompt \"<topic>\" [material ...]" >&2
    exit 2
  fi
  shift

  cat <<PROMPT
You are grounding an interview-prep drill on **$topic**. The user is preparing
for interviews where a real expert will catch a wrong default, so accuracy
matters more than coverage.
PROMPT

  if [ "$#" -gt 0 ]; then
    printf '\n'
    printf 'The user also supplied material — read all of it:\n'
    for m in "$@"; do printf -- '- %s\n' "$m"; done
    printf '%s' 'Do not quote it back to me at length. It is being read by you rather than by
me precisely so that its bulk stays out of the drill; return only the two
sections below that draw on it.
'
  fi

  cat <<'PROMPT'

Research this topic against primary sources: official documentation, the
project's own repo, release notes, specs. Prefer the docs for the current
stable version and say which version you read. Blog posts and Stack Overflow
are leads to verify, never citations.

Return **only** the following, in Markdown, under 800 words total. Do not paste
doc excerpts, code blocks longer than three lines, or anything I did not ask
for — I am spending my context budget on the drill itself.

**facts** — 8–15 bullets. Every version-, default-, API-, or limit-specific
claim someone teaching this topic would need to state out loud. One line each,
each ending with the source URL in parens. Lead the line with the number or
name that matters, not with prose.

**unverified** — anything you could not confirm in a primary source, one line
each, with what you could not confirm. An empty section is a fine answer. Do
not fill this in with things you are merely confident about; this section is
what stops me asserting something wrong.

**traps** — 4–6 bullets. Things that are widely believed about this topic and
wrong, or true of an older version and no longer true. Name the wrong mental
model, not just the correct fact.
PROMPT

  if [ "$#" -gt 0 ]; then
    cat <<'PROMPT'

**user-analogies** — 8–12 bullets, from the user's supplied material only.
Every system, project, or tool they have actually built or run, named, with
enough shape to reach for mid-drill: what it did, and the one structural
detail that could carry an analogy — a key it was indexed by, a queue it
drained, a limit it hit. This is rung 2 of my hint ladder, where I connect the
thing they are stuck on to something they already know, and it is the single
highest-value thing you can return. "Worked on a network telemetry tool" is
useless; "flowdex, a Zeek log indexer, keyed `PK = IP#<addr>`" is the rung.
Include anything they wrote about scale, failures, or on-call.

**contradictions** — each place the user's material disagrees with the
documentation: what it claims, what the docs say, one line each. Do not
resolve it — just surface it.
PROMPT
  fi

  cat <<'PROMPT'

**spine** — 3–6 proposed concepts, ordered so each one's failure sets up the
next. One line per concept: the claim it teaches, plus the concrete numeric
scenario that would break a plausible wrong answer. A good concept's failure
mode is concrete, numeric, and counter-intuitive to someone who has read about
the topic but not run it. Include the boundary where the *correct* answer stops
working — every concept needs one.

Do not write scenarios as quiz questions and do not include answers to them
beyond the one-line claim. I am running the drill; you are stocking it.
PROMPT
  exit 0
fi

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
