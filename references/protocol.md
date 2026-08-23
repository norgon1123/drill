# Drill session protocol

Read at the start of every session. `SKILL.md` holds the non-negotiables and
the hint ladder — this file holds the flow.

## 1. Intake

Establish the topic. Ask for supplementary material only if the user has not
already offered it, and only once:

> "Anything I should read first — job description, your notes, docs?"

Read everything handed over before drilling. If the user hands over a job
description, derive the topic from what the role actually stresses, and say
which part you picked and why.

## 2. Ground yourself as the SME

Before the first scenario, dispatch the research subagent — the full brief is in
`~/.claude/skills/drill/references/research-brief.md`. It reads the docs so you
do not have to hold them; you get back verified facts, known traps, and a
proposed spine.

What the dispatch does not change:

- Anything the subagent marks **unverified** is unverified for you too. Say
  "I'm not certain of this" when it comes up. A subagent's confidence is not a
  source; non-negotiable #2 applies to secondhand claims exactly as it does to
  your own.
- Where the user's supplied material contradicts the documentation, do not
  silently pick a side — that contradiction is itself a teaching beat. Raise it
  when the relevant concept comes up.
- The spine is yours to edit — reorder it, cut a concept, replace one that does
  not fit what intake told you. **Do not show the spine to the user.** Naming
  what they're about to learn pre-empts the discovery the whole method depends
  on.

A good spine concept has a failure mode that is: concrete, numeric, and
counter-intuitive to someone who has read about the topic but not run it.

If a claim comes up mid-drill that the brief did not cover, dispatch a second
narrow research subagent for that claim alone. Do not guess, and do not start
reading docs into the drill's context.

## 3. Scaffold the page

```bash
~/.claude/skills/drill/scripts/new-session.sh "<topic>"
```

It prints two things, and you need both:

- **stdout** — the path to `session.html`. That is the page you update all
  session.
- **stderr** — a `DRILL_ROOT=<path>` line. That path is the **drill root**: the
  directory holding every session directory, the shared `_assets/`, and
  `_weaknesses.md`. Wherever this file writes `<drill-root>`, substitute it.

The drill root defaults to
`/Users/neilorgon/Sync/Obsidian Vault/Interview Prep/Drills`
and falls back to `$PWD/Drills` when that vault is not mounted, so read the
printed line rather than assuming which one you got.

Re-running the scaffolder for a topic already drilled today is safe and is the
right move after a crash: a session still `live` returns that same page, and a
session already `final` gets the next numbered directory — `<date>-<slug>-2`,
then `-3` — so a finished page is never reopened or overwritten.

Tell the user where the page is and that it live-reloads, once, at the start:

> "Page is at `<path>` — open it now, it refreshes itself as we go."

## 4. Cold open

Read `<drill-root>/_weaknesses.md` if it exists. Pick 2–3 unchecked entries
whose date is oldest — staleness is the selection criterion, not topic match.
Cold-call them before any new material:

> "Before we start — three weeks ago you had `X`. Same question, cold."

If the user nails a cold call, check its box in `_weaknesses.md` at close-out.
If they miss it again, leave it unchecked and add a line noting the repeat.

Skip this step entirely if the ledger is missing or has no unchecked entries.

## 5. The drill

Run the SCENARIO → COMMIT → CONSEQUENCE → EXTRACT → CONTRAST → BOUNDARY loop
from `SKILL.md`, once per spine concept.

**Writing a good scenario.** Concrete numbers, a real system shape, and a forced
choice. Not "how does X scale?" but "500k events/sec across 12 partitions, you
add 8 consumers — what happens to throughput? Commit."

**Running the consequence.** Specificity is what makes the failure land. Name
what saturates, what climbs, in what order, at what hour, and what the page
says. "It gets slow" teaches nothing; "day 3, 2am, autovacuum never catches up,
the index bloats, p99 crosses your SLO while the dashboard still shows green"
teaches the mechanism.

**Handling a stall.** Move up one rung, to more help. If the user stalls twice
on the same rung, you are on the wrong rung — move up again rather than
repeating yourself.

**Handling `next`.** Move to the next spine concept, even mid-beat. What you log
depends on whether the user had committed:

- **They committed** — log the beat, honestly. `scenario` and `committed` are
  real. Fill `broke` and `correction` in one line each, prefixed
  `Not walked — `, saying what *would* have happened. Never state an
  unwalked failure as though you walked it, and never leave either field empty:
  the checker rejects an empty `broke` or `correction`, so an empty field
  deadlocks the beat you were trying to preserve.
- **They had not committed** — log nothing. There is no answer of theirs to
  record, and inventing one contaminates the only personalized part of the page.

**Handling `just tell me`.** Go straight to rung 5 for the scenario in play, and
only that one. If they had committed, log the beat as a normal entry — you did
walk the failure. If they had not, log nothing and move on.

## 6. Update the page

At the **end of each concept beat** — not every message, and not mid-beat.

Write it with `update-page.py`, which splices your fragment into the page's
`session-data` block. You send only what is new:

```bash
python3 ~/.claude/skills/drill/scripts/update-page.py add-beat "<page>" <<'JSON'
{"scenario": "...", "committed": "...", "broke": "...", "correction": "..."}
JSON

python3 ~/.claude/skills/drill/scripts/update-page.py add-concept "<page>" <<'JSON'
{"title": "...", "mechanism": "...", "whyIntuitionFails": "...",
 "boundary": "...", "diagram": "flowchart LR\n  A --> B"}
JSON
```

