#!/usr/bin/env bash
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fails=0
fail() { echo "FAIL: $1"; fails=$((fails + 1)); }
pass() { echo "ok: $1"; }
check() { if [ "$1" = "0" ]; then pass "$2"; else fail "$2"; fi; }

export DRILL_ROOT="$TMP/Drills"

out="$("$HERE/new-session.sh" "Kafka Consumer Groups!" 2>"$TMP/err")"
rc=$?
check "$rc" "exits 0"
[ -s "$TMP/err" ] && echo "  stderr: $(cat "$TMP/err")"

# stdout must be exactly one line: the path
lines="$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
[ "$lines" = "1" ] && pass "stdout is a single line" || fail "stdout must be only the path (got $lines lines)"

[ -f "$out" ] && pass "printed path exists" || fail "printed path does not exist: $out"

today="$(date +%F)"
case "$out" in
  */Drills/"$today"-kafka-consumer-groups/session.html)
    pass "slugged directory name: $today-kafka-consumer-groups" ;;
  *) fail "unexpected path: $out" ;;
esac

[ -f "$DRILL_ROOT/_assets/mermaid.min.js" ] \
  && pass "vendored mermaid copied to drill root" \
  || fail "missing $DRILL_ROOT/_assets/mermaid.min.js"

grep -q '"topic": "Kafka Consumer Groups!"' "$out" \
  && pass "topic seeded into session-data" \
  || fail "topic not seeded"

grep -q "\"date\": \"$today\"" "$out" \
  && pass "date seeded" \
  || fail "date not seeded"

grep -q "\"sessionId\": \"$today-kafka-consumer-groups\"" "$out" \
  && pass "sessionId seeded" \
  || fail "sessionId not seeded"

grep -q 'SESSION_ID\|"TOPIC"\|"DATE"' "$out" \
  && fail "template placeholders left unreplaced" \
  || pass "no placeholders remain"

node "$HERE/check-page.mjs" "$out" >/dev/null 2>&1
check "$?" "seeded page passes the page contract"

# idempotency: a second run must not clobber
echo "SENTINEL" >> "$out"
out2="$("$HERE/new-session.sh" "Kafka Consumer Groups!" 2>/dev/null)"
[ "$out2" = "$out" ] && pass "second run returns the same path" || fail "path changed on rerun"
grep -q "SENTINEL" "$out" \
  && pass "existing session.html not clobbered" \
  || fail "rerun overwrote an existing session"

# a second copy of mermaid must not be re-copied on every run (cheap check: mtime stable)
before="$(stat -f %m "$DRILL_ROOT/_assets/mermaid.min.js")"
"$HERE/new-session.sh" "Another Topic" >/dev/null 2>&1
after="$(stat -f %m "$DRILL_ROOT/_assets/mermaid.min.js")"
[ "$before" = "$after" ] && pass "mermaid not re-copied when present" || fail "mermaid re-copied unnecessarily"

# missing argument is an error, not a silent empty session
"$HERE/new-session.sh" >/dev/null 2>&1
[ "$?" -ne 0 ] && pass "errors when topic is missing" || fail "should exit non-zero with no topic"

# vault-absent fallback: no DRILL_ROOT, and DRILL_VAULT pointed at a path that
# does not exist. Must land in $PWD/Drills, with the notice on stderr only --
# stdout has to stay clean because the agent captures it as the page path.
fb_out="$(cd "$TMP" && env -u DRILL_ROOT DRILL_VAULT="$TMP/no-such-vault" \
  "$HERE/new-session.sh" "Fallback Topic" 2>"$TMP/fb_err")"

case "$fb_out" in
  "$TMP"/Drills/*-fallback-topic/session.html) pass "falls back to \$PWD/Drills" ;;
  *) fail "fallback path wrong: $fb_out" ;;
esac

grep -q "vault not found" "$TMP/fb_err" \
  && pass "fallback notice written to stderr" \
  || fail "no fallback notice on stderr"

printf '%s' "$fb_out" | grep -qi "note:" \
  && fail "fallback notice leaked into stdout" \
  || pass "stdout stayed clean (path only)"

# and with the vault present, it must NOT fall back
fb2="$(cd "$TMP" && env -u DRILL_ROOT DRILL_VAULT="$TMP/fake-vault" \
  sh -c 'mkdir -p "$DRILL_VAULT" && "$0" "Vault Present"' "$HERE/new-session.sh" 2>/dev/null)"
case "$fb2" in
  "$TMP"/fake-vault/Drills/*/session.html) pass "uses the vault when it exists" ;;
  *) fail "did not use present vault: $fb2" ;;
esac

echo
[ "$fails" -eq 0 ] && echo "PASS (new-session)" || echo "$fails failure(s)"
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
