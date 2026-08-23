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

# C1: the agent needs the resolved drill root to find the weakness ledger. It
# comes back on stderr so the path on stdout stays capturable on its own.
grep -q "^DRILL_ROOT=$DRILL_ROOT\$" "$TMP/err" \
  && pass "resolved DRILL_ROOT announced on stderr" \
  || fail "no DRILL_ROOT=<path> line on stderr"

printf '%s' "$out" | grep -q "DRILL_ROOT=" \
  && fail "DRILL_ROOT line leaked into stdout" \
  || pass "DRILL_ROOT line stayed off stdout"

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
# stat's mtime flag is spelled differently on BSD/macOS and GNU/Linux. GNU goes
# first: its -f means "filesystem", so BSD's spelling there prints a block of
# filesystem stats -- including a free-block count that changes between calls,
# which reads as a changed mtime.
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
before="$(mtime "$DRILL_ROOT/_assets/mermaid.min.js")"
"$HERE/new-session.sh" "Another Topic" >/dev/null 2>&1
after="$(mtime "$DRILL_ROOT/_assets/mermaid.min.js")"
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

# --- C2: a re-drill of a finished session gets its own numbered directory -----
# The live-session branch is the idempotency check above: still live, same path.
finalize() {
  python3 - "$1" <<'PYEOF'
import sys
p = sys.argv[1]
html = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(html.replace('"status": "live"', '"status": "final"', 1))
PYEOF
}

finalize "$out"
out3="$("$HERE/new-session.sh" "Kafka Consumer Groups!" 2>/dev/null)"
case "$out3" in
  */Drills/"$today"-kafka-consumer-groups-2/session.html)
    pass "re-drill of a final session creates the -2 sibling" ;;
  *) fail "expected a -2 sibling, got: $out3" ;;
esac

grep -q "SENTINEL" "$out" \
  && pass "the finished page is left exactly as it was" \
  || fail "re-drill modified the finished page"

grep -q "\"sessionId\": \"$today-kafka-consumer-groups-2\"" "$out3" \
  && pass "the sibling carries its own sessionId" \
  || fail "sibling sessionId not seeded"

out4="$("$HERE/new-session.sh" "Kafka Consumer Groups!" 2>/dev/null)"
[ "$out4" = "$out3" ] \
  && pass "a live sibling is resumed, not re-numbered again" \
  || fail "live sibling spawned another directory: $out4"

finalize "$out3"
out5="$("$HERE/new-session.sh" "Kafka Consumer Groups!" 2>/dev/null)"
case "$out5" in
  */Drills/"$today"-kafka-consumer-groups-3/session.html)
    pass "a second re-drill creates -3" ;;
  *) fail "expected a -3 sibling, got: $out5" ;;
esac

# --- I4: session content is not scanned by the page-shell assertions ----------
mkdir -p "$DRILL_ROOT/fixture-fetch"
cp "$out5" "$DRILL_ROOT/fixture-fetch/session.html"
python3 - "$DRILL_ROOT/fixture-fetch/session.html" <<'PYEOF'
import json, re, sys
p = sys.argv[1]
html = open(p, encoding="utf-8").read()
pat = re.compile(
    r'(<script id="session-data" type="application/json">)([\s\S]*?)(</script>)'
)
m = pat.search(html)
data = json.loads(m.group(2))
data["timeline"] = [{
    "scenario": "You call `fetch(url)` twice in one tick with `cache: 'no-store'`.",
    "committed": "Said the second fetch( call is served from the HTTP cache.",
    "broke": "Both calls hit origin; `no-store` opts the request out of the cache.",
    "correction": "Deduplication is a property of the cache, and `no-store` removes it.",
}]
html = pat.sub(
    lambda mm: mm.group(1) + "\n" + json.dumps(data, indent=2) + "\n" + mm.group(3),
    html,
    count=1,
)
open(p, "w", encoding="utf-8").write(html)
PYEOF
node "$HERE/check-page.mjs" "$DRILL_ROOT/fixture-fetch/session.html" >"$TMP/fetch_out" 2>&1
check "$?" "a timeline entry about fetch( still passes the checker"

# --- I5: a literal </script> in session-data is caught, with the fix named ----
mkdir -p "$DRILL_ROOT/fixture-script"
cp "$out5" "$DRILL_ROOT/fixture-script/session.html"
python3 - "$DRILL_ROOT/fixture-script/session.html" <<'PYEOF'
import re, sys
p = sys.argv[1]
html = open(p, encoding="utf-8").read()
bad = """{
  "sessionId": "x", "topic": "XSS sinks", "date": "2026-08-21", "status": "live",
  "timeline": [{"scenario": "The payload is </script><img onerror=...>.",
                "committed": "Said escaping < alone is enough.",
                "broke": "The script tag closed early and the img executed.",
                "correction": "Escape by context, not by character."}],
  "concepts": [], "quiz": []
}"""
pat = re.compile(
    r'(<script id="session-data" type="application/json">)([\s\S]*?)(</script>)'
)
html = pat.sub(lambda m: m.group(1) + "\n" + bad + "\n" + m.group(3), html, count=1)
open(p, "w", encoding="utf-8").write(html)
PYEOF
node "$HERE/check-page.mjs" "$DRILL_ROOT/fixture-script/session.html" >"$TMP/script_out" 2>&1
[ "$?" -ne 0 ] \
  && pass "a literal </script> in session-data is rejected" \
  || fail "literal </script> passed the checker"

grep -q "inside JSON strings write" "$TMP/script_out" \
  && pass "the </script> failure names the escaping fix" \
  || fail "no escaping hint in the </script> failure output"

