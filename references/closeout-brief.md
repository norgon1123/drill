# Close-out brief — finalizing the page in a subagent

Close-out is quiz authoring plus two file writes, and it lands at the point in
the session where your context is already at its worst. It is also the one stage
whose entire input is already on disk: the timeline in `session.html` holds the
user's own words and exactly where each answer broke.

So dispatch it. One thing is **not** on disk and you must pass it in: the hint
rung the user reached on each miss. The ledger is useless without it — rung 4–5
means genuinely unknown, rung 1–2 means recall failure, and those want different
re-drills.

**Dispatch only on the finalize path.** If the session has fewer than two
completed beats, protocol §7 parks it instead — do that yourself, inline. It is
three short steps and there is no quiz to author.

If no subagent tool is available in the harness you are running under, do
close-out inline as before.

## The dispatch

Use a general-purpose subagent. Fill the bracketed slots and send this verbatim:

> You are finalizing the artifact for a completed interview-prep drill. Every
> instruction below is mandatory; the page has a checker that enforces most of
> it and will reject sloppy work.
>
> - Page: `[absolute path to session.html]`
> - Drill root: `[absolute path to the drill root]`
> - Topic: `[topic]`
>
> Rungs reached on each miss — the user's hint ladder depth, which is not
> recorded on the page and which you cannot infer from it:
>
> [one line per miss: the concept, and the rung 1–5 they reached]
> [also list any cold-called ledger entries from the start of the session and
> whether the user got them this time]
>
> Do this, in order:
>
> **1. Read the page's session data.**
> `python3 [skill dir]/scripts/update-page.py show "[page]" --full`
> The `timeline` is the user's real misconceptions in their own words. The
> `concepts` are the cards already written. Read
> `[skill dir]/references/page-spec.md` for the quiz authoring rules — the
> section on distractors is the bar you are being held to.
>
> **2. Write the quiz.** 6–10 questions. Pipe a JSON array to:
> `python3 [skill dir]/scripts/update-page.py set-quiz "[page]"`
> Every distractor must be a real misconception, and its `why` must explain the
> *thinking* that leads there, not just say it is wrong. At least one question
> carries `fromYourSession: true` and is built from a misconception the user
> actually held today — read it off the timeline, do not invent one. Aim for one
> per concept they missed. Ask about mechanisms, not trivia. Vary which slot
> holds the correct option — options render in the order you write them, so
> choose a different index per question and spread the answer across all the
> slots; do not default to writing the correct option first.
>
> **3. Finalize.**
> `python3 [skill dir]/scripts/update-page.py finalize "[page]"`
> This flips status and strips the reload timer, and refuses if the quiz does
> not meet the contract. If it refuses, fix the quiz — do not edit the page by
> hand.
>
> **4. Write `notes.md`** next to the page, in the format at the end of
> `[skill dir]/references/protocol.md` (§7, "notes.md format"). Overwrite it if
> it exists — a parked session may already have one.
>
> **5. Append to `[drill root]/_weaknesses.md`**, format in the same section.
> Append only; never rewrite existing entries. Create the file with the
> `# Weakness ledger` heading if it is absent. One entry per concept missed,
> recording the *misconception* and the rung I gave you above — "got partitions
> wrong" is useless in three weeks, "expected consumers past the partition count
> to add throughput" is a question you can ask cold. For a cold-called entry the
> user got right this time, check its existing box; if they missed it again,
> leave it unchecked and append a line noting the repeat.
>
> Return three lines and nothing else: the number of quiz questions written, the
> number of ledger entries appended, and either `PASS` or the checker's failure
> output. Do not summarize the session.

## After it returns

- If it returns anything but `PASS`, fix the page before telling the user it is
  done. A `final` page that fails the checker is a broken artifact.
- Tell the user the page is final and where it is — one line. **Do not summarize
  the session in chat.** The page is the summary; that rule is unchanged.
