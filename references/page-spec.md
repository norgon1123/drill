# Drill page spec

How to fill in `session.html`. Read before your first page write.

## The one rule

**You only ever edit the `<script id="session-data" type="application/json">`
block.** The page renders itself from that JSON. Never hand-write HTML into the
page, never touch the CSS or the renderer. Replace the JSON block wholesale each
time — it is small, and a full replacement cannot corrupt the surrounding file
the way a partial edit can.

The one exception is close-out: the trailing `<script>` block carrying the
`DRILL_RELOAD` marker is deleted entirely once, at that point. See
`~/.claude/skills/drill/references/protocol.md`'s close-out section for the
procedure.

After every write, run the checker. It is fast and it catches the mistakes that
silently produce a broken page:

```bash
node ~/.claude/skills/drill/scripts/check-page.mjs "<path>"
```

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
      "options": [ { "text": "...", "correct": true, "why": "..." },
                   { "text": "...", "correct": false, "why": "..." } ] }
  ]
}
```

`sessionId`, `topic`, and `date` are seeded by the scaffolder — do not change
them. `status` flips `live` → `final` exactly once, at close-out.

Text fields support `` `backticks` `` for inline code. The renderer escapes
everything else, so no HTML reaches the page.

**One thing the renderer cannot save you from: never write a literal
`</script>` inside any string.** JSON does not escape `/`, so those characters
close the session-data block early — the browser dumps the rest of the JSON into
the page as text, and the checker reports the JSON as unterminated. Write
`<\/script>` instead: JSON reads `\/` as `/`, so the user still sees
`</script>`. This comes up the moment the topic is CSP, XSS sinks, or HTML
templating.

## timeline — the personalized spine

One entry per beat, appended as it completes. This is the part of the page that
no generic reference could give the user, so it carries the most weight.

- `scenario` — the setup, with its numbers intact.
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

One card per spine concept. Written to be re-read in three weeks with no memory
of the conversation.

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
- Every option needs a `why`, **including the correct one** — the correct
  option's `why` states the mechanism.
- Ask about the *mechanism*, not trivia. "How many consume?" is better than
  "What is the default value of `X`?" unless that default is itself the trap.
- Keep options plausible and similar in length. A conspicuously longer option
  reads as the answer.

## Worked example of a good distractor

> **Q:** 12 partitions, 20 consumers in one group. How many consume?
>
> - **12** ✓ — *One partition per consumer per group; the extra 8 idle.*
> - **20** ✗ — *Assumes messages are handed out per-message, like a work queue.
>   Assignment is per-partition, decided at rebalance.*
> - **1** ✗ — *Confuses a consumer group with a single-consumer subscription.*

Each wrong option names the mental model that produces it. That is the bar.
