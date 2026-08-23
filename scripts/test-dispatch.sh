#!/usr/bin/env bash
# The research and close-out dispatches are prompts the agent used to retype
# verbatim out of references/*.md -- ~1,200 tokens of authored output for the
# close-out alone, plus the resident cost of the brief it was copying from.
# These two printers fill the slots and print the prompt; the agent pipes it.
# So what is tested here is that the printed prompt is complete, has no
# unfilled slots left, and that printing it touches nothing on disk.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fails=0
fail() { echo "FAIL: $1"; fails=$((fails + 1)); }
pass() { echo "ok: $1"; }
check() { if [ "$1" = "0" ]; then pass "$2"; else fail "$2"; fi; }
refused() { if [ "$1" != "0" ]; then pass "$2"; else fail "$2 (it was accepted)"; fi; }
has() { grep -qi -- "$2" "$1" && pass "$3" || fail "$3"; }
hasnt() { grep -qi -- "$2" "$1" && fail "$3" || pass "$3"; }

export DRILL_ROOT="$TMP/Drills"

# --- research prompt ---------------------------------------------------------
"$HERE/new-session.sh" --research-prompt "DynamoDB single-table design" \
  >"$TMP/r1" 2>"$TMP/r1.err"
check "$?" "--research-prompt exits 0"

[ -d "$DRILL_ROOT" ] \
  && fail "printing the prompt created a session directory" \
  || pass "printing the prompt creates nothing on disk"

has "$TMP/r1" "DynamoDB single-table design" "prompt carries the topic"
for section in facts unverified traps spine; do
  has "$TMP/r1" "\*\*$section\*\*" "prompt asks for the $section section"
done
hasnt "$TMP/r1" "contradictions" "no contradictions section when no material was supplied"
hasnt "$TMP/r1" "\[topic\]" "no unfilled [topic] slot"
hasnt "$TMP/r1" "\[if the user supplied" "no unfilled material slot"

# The 50 KB screening brief that became 7.3k of resident context was material
# the research subagent was already positioned to read. Handing it the paths
# moves the cost out of the drill -- but only if it returns the one thing the
# drill actually needed from it.
"$HERE/new-session.sh" --research-prompt "DynamoDB single-table design" \
  "$TMP/brief.html" "https://example.com/job" >"$TMP/r2" 2>&1
check "$?" "--research-prompt accepts supplied material"
has "$TMP/r2" "$TMP/brief.html" "prompt names the supplied file"
has "$TMP/r2" "https://example.com/job" "prompt names the supplied URL"
has "$TMP/r2" "\*\*contradictions\*\*" "material adds the contradictions section"
has "$TMP/r2" "\*\*user-analogies\*\*" "material adds the user-analogies section"
has "$TMP/r2" "rung 2" "user-analogies says what the analogies are for"

"$HERE/new-session.sh" --research-prompt >"$TMP/r3" 2>&1
refused "$?" "--research-prompt with no topic is refused"

# --- close-out prompt --------------------------------------------------------
page="$("$HERE/new-session.sh" "Multi-tenant SaaS isolation" 2>/dev/null)"
[ -f "$page" ] || { echo "FAIL: scaffolder produced no page"; exit 1; }
page_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
before="$(page_mtime "$page")"

printf 'rung 4 — thought a hot partition rebalances itself\ncold: event-time filing — missed again\n' \
  | "$HERE/closeout.sh" "$page" >"$TMP/c1" 2>"$TMP/c1.err"
check "$?" "closeout.sh exits 0"

[ "$(page_mtime "$page")" = "$before" ] \
  && pass "printing the close-out prompt does not touch the page" \
  || fail "closeout.sh modified the page"

has "$TMP/c1" "$page" "prompt carries the absolute page path"
has "$TMP/c1" "$DRILL_ROOT" "prompt carries the drill root"
has "$TMP/c1" "Multi-tenant SaaS isolation" "prompt carries the topic, read off the page"
has "$TMP/c1" "hot partition rebalances itself" "the rungs from stdin are in the prompt"
has "$TMP/c1" "event-time filing" "the cold-call results from stdin are in the prompt"
has "$TMP/c1" "update-page.py" "prompt names the writer script"
has "$TMP/c1" "add-concept" "prompt tells the subagent to author the concept cards"
has "$TMP/c1" "set-quiz" "prompt tells the subagent to write the quiz"
has "$TMP/c1" "finalize" "prompt tells the subagent to finalize"
has "$TMP/c1" "notes.md" "prompt tells the subagent to write notes.md"
has "$TMP/c1" "_weaknesses.md" "prompt tells the subagent to append to the ledger"
has "$TMP/c1" "missed" "prompt carries the ledger miss-count rule"
hasnt "$TMP/c1" "\[absolute path" "no unfilled path slot"
hasnt "$TMP/c1" "\[skill dir\]" "no unfilled skill-dir slot"
hasnt "$TMP/c1" "\[one line per miss" "no unfilled rungs slot"

# A drill where the user missed nothing is a real outcome, not a usage error.
printf '' | "$HERE/closeout.sh" "$page" >"$TMP/c2" 2>&1
check "$?" "closeout.sh accepts empty stdin"
has "$TMP/c2" "no misses" "empty stdin says so explicitly rather than leaving a hole"

"$HERE/closeout.sh" "$TMP/nope.html" >/dev/null 2>&1
refused "$?" "closeout.sh fails cleanly on a missing page"

"$HERE/closeout.sh" >/dev/null 2>&1
refused "$?" "closeout.sh with no page is refused"

echo
if [ "$fails" -eq 0 ]; then
  echo "PASS (dispatch prompts)"
  exit 0
fi
echo "$fails failure(s)"
exit 1
