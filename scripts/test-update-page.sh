#!/usr/bin/env bash
# Covers the parts of update-page.py that are easy to get quietly wrong: the
# page staying valid after every write, a literal </script> in a beat, the
# finalize preconditions, and rejection of fragments the checker would fail on.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fails=0
fail() { echo "FAIL: $1"; fails=$((fails + 1)); }
pass() { echo "ok: $1"; }
check() { if [ "$1" = "0" ]; then pass "$2"; else fail "$2"; fi; }
# Inverse of check: the command was supposed to exit non-zero.
refused() { if [ "$1" != "0" ]; then pass "$2"; else fail "$2 (it was accepted)"; fi; }

export DRILL_ROOT="$TMP/Drills"
UP="$HERE/update-page.py"

page="$("$HERE/new-session.sh" "Update Page" 2>/dev/null)"
[ -f "$page" ] || { echo "FAIL: scaffolder produced no page"; exit 1; }

beat() {
  printf '{"scenario":"%s","committed":"%s","broke":"%s","correction":"%s"}' \
    "$1" "$2" "$3" "$4"
}

# --- add-beat ---------------------------------------------------------
beat "12 partitions, 20 consumers" "all 20 consume" "8 idle, throughput flat" \
  "one partition per consumer per group" | "$UP" add-beat "$page" >/dev/null 2>&1
check "$?" "add-beat accepts a complete beat"

grep -q '"committed": "all 20 consume"' "$page" \
  && pass "beat landed in session-data" \
  || fail "beat did not land in session-data"

beat "second" "second commit" "second break" "second fix" \
  | "$UP" add-beat "$page" >"$TMP/out" 2>&1
check "$?" "add-beat appends a second beat"
grep -q "2 entries" "$TMP/out" \
  && pass "reports the new timeline length" \
  || fail "no timeline count in output: $(cat "$TMP/out")"

# The whole point of the script: the agent never re-sends the earlier beats, so
# they must survive every subsequent write.
grep -q '"committed": "all 20 consume"' "$page" \
  && pass "earlier beat survived the second write" \
  || fail "second write clobbered the first beat"

# C1: an empty field deadlocks the beat -- the checker rejects the page and the
# agent cannot proceed. Refuse before writing, not after.
beat "s" "c" "" "fix" | "$UP" add-beat "$page" >/dev/null 2>&1
refused "$?" "add-beat refuses an empty broke"

printf '{"scenario":"s","committed":"c","broke":"b","correction":"f","note":"x"}' \
  | "$UP" add-beat "$page" >/dev/null 2>&1
refused "$?" "add-beat refuses an unknown field (likely a typoed key)"

printf 'not json' | "$UP" add-beat "$page" >/dev/null 2>&1
refused "$?" "add-beat refuses malformed stdin"

printf '' | "$UP" add-beat "$page" >/dev/null 2>&1
refused "$?" "add-beat refuses empty stdin"

# C2: a literal </script> closes the block early in the browser. The script
# escapes it so the agent never has to remember the rule.
beat "XSS sinks" 'I would strip <script>alert(1)</script>' "sanitizer bypassed" \
  "escape on output, not input" | "$UP" add-beat "$page" >/dev/null 2>&1
check "$?" "add-beat accepts a beat containing a literal </script>"
grep -q '<\\/script>' "$page" \
  && pass "</script> was escaped as <\\/script>" \
  || fail "</script> reached the page unescaped"
node "$HERE/check-page.mjs" "$page" >/dev/null 2>&1
check "$?" "page still passes the checker after the </script> beat"

# --- add-concept ------------------------------------------------------
concept='{"title":"Partition count caps consumer parallelism","mechanism":"m","whyIntuitionFails":"w","boundary":"b"}'
printf '%s' "$concept" | "$UP" add-concept "$page" >/dev/null 2>&1
check "$?" "add-concept accepts a complete card"

printf '%s' "$concept" | "$UP" add-concept "$page" >"$TMP/out" 2>&1
grep -q "replaced" "$TMP/out" \
  && pass "re-adding the same title replaces rather than duplicates" \
  || fail "duplicate title was not replaced: $(cat "$TMP/out")"

printf '{"title":"t","mechanism":"m","whyIntuitionFails":"w","boundary":"b","diagram":""}' \
  | "$UP" add-concept "$page" >/dev/null 2>&1
