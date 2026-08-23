# Drill page spec

How to fill in `session.html`. **This file is for the close-out subagent**,
which authors the concept cards and the quiz with a fresh context and can afford
to read it. The drilling agent does not read it: it writes only beats, and
`update-page.py` states each field's rule at the moment a write breaks it.

## The one rule

**You never edit `session.html` yourself.** Every write goes through
`scripts/update-page.py`, which splices your fragment into the
`<script id="session-data" type="application/json">` block, validates the
result, and runs the checker before it returns:

```bash
python3 ~/.claude/skills/drill/scripts/update-page.py add-beat     "<page>"  # one beat
python3 ~/.claude/skills/drill/scripts/update-page.py add-concept  "<page>"  # one card
python3 ~/.claude/skills/drill/scripts/update-page.py set-quiz     "<page>"  # the quiz
python3 ~/.claude/skills/drill/scripts/update-page.py finalize     "<page>"  # close-out
python3 ~/.claude/skills/drill/scripts/update-page.py show         "<page>"  # read it back
```

Each write subcommand takes its JSON on stdin — send a heredoc quoted `<<'JSON'`
so the shell leaves your content alone. Send only what is new: the script keeps
everything already on the page. Re-emitting the whole document each beat is
what this exists to prevent.

The rest of the page is not yours. Never hand-write HTML, never touch the CSS or
the renderer. `finalize` handles the one structural edit the page ever needs —
deleting the trailing `DRILL_RELOAD` script block at close-out.

Everything below describes what belongs in the fields. The schema is unchanged;
only the delivery is.

## Schema

```json
{
  "sessionId": "2026-08-21-kafka-consumer-groups",
  "topic": "Kafka consumer groups",
  "date": "2026-08-21",
  "status": "live",
  "timeline": [
    { "scenario": "...", "committed": "...", "broke": "...", "correction": "..." }
  ],
  "concepts": [
    { "title": "...", "mechanism": "...", "whyIntuitionFails": "...",
      "boundary": "...", "diagram": "flowchart LR\n  A --> B" }
  ],
  "quiz": [
    { "q": "...", "fromYourSession": true,
      "options": [ { "text": "...", "correct": false, "why": "..." },
                   { "text": "...", "correct": true, "why": "..." } ] }
  ]
}
```

`sessionId`, `topic`, and `date` are seeded by the scaffolder — do not change
them. `status` flips `live` → `final` exactly once, at close-out.

Text fields support `` `backticks` `` for inline code. The renderer escapes
everything else, so no HTML reaches the page.

A literal `</script>` inside a string would close the session-data block early —
JSON does not escape `/`, so the browser would dump the rest of the JSON onto
the page as text. `update-page.py` rewrites it to `<\/script>` on the way in,
which JSON reads back as `/`, so the user still sees `</script>`. Write it
plainly and let the script handle it. This comes up the moment the topic is CSP,
XSS sinks, or HTML templating.

## timeline — the personalized spine

One entry per beat, appended as it completes. This is the part of the page that
no generic reference could give the user, so it carries the most weight.

- `scenario` — the setup's key, with its numbers intact. Not a restatement of
  what was already said in chat; the beat is a stub, four one-line fields.
- `committed` — **the user's own words**, near-verbatim. Do not clean it up or
  restate it more correctly than they said it. Seeing what they actually said is
  the point.
- `broke` — the specific failure, not the category. "8 consumers idle,
  throughput flat" beats "it doesn't scale".
- `correction` — the mechanism in one line, phrased to be useful cold.

If they got it right and you escalated until it broke, the entry records the
*escalated* scenario and where their choice finally gave out.

If `next` cut the beat short, the entry still carries all four fields — the
checker rejects an empty one. `scenario` and `committed` are real; write `broke`
and `correction` in one line each, prefixed `Not walked — `, saying what would
have happened. Never dress an unwalked failure up as one you walked. If the user
never committed, write no entry at all — there is nothing of theirs to record.

