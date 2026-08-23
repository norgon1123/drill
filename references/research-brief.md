# Research brief — grounding the SME pass in a subagent

Protocol §2 requires grounding every version- and tool-specific claim in real
documentation before the first scenario. Done inline, that pulls whole doc pages
into the drill's context and leaves them there for the rest of the session — you
fetch 30k tokens to use ten facts, and the drill degrades as it goes.

So dispatch it. The subagent reads the docs; you get back the ten facts.

**Dispatch once, before the first scenario, after intake.** Not per-concept —
one brief covering the whole topic. If a single claim comes up mid-drill that
you cannot verify from what came back, dispatch a second, narrow one for that
claim alone rather than guessing (non-negotiable #2 does not relax mid-session).

If no subagent tool is available in the harness you are running under, do the
research inline as before — the protocol is unchanged, only the context cost is.

## The dispatch

Use a general-purpose subagent. Fill the bracketed slots and send this verbatim:

> You are grounding an interview-prep drill on **[topic]**. The user is
> preparing for interviews where a real expert will catch a wrong default, so
> accuracy matters more than coverage.
>
> [If the user supplied material: The user also supplied [job description /
> their notes / these URLs] at [paths or URLs] — read it and include the
> `contradictions` section below.]
>
> Research this topic against primary sources: official documentation, the
> project's own repo, release notes, specs. Prefer the docs for the current
> stable version and say which version you read. Blog posts and Stack Overflow
> are leads to verify, never citations.
>
> Return **only** the following, in Markdown, under 800 words total. Do not
> paste doc excerpts, code blocks longer than three lines, or anything I did not
> ask for — I am spending my context budget on the drill itself.
>
> **facts** — 8–15 bullets. Every version-, default-, API-, or limit-specific
> claim someone teaching this topic would need to state out loud. One line each,
> each ending with the source URL in parens. Lead the line with the number or
> name that matters, not with prose.
>
> **unverified** — anything you could not confirm in a primary source, one line
> each, with what you could not confirm. An empty section is a fine answer. Do
> not fill this in with things you are merely confident about; this section is
> what stops me asserting something wrong.
>
> **traps** — 4–6 bullets. Things that are widely believed about this topic and
> wrong, or true of an older version and no longer true. Name the wrong mental
> model, not just the correct fact.
>
> **contradictions** — *only if I gave you material above.* Each place the
> user's material disagrees with the documentation: what it claims, what the
> docs say, one line each. Do not resolve it — just surface it.
>
> **spine** — 3–6 proposed concepts, ordered so each one's failure sets up the
> next. One line per concept: the claim it teaches, plus the concrete numeric
> scenario that would break a plausible wrong answer. A good concept's failure
> mode is concrete, numeric, and counter-intuitive to someone who has read about
> the topic but not run it. Include the boundary where the *correct* answer
> stops working — every concept needs one.
>
> Do not write scenarios as quiz questions and do not include answers to them
> beyond the one-line claim. I am running the drill; you are stocking it.

## Using what comes back

- The spine is a **proposal**. You are the SME in the room — reorder it, cut a
  concept, or replace one that does not fit what intake told you about the user.
- **Never show the spine to the user.** Naming what they are about to learn
  pre-empts the discovery the whole method depends on. This is unchanged by the
  research happening elsewhere.
- Anything in `unverified` is unverified *for you too*. Say "I'm not certain of
  this" when it comes up, exactly as if you had failed to verify it yourself.
  A subagent's confidence is not a source.
- Where `contradictions` (or your own reading of the user's material) flags a
  conflict between their notes and the docs, that contradiction is a teaching
  beat — raise it when the concept comes up, do not silently pick a side.
