#!/usr/bin/env bash
# Print the filled close-out dispatch prompt. Creates and changes nothing.
#
#   closeout.sh "<page>" [topic] <<'EOF'
#   rung 4 — thought a hot partition rebalances itself
#   cold: event-time filing removes a record from live detection — missed again
#   hedge: S3 per-object overhead, quoted from memory as ~8 KB
#   EOF
#
# Protocol §7 dispatches close-out to a subagent because its entire input is
# already on disk — except three things, which is what stdin is for. Authoring
# this prompt by hand cost ~1,200 tokens of output at the exact point in the
# session where context is worst. Pipe stdout into the subagent instead.
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"

page="${1:-}"
if [ -z "$page" ]; then
  echo "usage: closeout.sh \"<page>\" [topic]  (rungs on stdin)" >&2
  exit 2
fi
if [ ! -f "$page" ]; then
  echo "closeout.sh: no session page at $page" >&2
  exit 2
fi
page="$(cd "$(dirname "$page")" && pwd)/$(basename "$page")"

# The drill root is the session directory's parent — the same path new-session.sh
# announced on stderr, rederived here so it is not one more thing to carry.
session_dir="$(dirname "$page")"
drill_root="$(dirname "$session_dir")"

# The topic is already seeded in the page; only override it if asked to.
topic="${2:-}"
if [ -z "$topic" ]; then
  topic="$(python3 - "$page" <<'PY'
import json, re, sys
html = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'<script id="session-data" type="application/json">([\s\S]*?)</script>', html)
print((json.loads(m.group(1)).get("topic") if m else "") or "")
PY
)"
fi
[ -n "$topic" ] || { echo "closeout.sh: no topic on the page; pass one as the second argument" >&2; exit 2; }

# Everything the page cannot tell the subagent. Read it all; empty is a real
# answer (a session where the user missed nothing) and must not leave a hole in
# the prompt where a section header used to be.
rungs="$(cat)"
[ -n "$(printf '%s' "$rungs" | tr -d '[:space:]')" ] \
  || rungs="No misses this session — nothing to record in the ledger beyond any cold calls above."

cat <<PROMPT
You are finalizing the artifact for a completed interview-prep drill. Every
instruction below is mandatory; the page has a checker that enforces most of it
and will reject sloppy work.

- Page: \`$page\`
- Drill root: \`$drill_root\`
- Topic: \`$topic\`
- Skill directory: \`$SKILL_DIR\`

What only I know — the drill's context, not on the page. Hint rungs reached on
each miss (rung 4–5 means genuinely unknown, rung 1–2 means recall failure, and
those want different re-drills), any ledger entries cold-called at the start of
the session and whether the user got them this time, and any claim I hedged
mid-drill as unverified:

$rungs

Do this, in order:

**1. Read the page's session data.**
\`python3 $SKILL_DIR/scripts/update-page.py show "$page" --full\`
The \`timeline\` is the user's real misconceptions in their own words, one entry
per beat. Read $SKILL_DIR/references/page-spec.md for the field and quiz
authoring rules — the section on distractors is the bar you are being held to.

**2. Author the concept cards.** One per concept in the timeline. During the
drill I log only the beat; the cards are the reference layer, written to be
re-read in three weeks with no memory of the conversation, and you are writing
them from the same read that produces the quiz. For each, pipe a JSON object to:
\`python3 $SKILL_DIR/scripts/update-page.py add-concept "$page"\`
Fields: \`title\` (a claim, not a topic), \`mechanism\`, \`whyIntuitionFails\`
(the specific wrong mental model the user actually held — read it off
\`committed\`, do not invent a generic one), \`boundary\`, and an optional
\`diagram\` only where the mechanism is genuinely clearer drawn than described.
If I hedged a claim above as unverified, verify it against a primary source now
and write the card to what you find, not to what I said.

**3. Write the quiz.** 6–10 questions. Pipe a JSON array to:
\`python3 $SKILL_DIR/scripts/update-page.py set-quiz "$page"\`
Every distractor must be a real misconception, and its \`why\` must explain the
*thinking* that leads there, not just say it is wrong. At least one question
carries \`fromYourSession: true\` and is built from a misconception the user
actually held today — read it off the timeline, do not invent one. Aim for one
per concept they missed. Ask about mechanisms, not trivia. Vary which slot holds
the correct option — options render in the order you write them, so choose a
different index per question and spread the answer across all the slots; do not
default to writing the correct option first.

**4. Finalize.**
\`python3 $SKILL_DIR/scripts/update-page.py finalize "$page"\`
This flips status and strips the reload timer, and refuses if the cards or the
quiz do not meet the contract. If it refuses, fix them — do not edit the page by
hand.

**5. Write \`notes.md\`** in \`$session_dir\`, in the format at the end of
$SKILL_DIR/references/protocol.md (§7, "notes.md format"). Overwrite it if it
exists — a parked session may already have one.

**6. Append to \`$drill_root/_weaknesses.md\`**, format in the same section.
Append only, with the single exception named below; never otherwise rewrite an
existing entry, and never delete one. Create the file with the
\`# Weakness ledger\` heading if it is absent. One entry per concept missed,
recording the *misconception* and the rung I gave you above — "got partitions
wrong" is useless in three weeks, "expected consumers past the partition count
to add throughput" is a question you can ask cold.

Each entry carries a miss count, \`(missed 1)\` on a first encounter. Before
appending, grep the ledger for an existing entry describing the same
misconception, however differently worded: if one is there, increment its count
in place — that is the one edit to history you are allowed — and note the date.
An entry missed twice wants a different framing next time, not the same question
again, so the count is what tells a future session to re-dress it rather than
re-ask it. For a cold-called entry the user got right this time, check its
existing box; if they missed it again, leave it unchecked and bump its count.

Return three lines and nothing else: the number of quiz questions written, the
number of ledger entries appended or incremented, and either \`PASS\` or the
checker's failure output. Do not summarize the session.
PROMPT