refused "$?" "add-concept refuses an empty diagram (checker rejects it)"

printf '{"title":"t","mechanism":"m","whyIntuitionFails":"w","boundary":"b","diagram":"boxes A --> B"}' \
  | "$UP" add-concept "$page" >/dev/null 2>&1
refused "$?" "add-concept refuses an unknown mermaid graph type"

printf '{"title":"t2","mechanism":"m","whyIntuitionFails":"w","boundary":"b","diagram":"flowchart LR\\n  A --> B"}' \
  | "$UP" add-concept "$page" >/dev/null 2>&1
check "$?" "add-concept accepts a valid flowchart"

# --- finalize preconditions -------------------------------------------
# Order matters: quiz first, and it must carry a fromYourSession question.
"$UP" finalize "$page" >/dev/null 2>&1
refused "$?" "finalize refuses a page with no quiz"

q_opts='[{"text":"a","correct":true,"why":"w"},{"text":"b","correct":false,"why":"w"}]'
mkquiz() {
  n="$1"; from="$2"
  printf '['
  i=0
  while [ "$i" -lt "$n" ]; do
    [ "$i" -gt 0 ] && printf ','
    if [ "$i" = "0" ] && [ "$from" = "yes" ]; then
      printf '{"q":"q%s","fromYourSession":true,"options":%s}' "$i" "$q_opts"
    else
      printf '{"q":"q%s","options":%s}' "$i" "$q_opts"
    fi
    i=$((i + 1))
  done
  printf ']'
}

printf '[{"q":"q","options":[{"text":"a","correct":true,"why":"w"}]}]' \
  | "$UP" set-quiz "$page" >/dev/null 2>&1
refused "$?" "set-quiz refuses a question with one option"

printf '[{"q":"q","options":[{"text":"a","correct":true,"why":"w"},{"text":"b","correct":true,"why":"w"}]}]' \
  | "$UP" set-quiz "$page" >/dev/null 2>&1
refused "$?" "set-quiz refuses two correct options"

printf '[{"q":"q","options":[{"text":"a","correct":true,"why":"w"},{"text":"b","correct":false,"why":""}]}]' \
  | "$UP" set-quiz "$page" >/dev/null 2>&1
refused "$?" "set-quiz refuses a distractor with no why"

mkquiz 6 no | "$UP" set-quiz "$page" >/dev/null 2>&1
check "$?" "set-quiz accepts 6 well-formed questions"

"$UP" finalize "$page" >/dev/null 2>&1
refused "$?" "finalize refuses a quiz with no fromYourSession question"

mkquiz 5 yes | "$UP" set-quiz "$page" >/dev/null 2>&1
check "$?" "set-quiz accepts a short quiz (parking is still legal)"
"$UP" finalize "$page" >/dev/null 2>&1
refused "$?" "finalize refuses fewer than 6 questions"

mkquiz 6 yes | "$UP" set-quiz "$page" >/dev/null 2>&1
"$UP" finalize "$page" >/dev/null 2>&1
check "$?" "finalize accepts a complete page"

grep -q "DRILL_RELOAD" "$page" \
  && fail "reload block survived finalize" \
  || pass "reload block stripped"
grep -q '"status": "final"' "$page" \
  && pass "status flipped to final" \
  || fail "status not flipped to final"
node "$HERE/check-page.mjs" "$page" >/dev/null 2>&1
check "$?" "finalized page passes the checker"

# --- finalize is gated on completed beats -----------------------------
# "Not walked — " entries come from `next` and must not count toward the two
# beats a quiz needs, or the page owes questions there is no material for.
page2="$("$HERE/new-session.sh" "Parked Session" 2>/dev/null)"
beat "s1" "c1" "b1" "f1" | "$UP" add-beat "$page2" >/dev/null 2>&1
beat "s2" "c2" "Not walked — would have stalled" "Not walked — cap is per group" \
  | "$UP" add-beat "$page2" >/dev/null 2>&1
mkquiz 6 yes | "$UP" set-quiz "$page2" >/dev/null 2>&1
"$UP" finalize "$page2" >/dev/null 2>&1
refused "$?" "finalize does not count 'Not walked — ' entries as completed beats"

# A page of its own for the field-rule cases below, so the assertions above
# keep their page in the state they left it in.
page3="$("$HERE/new-session.sh" "Field Rules" 2>/dev/null)"

