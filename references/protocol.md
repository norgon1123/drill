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

Before the first scenario:

- Look up anything version- or tool-specific. Defaults change between major
  versions and a wrong default is exactly the kind of thing an interviewer
  catches. Check the real docs.
- Where the user's supplied material contradicts the documentation, do not
  silently pick a side — that contradiction is itself a teaching beat. Raise it
  when the relevant concept comes up.
- Build a private **spine** of 3–6 concepts, ordered so each failure sets up the
  next. **Do not show the spine to the user.** Naming what they're about to
  learn pre-empts the discovery the whole method depends on.

A good spine concept has a failure mode that is: concrete, numeric, and
counter-intuitive to someone who has read about the topic but not run it.

## 3. Scaffold the page

```bash
~/.claude/skills/drill/scripts/new-session.sh "<topic>"
```

Capture the printed path — that is the page you update all session. Tell the
user where it is and that it live-reloads, once, at the start:

> "Page is at `<path>` — open it now, it refreshes itself as we go."

## 4. Cold open

Read `$DRILL_ROOT/_weaknesses.md` if it exists. Pick 2–3 unchecked entries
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

**Handling a stall.** Drop a rung. If the user stalls twice on the same rung,
you are on the wrong rung — drop again rather than repeating yourself.

**Handling `next`.** Move to the next spine concept, even mid-beat. Log whatever
was reached to the timeline.

## 6. Update the page

At the **end of each concept beat** — not every message, and not mid-beat.

Rewrite only the `<script id="session-data" type="application/json">` block in
`session.html`. Leave the rest of the file untouched. See
`references/page-spec.md` for the schema and the authoring rules.

After each write:

```bash
node ~/.claude/skills/drill/scripts/check-page.mjs "<path-to-session.html>"
```

If it fails, fix the JSON before continuing the drill. Never leave the page in a
failing state across a beat.

## 6b. Resuming an interrupted session

A session can be cut short by a context reset or a closed terminal. The session
directory is the recovery point — everything needed to resume is on disk.

When the user asks to pick up a drill, or names a topic that already has a
directory for today:

1. Find it: `ls "$DRILL_ROOT" | grep -i <slug>`.
2. Read `session.html`'s `session-data` block. The `timeline` tells you which
   beats completed and, critically, **what the user already got wrong** — do not
   re-drill a concept they already broke through.
3. Read `notes.md` if it exists (it only will if the session was closed out
   before — in that case the user is re-drilling, so write a *new* session
   directory rather than reopening the old one).
4. Rebuild the spine from `concepts`, and continue at the next concept.
5. Say what you're resuming from in one line, then go straight to the next
   scenario. Do not recap the session — the page is the recap.

If `status` is already `"final"`, the session is finished. Start a fresh one.

## 7. Close-out

On `done`:

1. **Write the quiz.** 6–10 questions, authored per `references/page-spec.md`.
   At least one must carry `fromYourSession: true` and be built from a
   misconception the user actually held today.
2. **Flip `status` to `"final"`.**
3. **Strip the reload script** — delete the entire trailing
   `<script>` block containing the `DRILL_RELOAD` marker, including its tags.
   `check-page.mjs` enforces this.
4. **Run the checker.** It applies the `final`-only assertions (≥6 questions,
   at least one `fromYourSession`). It must pass.
5. **Write `notes.md`** in the session directory (format below).
6. **Append to `_weaknesses.md`** (format below).
7. Tell the user the page is final and where it is. Do not summarize the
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

Lives at `$DRILL_ROOT/_weaknesses.md`. Append-only; never rewrite history.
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
