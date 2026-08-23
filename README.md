# drill

A [Claude Code](https://claude.com/claude-code) skill for failure-first interview
prep. You commit to an answer, the agent runs your answer forward until it
breaks, and then walks you to the mechanism that governs the problem — instead of
telling you the answer up front. Every session leaves behind a self-contained
HTML page: your own wrong answers, reference cards with mermaid diagrams, and a
scored quiz drawn from what you actually missed.

Invoke it with `/drill`, or just say "drill me on Kafka consumer groups".

## The method

Per concept, one loop:

```
SCENARIO     concrete and numeric; forces a choice
COMMIT       you stake a position — the drill does not proceed without one
CONSEQUENCE  your choice runs forward to where it breaks, in specifics:
             what saturates, what climbs, at what hour, what pages
EXTRACT      a 5-rung hint ladder pulls the mechanism out of you
CONTRAST     the correct approach, explained against the failure just walked
BOUNDARY     where the correct approach itself stops working
```

Get it right and the scenario escalates — 10x the scale, partition the network,
move it to 3am — until your answer *is* wrong. You learn the boundary rather
than the answer.

Escape hatches, any time: `I don't know` (more help, no penalty), `just tell me`
(skip to the reveal), `next` (move on), `done` (close out).

The rules the agent runs under live in [`SKILL.md`](SKILL.md) — never reveal on
the first probe, never bluff an unverified version- or API-specific claim, never
teach a scenario you haven't committed to, never argue against a strawman you
didn't pick.

## Install

Requires bash, `python3` (scaffolding), and `node` (page checker). A browser is
all you need to read a finished page — mermaid is vendored, so pages work
offline and out of any sync folder.

```bash
git clone git@github.com:norgon1123/drill.git ~/projects/drill
ln -s ~/projects/drill ~/.claude/skills/drill
```

Personal skills live in `~/.claude/skills/`; symlinking keeps the checkout
somewhere you can commit from. For a single project instead, link it into
`.claude/skills/` in that repo.

## What a session produces

The scaffolder writes into a **drill root** — by default an Obsidian vault path,
falling back to `$PWD/Drills` when that isn't mounted:

```
Drills/
├── _assets/mermaid.min.js          # vendored once per root
├── _weaknesses.md                  # append-only ledger, cold-called next time
└── 2026-08-21-kafka-consumer-groups/
    ├── session.html                # the page — live-reloads while drilling
    └── notes.md                    # Obsidian-linkable summary
```

`session.html` renders itself from a single JSON block, so the agent only ever
rewrites that block. It carries three layers: the **timeline** (your commitments
in your own words, and exactly where each broke), **concept cards** (mechanism,
why intuition fails, boundary, optional mermaid diagram), and a **quiz** written
at close-out, where every distractor is a real misconception and at least one
question comes from a mistake you made that day.

Misses land in `_weaknesses.md` with the hint rung you reached — rung 4–5 means
genuinely unknown, rung 1–2 means recall failure, and those want different
re-drills. Future sessions cold-call the oldest unchecked entries first.

Sessions are resumable. A crashed or parked session is picked up from disk by
naming the topic again; a finished page is never reopened or overwritten — a
re-drill gets `-2`, then `-3`.

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `DRILL_ROOT` | `<vault>/Drills`, else `$PWD/Drills` | Where sessions are written |
| `DRILL_VAULT` | `~/Sync/Obsidian Vault/Interview Prep` | Vault probed for the default root |

The vault default is personal to this checkout's author; set `DRILL_ROOT` (or
`DRILL_VAULT`) in your environment to point drills at your own notes.

## Repo layout

| Path | What it is |
|---|---|
| `SKILL.md` | Non-negotiables, hint ladder, core loop, tone |
| `references/protocol.md` | Beat-by-beat session flow, resume, close-out, ledger formats |
| `references/page-spec.md` | Page JSON schema and authoring rules |
| `scripts/new-session.sh` | Scaffolds a session directory, seeds the page |
| `scripts/check-page.mjs` | Validates a page against the contract; run after every write |
| `assets/template.html` | Self-rendering page: cards, mermaid, scored quiz, live reload |
| `assets/mermaid.min.js` | Vendored mermaid 11.17.0 (MIT), for offline pages |

## Tests

```bash
bash scripts/test-skill-frontmatter.sh
bash scripts/test-new-session.sh
```

The second covers the parts that are easy to get quietly wrong: numbered
re-drills, finished pages left untouched, a literal `</script>` in session data,
and a clean failure when `python3` is missing.