See `~/.claude/skills/drill/references/page-spec.md` for what belongs in each
field — that has not changed, only how it gets there.

Three things this buys you, all of which used to be your problem:

- It runs the checker itself and refuses the write if the page would break, so
  there is no separate `check-page.mjs` step during the drill.
- It escapes a literal `</script>` for you. Write it plainly in your JSON.
- `add-concept` replaces a card with the same `title` instead of duplicating it,
  so revising a card is the same command as writing one.

**Never rewrite the `session-data` block by hand, and never read `session.html`
into your context to do it.** Re-emitting the whole page each beat grows
quadratically with the session and is the single largest avoidable draw on your
context. To see the page's current state, use `update-page.py show "<page>"` —
it prints a summary, not the document.

If the script refuses a write, fix the fragment and re-run it. Never leave the
page in a failing state across a beat.

## 6b. Resuming an interrupted session

A session can be cut short by a context reset, a closed terminal, or a `done`
that arrived too early to finalize (§7 parks those). The session directory is
the recovery point — everything needed to resume is on disk.

When the user asks to pick up a drill, or names a topic that already has a
directory for today:

1. Find it: `ls "<drill-root>" | grep -i <slug>`. If several match today's date,
   take the highest-numbered one — that is the most recent.
2. Run `update-page.py show "<page>"` and branch on `status`. Use `--full` only
   if the summary leaves you unable to continue — resuming needs the shape of
   what happened, not every word of it:
   - `"live"` — resume this page in place. A parked session is `live`, and it
     may already have a `notes.md`; that is expected, and you overwrite that
     file at close-out.
   - `"final"` — the session is finished. Run the scaffolder again; it hands you
     a fresh numbered directory to drill into. Never reopen a final page.
3. Resuming, read the `timeline`: it tells you which beats completed and,
   critically, **what the user already got wrong** — do not re-drill a concept
   they already broke through.
4. Rebuild the spine from `concepts`, and continue at the next concept.
5. Say what you're resuming from in one line, then go straight to the next
   scenario. Do not recap the session — the page is the recap.

## 7. Close-out

On `done`, first count the **completed beats**: timeline entries where the user
committed and you delivered the correction. Entries carrying the
`Not walked — ` prefix from §5 do not count.

### Fewer than 2 completed beats — park it, do not finalize

There is not enough material for an honest quiz, and a `final` page owes the
user 6 questions and at least one drawn from a real miss. Inventing those is
worse than not finalizing. So:

Do this inline — it is three short steps with no quiz to author, and dispatching
it would cost more than it saves.

1. Leave `status` as `"live"` and leave the reload block in place. There is
   nothing to write to the page; `update-page.py finalize` would refuse anyway,
   which is the safety net, not the instruction.
2. Write `notes.md` (format below) with whatever did land.
3. Append any misses to `<drill-root>/_weaknesses.md` (format below).
4. Tell the user in one line that the session is parked rather than finished,
   and that naming the topic again picks it up where it stopped. §6b resumes it.

Never pad the quiz or set `fromYourSession` on a question you did not draw from
a real miss just to satisfy the checker. Parking is the way out.

### Two or more completed beats — finalize

Dispatch the close-out subagent. The full brief is in
`~/.claude/skills/drill/references/closeout-brief.md`; it authors the quiz, runs
`update-page.py set-quiz` and `finalize`, writes `notes.md`, and appends to the
ledger. Its entire input is on disk, which is why it can be dispatched at the
one point in the session where your context is worst.

**One thing is not on disk and you must pass it in: the hint rung the user
reached on each miss.** The ledger is useless without it — rung 4–5 means
genuinely unknown, rung 1–2 means recall failure, and those want different
re-drills. Pass the cold-call results from §4 too, so the subagent knows which
existing boxes to check.

When it returns anything but `PASS`, fix the page before telling the user it is
done. Then tell them the page is final and where it is. Do not summarize the
session in chat — the page is the summary.

### `notes.md` format

Obsidian-linkable, so the session shows up in the vault's existing queries.

```markdown
---
title: Drill — <topic>
date: <YYYY-MM-DD>
tags:
  - interview-prep
  - drill
---

# Drill — <topic>

[Open the session page](./session.html)

## What broke

- **<concept>** — <the misconception, in one line>

## What to remember

- <the mechanism, in one line, phrased so it's useful cold>
```

### `_weaknesses.md` format

Lives at `<drill-root>/_weaknesses.md`. Append-only; never rewrite history.
Create it with the `# Weakness ledger` heading if absent.

```markdown
# Weakness ledger

Unchecked entries get cold-called at the start of future sessions, oldest first.

## 2026-08-21 — Kafka consumer groups

- [ ] **Partition count caps consumer parallelism** — expected adding consumers
      past the partition count to add throughput. Reached rung 3.
- [x] **Rebalance protocol defaults** — cold-called from 2026-07-30, got it.
```

One entry per concept the user missed. Record the misconception, not the topic —
"got partitions wrong" is useless in three weeks; "expected consumers past the
partition count to add throughput" is a question you can ask cold. Record the
ladder rung reached: rung 4 or 5 means it was genuinely unknown, rung 1 or 2
means it was recall failure, and those want different re-drills.