# I5 round 2: the payload that actually shows up in an XSS drill carries a
# <script> *opening* tag before the closing one. Any scan that stops at the next
# opening tag never reaches the literal close, reports ok, and lets the raw
# "Unterminated string" through -- which is the message I5 exists to replace.
mkdir -p "$DRILL_ROOT/fixture-script-open"
cp "$out5" "$DRILL_ROOT/fixture-script-open/session.html"
python3 - "$DRILL_ROOT/fixture-script-open/session.html" <<'PYEOF'
import json, re, sys
p = sys.argv[1]
html = open(p, encoding="utf-8").read()
pat = re.compile(
    r'(<script id="session-data" type="application/json">)([\s\S]*?)(</script>)'
)
data = {
    "sessionId": "2026-08-21-xss-sinks", "topic": "XSS sinks",
    "date": "2026-08-21", "status": "live",
    "timeline": [{
        "scenario": "The payload is <script>alert(1)</script> in a comment field.",
        "committed": "Said stripping the string 'script' is enough.",
        "broke": "The filter is bypassed and the tag still executes.",
        "correction": "Escape by output context; never blocklist tag names.",
    }],
    "concepts": [], "quiz": [],
}
# json.dumps leaves < / > alone, so the literal </script> survives into the page.
body = json.dumps(data, indent=2)
assert "</script>" in body and "<script>" in body
html = pat.sub(lambda m: m.group(1) + "\n" + body + "\n" + m.group(3), html, count=1)
open(p, "w", encoding="utf-8").write(html)
PYEOF
node "$HERE/check-page.mjs" "$DRILL_ROOT/fixture-script-open/session.html" >"$TMP/script_open_out" 2>&1
[ "$?" -ne 0 ] \
  && pass "a </script> preceded by a <script> opening tag is still rejected" \
  || fail "a <script>...</script> payload passed the checker"

grep -q '^FAIL: no literal "</script>"' "$TMP/script_open_out" \
  && pass "the <script>-payload failure is reported as the escaping defect" \
  || fail "the <script> payload was not caught by the </script> assertion"

grep -q "Unterminated string" "$TMP/script_open_out" \
  && fail "the raw JSON parser message leaked instead of the escaping hint" \
  || pass "no raw Unterminated string message for a <script> payload"

# I5 round 2, second half: the same truncation leaked the JSON tail into the
# page shell, so session prose after the literal close could fire a shell
# assertion about the page's own machinery.
mkdir -p "$DRILL_ROOT/fixture-shell-leak"
cp "$out5" "$DRILL_ROOT/fixture-shell-leak/session.html"
python3 - "$DRILL_ROOT/fixture-shell-leak/session.html" <<'PYEOF'
import json, re, sys
p = sys.argv[1]
html = open(p, encoding="utf-8").read()
pat = re.compile(
    r'(<script id="session-data" type="application/json">)([\s\S]*?)(</script>)'
)
data = {
    "sessionId": "2026-08-21-xss-sinks", "topic": "XSS sinks",
    "date": "2026-08-21", "status": "live",
    "timeline": [{
        "scenario": "The payload is <script>alert(1)</script> in a comment field.",
        "committed": "Said the framework escapes it on render.",
        "broke": "The comment is injected with innerHTML, which does not escape.",
        "correction": "Never hand `fetch(` results straight to innerHTML.",
    }],
    "concepts": [], "quiz": [],
}
body = json.dumps(data, indent=2)
assert "</script>" in body and "fetch(" in body.split("</script>", 1)[1]
html = pat.sub(lambda m: m.group(1) + "\n" + body + "\n" + m.group(3), html, count=1)
open(p, "w", encoding="utf-8").write(html)
PYEOF
node "$HERE/check-page.mjs" "$DRILL_ROOT/fixture-shell-leak/session.html" >"$TMP/leak_out" 2>&1
grep -q "^FAIL: page makes no fetch" "$TMP/leak_out" \
  && fail "session prose after a truncation point fired the fetch() shell guard" \
  || pass "no fetch() shell failure from session prose after a <script> payload"

grep -q "^ok: page makes no fetch" "$TMP/leak_out" \
  && pass "the fetch() guard still runs against the shell" \
  || fail "the fetch() guard did not run at all"

# --- M14: a session directory without its _assets sibling has dead diagrams ---
mkdir -p "$TMP/orphan/$today-orphan"
cp "$out5" "$TMP/orphan/$today-orphan/session.html"
node "$HERE/check-page.mjs" "$TMP/orphan/$today-orphan/session.html" >"$TMP/orphan_out" 2>&1
[ "$?" -ne 0 ] \
  && pass "a page copied away from its _assets sibling fails" \
  || fail "missing mermaid sibling passed the checker"

grep -q "_assets sibling" "$TMP/orphan_out" \
  && pass "the failure names the missing _assets sibling" \
  || fail "unhelpful message for a missing mermaid sibling"

# --- M15: no python3 means no session directory left behind -------------------
mask="$TMP/mask"
mkdir -p "$mask"
for b in dirname date tr sed mkdir cp; do
  src="$(command -v "$b")" && ln -sf "$src" "$mask/$b"
done
env DRILL_ROOT="$TMP/nopython" PATH="$mask" \
  /bin/bash "$HERE/new-session.sh" "No Python Here" >/dev/null 2>"$TMP/nopy_err"
rc=$?
[ "$rc" -ne 0 ] \
  && pass "exits non-zero when python3 is missing" \
  || fail "should fail without python3"

[ ! -d "$TMP/nopython" ] \
  && pass "no directory created when python3 is missing" \
  || fail "orphaned session directory left behind"

grep -q "python3" "$TMP/nopy_err" \
  && pass "the failure names python3" \
  || fail "unclear message when python3 is missing"

echo
[ "$fails" -eq 0 ] && echo "PASS (new-session)" || echo "$fails failure(s)"
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
