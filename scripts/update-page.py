#!/usr/bin/env python3
"""Splice a fragment into a session page's session-data block.

The agent emits only the new beat, card, or quiz -- never the whole document --
so page writes stay flat in cost instead of growing with the session. Every
subcommand reads its JSON fragment from stdin:

    update-page.py add-beat "<page>" <<'JSON'
    {"scenario": "...", "committed": "...", "broke": "...", "correction": "..."}
    JSON

Writes are atomic and validated before they land, so a live page in a browser
never sees a half-written or contract-breaking state.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

BLOCK = re.compile(
    r'(<script id="session-data" type="application/json">)([\s\S]*?)(</script>)'
)
RELOAD_BLOCK = re.compile(r'\n*<script>\n// DRILL_RELOAD[\s\S]*?\n</script>\n?')

# What each field is for, in the words the agent needs at the moment it gets one
# wrong. These used to live in references/page-spec.md, which cost 7k of resident
# context all session to state rules needed at the instant a write is refused.
# The script was already the enforcement point; it is the documentation point
# now too, and the spec is read only by the close-out subagent.
BEAT_RULES = {
    "scenario": "the setup with its numbers intact — keep it to the key, not a "
                "restatement of what you already said in chat",
    "committed": "the user's own words, near-verbatim; do not clean it up or "
                 "restate it more correctly than they said it",
    "broke": "the specific failure, not the category — \"8 consumers idle, "
             "throughput flat\" beats \"it doesn't scale\"",
    "correction": "the mechanism in one line, phrased to be useful cold",
}
CONCEPT_RULES = {
    "title": "a claim, not a topic — \"Partition count caps consumer "
             "parallelism\", not \"Partitions\"",
    "mechanism": "how it actually works, one or two sentences",
    "whyIntuitionFails": "the specific wrong mental model, named; this is the "
                         "field that makes the correct answer stick",
    "boundary": "where the correct approach itself stops working — every "
                "concept has one",
}
BEAT_FIELDS = tuple(BEAT_RULES)
CONCEPT_FIELDS = tuple(CONCEPT_RULES)
UNWALKED = "Not walked \u2014 "
MERMAID_TYPES = {
    "flowchart", "graph", "sequenceDiagram", "stateDiagram", "stateDiagram-v2",
    "classDiagram", "erDiagram", "journey", "gantt", "pie", "timeline",
}


def die(msg):
    print(f"update-page.py: {msg}", file=sys.stderr)
    sys.exit(1)


def read_page(path):
    try:
        html = open(path, encoding="utf-8").read()
    except OSError as e:
        die(f"cannot read {path}: {e}")
    m = BLOCK.search(html)
    if not m:
        die(f"{path} has no session-data block")
    try:
        data = json.loads(m.group(2))
    except json.JSONDecodeError as e:
        die(f"session-data in {path} is not valid JSON: {e}")
    return html, data


def dump(data):
    # JSON does not escape "/", so a literal </script> in any string would close
    # the block early and break the page in the browser. "\/" reads back as "/",
    # so the user still sees </script>. Doing it here means the agent never has
    # to remember the rule.
    return json.dumps(data, indent=2, ensure_ascii=False).replace("</", "<\\/")


def write_page(path, html, data):
    new = BLOCK.sub(
        lambda m: m.group(1) + "\n" + dump(data) + "\n" + m.group(3), html, count=1
    )
    d = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=d, suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(new)
        shutil.copymode(path, tmp)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def stdin_json(what):
    raw = sys.stdin.read()
    if not raw.strip():
        die(f"expected {what} as JSON on stdin, got nothing")
    try:
        return json.loads(raw)
    except json.JSONDecodeError as e:
        die(f"stdin is not valid JSON: {e}")


def require_strings(obj, rules, label):
    if not isinstance(obj, dict):
        die(f"{label} must be a JSON object, got {type(obj).__name__}")
    missing = [k for k in rules if not str(obj.get(k, "")).strip()]
    if missing:
        die(f"{label} needs a non-empty {', '.join(missing)}\n" + "\n".join(
            f"  {k}: {rules[k]}" for k in missing))


def reject_unknown(obj, allowed, label):
    extra = [k for k in obj if k not in allowed]
    if extra:
        die(f"{label} has unknown field(s): {', '.join(extra)}")


def run_checker(path):
    """Run check-page.mjs so a bad write is caught here, not a beat later."""
    checker = os.path.join(os.path.dirname(os.path.abspath(__file__)), "check-page.mjs")
    if not shutil.which("node") or not os.path.exists(checker):
        return
    r = subprocess.run(["node", checker, path], capture_output=True, text=True)
    if r.returncode != 0:
        # Print the whole report: the page is already written at this point and
        # the agent needs to see which assertion broke.
        sys.stdout.write(r.stdout)
        sys.stderr.write(r.stderr)
        die("page failed the checker after this write")


def cmd_add_beat(args):
    html, data = read_page(args.page)
    beat = stdin_json("a timeline beat")
    reject_unknown(beat, BEAT_FIELDS, "beat")
    require_strings(beat, BEAT_RULES, "beat")
    # `next` cuts a beat short before the failure is walked, and the protocol
    # prefixes both broke and correction to say so. Prefixing one and not the
    # other dresses an unwalked failure up as one you walked, which is the one
    # thing the timeline must never do -- and it silently miscounts at finalize,
    # where the prefix is what separates a completed beat from an abandoned one.
    flagged = [k for k in ("broke", "correction") if beat[k].startswith(UNWALKED)]
    if len(flagged) == 1:
        other = "correction" if flagged[0] == "broke" else "broke"
        die(f'only {flagged[0]} carries the "{UNWALKED}" prefix. A beat cut '
            f"short by `next` was not walked in either field: prefix {other} "
            "too, saying in one line what would have happened. If you did walk "
            f"the failure, drop the prefix from {flagged[0]}.")
    data.setdefault("timeline", []).append({k: beat[k] for k in BEAT_FIELDS})
    write_page(args.page, html, data)
    run_checker(args.page)
    n = len(data["timeline"])
    print(f"ok: timeline now {n} entr{'y' if n == 1 else 'ies'}")


def cmd_add_concept(args):
    html, data = read_page(args.page)
    c = stdin_json("a concept card")
    reject_unknown(c, CONCEPT_FIELDS + ("diagram",), "concept")
    require_strings(c, CONCEPT_RULES, "concept")
    card = {k: c[k] for k in CONCEPT_FIELDS}
    if "diagram" in c:
        # "" passes the renderer but fails the checker, and an unknown graph
        # type renders as raw source. Catch both before the page is touched.
        diagram = str(c["diagram"]).strip()
        if not diagram:
            die('omit the "diagram" key entirely rather than setting it empty')
        head = diagram.split()[0].split("\n")[0]
        if head not in MERMAID_TYPES:
            die(f'diagram must start with a mermaid graph type, got "{head}"')
        card["diagram"] = c["diagram"]
    concepts = data.setdefault("concepts", [])
    # Same title means the card is being rewritten, not duplicated.
    for i, existing in enumerate(concepts):
        if existing.get("title") == card["title"]:
            concepts[i] = card
            verb = "replaced"
            break
    else:
        concepts.append(card)
        verb = "added"
    write_page(args.page, html, data)
    run_checker(args.page)
    print(f"ok: concept {verb}; {len(concepts)} card(s)")


def cmd_set_quiz(args):
    html, data = read_page(args.page)
    quiz = stdin_json("a quiz array")
    if not isinstance(quiz, list):
        die("quiz must be a JSON array of questions")
    for i, q in enumerate(quiz):
        if not isinstance(q, dict) or not str(q.get("q", "")).strip():
            die(f"quiz[{i}] needs a non-empty q")
        opts = q.get("options")
        if not isinstance(opts, list) or len(opts) < 2:
            die(f"quiz[{i}] needs at least 2 options")
        if sum(1 for o in opts if o.get("correct") is True) != 1:
            die(f"quiz[{i}] needs exactly one option with correct: true")
        for j, o in enumerate(opts):
            if not str(o.get("text", "")).strip():
                die(f"quiz[{i}].options[{j}] needs a non-empty text")
            if not str(o.get("why", "")).strip():
                die(f"quiz[{i}].options[{j}] needs a why — every distractor "
                    "explains the thinking that leads to it")
    data["quiz"] = quiz
    write_page(args.page, html, data)
    run_checker(args.page)
    n = sum(1 for q in quiz if q.get("fromYourSession") is True)
    print(f"ok: quiz set — {len(quiz)} question(s), {n} from this session")


def cmd_finalize(args):
    html, data = read_page(args.page)
    beats = [
        t for t in data.get("timeline", [])
        if not str(t.get("broke", "")).startswith(UNWALKED)
    ]
    if len(beats) < 2:
        die(f"only {len(beats)} completed beat(s) — park the session instead "
            "of finalizing it (protocol §7)")
    # Cards are authored at close-out from the timeline, not during the drill,
    # so an empty concepts array means close-out skipped the step -- not that
    # the session had nothing to say. A final page with no reference layer is
    # the artifact the user re-reads in three weeks, missing.
    if not data.get("concepts"):
        die("no concept card on the page — close-out authors one per spine "
            "concept from the timeline before finalizing (add-concept)")
    quiz = data.get("quiz", [])
    if len(quiz) < 6:
        die(f"final pages need at least 6 quiz questions, got {len(quiz)}; "
            "run set-quiz first")
    if not any(q.get("fromYourSession") is True for q in quiz):
        die("no quiz question is marked fromYourSession — a final page owes the "
            "user at least one drawn from a real miss")
    data["status"] = "final"
    html, n = RELOAD_BLOCK.subn("\n", html)
    if n != 1 and "DRILL_RELOAD" in html:
        die("could not strip the DRILL_RELOAD block; remove it by hand")
    write_page(args.page, html, data)
    run_checker(args.page)
    print("ok: page finalized, reload timer stripped")


def cmd_show(args):
    _, data = read_page(args.page)
    if args.full:
        print(json.dumps(data, indent=2, ensure_ascii=False))
        return
    # The resume path (protocol §6b) needs shape, not prose: which concepts are
    # covered and what the user already broke. Dumping the whole page back into
    # context is exactly what this script exists to avoid.
    print(f"status: {data.get('status')}")
    print(f"topic:  {data.get('topic')}  ({data.get('sessionId')})")
    for i, t in enumerate(data.get("timeline", [])):
        print(f"beat[{i}]: {t.get('correction', '')[:100]}")
        print(f"          committed: {t.get('committed', '')[:80]}")
    for i, c in enumerate(data.get("concepts", [])):
        print(f"card[{i}]: {c.get('title', '')}")
    print(f"quiz: {len(data.get('quiz', []))} question(s)")


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = p.add_subparsers(dest="cmd", required=True)
    for name, fn, helptext in (
        ("add-beat", cmd_add_beat,
         "append one timeline beat (JSON object on stdin)"),
        ("add-concept", cmd_add_concept,
         "add or replace one concept card (JSON object on stdin)"),
        ("set-quiz", cmd_set_quiz, "replace the quiz (JSON array on stdin)"),
        ("finalize", cmd_finalize,
         "flip status to final and strip the reload timer"),
        ("show", cmd_show, "print a compact summary of the page's session-data"),
    ):
        s = sub.add_parser(name, help=helptext)
        s.add_argument("page", help="path to session.html")
        if name == "show":
            s.add_argument("--full", action="store_true",
                           help="print the raw JSON")
        s.set_defaults(func=fn)
    args = p.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