## concepts — the reference layer

One card per spine concept, **authored at close-out**, from the timeline, in the
same read that produces the quiz. They are not written during the drill: their
three long fields restate prose the drilling agent had just written in chat, and
paying for that twice was a third of its page-write cost. Written to be re-read
in three weeks with no memory of the conversation.

`finalize` refuses a page with no cards, so a close-out that skips this step
fails loudly rather than shipping a page with no reference layer.

- `title` — a claim, not a topic. "Partition count caps consumer parallelism",
  not "Partitions".
- `mechanism` — how it actually works, one or two sentences.
- `whyIntuitionFails` — the specific wrong mental model, named. This is the
  highest-value field on the page; it is what makes the correct answer stick.
- `boundary` — where the correct approach itself stops working. Every concept
  has one. If you cannot name it, you have not understood the concept well
  enough to teach it.

### diagram

Optional, one per concept. **Include one only when the mechanism is genuinely
clearer drawn than described** — the diagram must show the mechanism, not
restate the card's title in boxes.

Pick by what's failing:

| The failure is about | Use |
|---|---|
| Ordering, timing, who-talks-to-whom | `sequenceDiagram` |
| A decision boundary or a data path | `flowchart LR` / `flowchart TD` |
| A lifecycle, or an illegal transition | `stateDiagram-v2` |
| Contention over a shared resource | `flowchart` with a highlighted hot node |

Constraints: the string must start with a recognized mermaid graph type (the
checker enforces this). Keep to roughly 8 nodes — past that it stops being
readable and starts being decoration. Label edges with what actually flows
(`-->|500k/s|`). Newlines are `\n` inside the JSON string.

Prefer no diagram to a diagram that just re-lists the bullet points.

To omit a diagram, omit the `diagram` key entirely. Never set it to an empty
string — `"diagram": ""` passes the renderer but fails the checker.

## quiz — written at close-out

6–10 questions is the guidance; the checker enforces a minimum of 6 on `final`
pages. If the session produced fewer than two completed beats there is not
enough to ask about — write no quiz and leave the page `live`; the protocol's
close-out section parks it instead of finalizing it.

**Every distractor must be a real misconception**, and each `why` explains the
*thinking* that leads there — not just "this is wrong". A distractor nobody
would pick teaches nothing and makes the quiz score meaningless.

- At least one question carries `fromYourSession: true` and is built from a
  misconception the user actually held today. Aim for one per concept they
  missed.
- At least two options per question — the checker rejects a question with
  only one.
- Exactly one option per question has `correct: true`.
- **Randomize which slot holds the correct option.** Options render in the
  order you write them — nothing shuffles them at display time — so if you
  always write the answer first, the page trains position, not the mechanism.
  Pick the correct option's index per question, spread across every available
  slot, and never let the answer sit in the same slot on three questions in a
  row. Across a 6–10 question quiz, no single slot should hold the answer more
  than about a third of the time, and the first slot must not be the answer for
  every question. Author each question's options in their misconception order
  first, then move the correct one to its chosen slot before emitting the JSON.
- Every option needs a `why`, **including the correct one** — the correct
  option's `why` states the mechanism.
- Ask about the *mechanism*, not trivia. "How many consume?" is better than
  "What is the default value of `X`?" unless that default is itself the trap.
- Keep options plausible and similar in length. A conspicuously longer option
  reads as the answer.

## Worked example of a good distractor

> **Q:** 12 partitions, 20 consumers in one group. How many consume?
>
> - **20** ✗ — *Assumes messages are handed out per-message, like a work queue.
>   Assignment is per-partition, decided at rebalance.*
> - **12** ✓ — *One partition per consumer per group; the extra 8 idle.*
> - **1** ✗ — *Confuses a consumer group with a single-consumer subscription.*

Each wrong option names the mental model that produces it. That is the bar.
Note the answer sits in the middle slot here — that placement is a per-question
coin flip, not a default.