# --- field rules are enforced here, not in a doc the agent has to read -------
# The page spec used to carry these rules and cost 7k of resident context to
# say them. The script is the enforcement point; making it the documentation
# point means the rule arrives exactly when it is broken.
beat "s" "c" "" "fix" | "$UP" add-beat "$page3" >"$TMP/err" 2>&1
grep -qi "specific failure" "$TMP/err" \
  && pass "empty broke is refused with the rule, not just the field name" \
  || fail "refusal did not state the rule: $(cat "$TMP/err")"

beat "s" "c" "b" "" | "$UP" add-beat "$page3" >"$TMP/err" 2>&1
grep -qi "useful cold" "$TMP/err" \
  && pass "empty correction is refused with the rule" \
  || fail "refusal did not state the rule: $(cat "$TMP/err")"

printf '{"title":"t","mechanism":"","whyIntuitionFails":"w","boundary":"b"}' \
  | "$UP" add-concept "$page3" >"$TMP/err" 2>&1
grep -qi "how it actually works" "$TMP/err" \
  && pass "empty mechanism is refused with the rule" \
  || fail "refusal did not state the rule: $(cat "$TMP/err")"

printf '{"title":"t","mechanism":"m","whyIntuitionFails":"w","boundary":""}' \
  | "$UP" add-concept "$page3" >"$TMP/err" 2>&1
grep -qi "stops working" "$TMP/err" \
  && pass "empty boundary is refused with the rule" \
  || fail "refusal did not state the rule: $(cat "$TMP/err")"

# --- an unwalked beat is unwalked in both fields ------------------------------
# `next` mid-beat prefixes both broke and correction. Prefixing only one dresses
# a failure you never walked up as one you did, which is the one thing the
# timeline must never do.
beat "s" "c" "Not walked — would have stalled" "cap is per group" \
  | "$UP" add-beat "$page3" >"$TMP/err" 2>&1
refused "$?" "add-beat refuses a half-prefixed 'Not walked — ' beat"
grep -qi "Not walked" "$TMP/err" \
  && pass "the refusal names the prefix rule" \
  || fail "refusal did not name the prefix: $(cat "$TMP/err")"

beat "s" "c" "Not walked — would have stalled" "Not walked — cap is per group" \
  | "$UP" add-beat "$page3" >/dev/null 2>&1
check "$?" "add-beat accepts a beat prefixed in both fields"

# --- finalize owes the user a reference layer --------------------------------
# Concept cards are authored at close-out now, not during the drill, so an
# empty concepts array means close-out skipped the step rather than that the
# session had no concepts.
beat "s1" "c1" "b1" "f1" | "$UP" add-beat "$page3" >/dev/null 2>&1
beat "s2" "c2" "b2" "f2" | "$UP" add-beat "$page3" >/dev/null 2>&1
mkquiz 6 yes | "$UP" set-quiz "$page3" >/dev/null 2>&1
"$UP" finalize "$page3" >"$TMP/err" 2>&1
refused "$?" "finalize refuses a page with no concept cards"
grep -qi "concept card" "$TMP/err" \
  && pass "the refusal names the missing cards" \
  || fail "refusal did not name the cards: $(cat "$TMP/err")"

printf '%s' "$concept" | "$UP" add-concept "$page3" >/dev/null 2>&1
"$UP" finalize "$page3" >/dev/null 2>&1
check "$?" "finalize accepts once the cards are written"

# --- show stays compact ------------------------------------------------
"$UP" show "$page" >"$TMP/show" 2>&1
check "$?" "show exits 0"
grep -q "status: final" "$TMP/show" \
  && pass "show reports status" \
  || fail "show did not report status"
show_bytes="$(wc -c < "$TMP/show")"
page_bytes="$(wc -c < "$page")"
[ "$show_bytes" -lt "$page_bytes" ] \
  && pass "show ($show_bytes B) is smaller than the page ($page_bytes B)" \
  || fail "show is not smaller than reading the page outright"

# --- missing page -----------------------------------------------------
beat "s" "c" "b" "f" | "$UP" add-beat "$TMP/nope.html" >/dev/null 2>&1
refused "$?" "add-beat fails cleanly on a missing page"

echo
if [ "$fails" -eq 0 ]; then
  echo "PASS (update-page)"
  exit 0
fi
echo "$fails failure(s)"
exit 1
