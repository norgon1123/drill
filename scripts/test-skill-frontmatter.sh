#!/usr/bin/env bash
# Validates SKILL.md frontmatter meets Claude Code's skill contract.
set -uo pipefail

SKILL_MD="$(cd "$(dirname "$0")/.." && pwd)/SKILL.md"
fails=0

fail() { echo "FAIL: $1"; fails=$((fails + 1)); }
pass() { echo "ok: $1"; }

[ -f "$SKILL_MD" ] || { echo "FAIL: SKILL.md not found at $SKILL_MD"; exit 1; }

# Frontmatter must be the first thing in the file, delimited by ---
head -n 1 "$SKILL_MD" | grep -qx -- '---' \
  && pass "opens with frontmatter delimiter" \
  || fail "SKILL.md must start with '---' on line 1"

fm="$(awk 'NR==1 && $0=="---"{inside=1; next} inside && $0=="---"{exit} inside{print}' "$SKILL_MD")"

echo "$fm" | grep -qE '^name: drill$' \
  && pass "name is drill" \
  || fail "frontmatter needs exactly 'name: drill'"

desc="$(echo "$fm" | grep -E '^description: ' | sed 's/^description: //')"
[ -n "$desc" ] \
  && pass "description present" \
  || fail "frontmatter needs a description"

[ "${#desc}" -ge 80 ] \
  && pass "description is specific enough (${#desc} chars)" \
  || fail "description too short (${#desc} chars); it must say what the skill does AND when to use it"

# The description is what the model matches against. It must carry trigger language.
echo "$desc" | grep -qi 'drill' \
  && pass "description contains trigger word 'drill'" \
  || fail "description must contain the word 'drill'"

for d in references assets scripts; do
  [ -d "$(dirname "$SKILL_MD")/$d" ] \
    && pass "$d/ exists" \
    || fail "missing directory $d/"
done

echo
[ "$fails" -eq 0 ] && echo "PASS (frontmatter)" || echo "$fails failure(s)"
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
