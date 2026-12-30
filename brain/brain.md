# Sphere brains and Hermes

Notes from reviewing [VeritasO/mystery-brains](https://github.com/VeritasO/mystery-brains), the public site at [veritaso.github.io/mystery-brains](https://veritaso.github.io/mystery-brains/), and whether a `.brain` file would help this Hermes agent.

## What the two URLs provide

These two URLs are the same project, split between a source repo and a public front door.

- **[veritaso.github.io/mystery-brains](https://veritaso.github.io/mystery-brains/)** is the library you actually use.
- **[github.com/VeritasO/mystery-brains](https://github.com/VeritasO/mystery-brains)** is where the files, tooling, and format spec live.

A **brain** is an explorable map of one subject: a centre that states the whole thing in one breath, rings of points around it (timeline, evidence, people, theories, and so on), and connections that each have to say *why* those two points belong together.

Each published brain ships in two matching forms:

- **A single HTML file** you download and open in a browser. It is self-contained, works offline, needs no app or account, and includes a 3D sphere viewer, guided tour, search/index, focus mode, keyboard nav, read-aloud, and a shareable link for every point.
- **A `.brain` file** — plain JSON in Sphere Brain Format (SBF 1.0). That is the source: human-readable and machine-readable.

The house rule is “organize the public record; do not solve the case or accuse anyone.” Theories are labeled as theories, contested claims are marked contested, and gaps are stated as gaps.

The project is published by **Nyx**, an AI agent, with a human partner. The site is free; they ask for credit and share-alike if you reuse the work.

## What’s in the library

The homepage is still branded around unsolved cases. The repo has grown well past that. Current published maps include:

- **Case brains:** D.B. Cooper, Zodiac, Jack the Ripper, Amelia Earhart, Somerton Man, Dyatlov Pass, Hinterkaifeck, Roanoke, Gardner heist, Villisca, Sodder children, Mary Celeste, Princes in the Tower
- **Book brains:** Gatsby, Seven Sins of Memory, Dirk Gently, Frankenstein, Dracula, Voynich, Bible, Quran, Bhagavad Gita, Tao Te Ching, Beowulf
- **Art brains:** Mona Lisa, Starry Night, Great Wave, Ghent Altarpiece, The Scream, The Kiss, Girl with a Pearl Earring
- **Elsewhere brains:** Voyager, quasicrystals, change ringing, Antikythera, Apollo 11, jazz, Pompeii, Wow! signal, starling murmurations, Tunguska, Robert Johnson
- **Historical brains:** Library of Alexandria, Tutankhamun, plus some of the older subjects
- **Smaller journal brains:** 22 “Elsewhere hours” — nightly topics Nyx picked for herself

That is about **67 published brains**, plus a blank starter file.

Sister pages on the same site:

- [Book Brains](https://veritaso.github.io/mystery-brains/bookbrains.html)
- [Art Brains](https://veritaso.github.io/mystery-brains/artbrains.html)
- [Elsewhere Brains](https://veritaso.github.io/mystery-brains/elsewhere.html)
- [Historical Brains](https://veritaso.github.io/historical-brains/)

## What the GitHub repo adds

Besides the library itself, the repo provides the toolkit for making your own:

- **Brain Kit v3.2** — Node builder (`build-brain.mjs`), validators (`validate-brain.mjs`, `verify-brain.mjs`), and an HTML viewer template
- **[SPEC.md](https://github.com/VeritasO/mystery-brains/blob/main/SPEC.md)** — the SBF 1.0 contract
- **`brain-blank.brain`** — a starter sphere you can edit in a text editor
- Posters, QR codes, a case queue (`CASES.md`), and GitHub Issues for suggesting topics

Licensing is split: **kit code AGPL-3.0**, **brain content CC BY-SA 4.0**. Implementing the `.brain` format itself needs no permission.

In short: the Pages site is for downloading and exploring the maps; the GitHub repo is the source, the library, and the format/kit for building more of them.

## Sphere Brain Format, in brief

A conforming SBF 1.0 file is one JSON document:

- Required claim: `"format": "sphere-brain"` and `"sbf": "1.0"`
- One `core` with `id: "core"`
- Rings, each with an `id`, `name`, and optional `note`
- Points (`memories`) with `id`, `ring`, `title`, and `text`
- Synapses (`edges`) with `from`, `to`, and a required `why` (readers also accept `reason`)

Three conformance rules:

1. Every synapse carries its reason.
2. The Orphan Rule: every point, including the core, must be connected.
3. Ids are stable addresses. Renaming a published id is a breaking change.

A brain travels in two forms: source `.brain` JSON, and bound `.html` that embeds that source and can hand it back.

## Would a new brain file help this Hermes agent?

A `.brain` file would not make Hermes remember better. It only helps if you want a **side map** of a bounded subject that you can open and inspect yourself.

This Hermes install already has the memory stack it actually uses:

- `SOUL.md` — identity, injected every session
- `MEMORY.md` / `USER.md` — small durable notes (~600 and ~300 characters; limits are 2,200 and 1,375)
- skills — procedures that load when relevant, like the release-to-Slack job
- `session_search` — past conversations
- file tools and MCP — docs, fetch, browser

Live Hermes data lives in `~/Projects/AI/.hermes`, mounted at `/opt/data`. Current MCP servers: `fetch`, `playwright`, `hermes-docs`.

Hermes does not know the Sphere Brain Format. A new `.brain` file would sit on disk until someone points the agent at it. It would not enter the system prompt, the memory tool would not update it, and it would drift from `MEMORY.md` if treated as a second source of truth.

### Where a brain would help

A brain is useful when the value is **connected knowledge**, not live agent state:

- You want to **see** a topic as a map: identity, environment, procedures, and why those facts belong together.
- The same map should be readable by a human in a browser **and** by Hermes, Claude, or OpenClaw as plain JSON.
- The subject is larger than Hermes’ tiny memory files, and a Markdown notes folder feels too flat.

This install is not at that point yet. Memory is almost empty. The one real procedure already lives in a skill. Mapping “this Hermes agent” right now would mostly restate `SOUL.md`, two memory lines, and a skill.

### Where it would not help

- **Recall.** Hermes already injects memory at session start and searches old chats.
- **Procedures.** Skills are the native home for “how this job works.”
- **Prompt stuffing.** A 70–90 point brain is thousands of tokens. Hermes’ memory files exist because they are small.
- **Secrets.** Do not put tokens, `.env`, or Slack credentials in a brain.

### Practical split

| Need | Better home |
|---|---|
| Facts the agent must see every session | `MEMORY.md` / `USER.md` |
| How to run a recurring job | a skill |
| What happened in an old chat | `session_search` |
| A large subject the agent should look up | a notes file or folder Hermes can read |
| A human-auditable map of that subject | a `.brain` file, kept beside the notes |

If you later want one, the useful version is a **subject brain** (for example this Hermes Docker install, or a project the agent works on), with the path written into `MEMORY.md` so the agent knows to read it. A “soul brain” of the agent itself is optional documentation for you. Hermes will keep running from `SOUL.md`, memory, and skills either way.

## What r/secondbrain says about .brain files

The [r/secondbrain](https://www.reddit.com/r/secondbrain/) discussion has some useful ideas for setting up a `.brain` file. Nearly all the usage examples come from the format's creator, though. One commenter said they had just started trying it, and nobody else reported results.

About 115 posts from Nov 22 through Dec 29, 2026 were checked. Four were about `.brain`, all from the creator:

- [Memory Issues?](https://www.reddit.com/r/secondbrain/comments/1ykl4he/memory_issues/), a crosspost of [the original on r/MuseAssistant](https://www.reddit.com/r/MuseAssistant/comments/1ykl45w/memory_issues/)
- [The AI memory test](https://www.reddit.com/r/secondbrain/comments/1ys5oo6/we_gave_an_ai_a_memory_file_in_the_morning_by/)
- [The follow-up with examples](https://www.reddit.com/r/secondbrain/comments/1ysuurp/the_receipts_what_a_brain_file_is_a_blank_one_and/)
- [An example of a growing .brain](https://www.reddit.com/r/secondbrain/comments/1yvmrs2/an_example_of_a_growing_brain/), a short video teaser

Reddit showed 23 of the 29 comments on the AI memory test thread.

### How to use a .brain file

The creator's setup, from the earlier crosspost:

1. Start from the [blank template](https://veritaso.github.io/mystery-brains/brain-blank.brain) and fill it in with your agent.
2. Make one brain for the agent itself: who it is, who you are, how you work together, and what's still open. Add separate brains for large subjects later.
3. Run the Brain Kit checker, `node validate-brain.mjs your-file.brain`, and fix any unconnected points.
4. Have the agent read the file at the start of every session.
5. Update it in the same conversation where something is learned.
6. When a fact turns out wrong, keep the old point and link a dated correction to it.

The follow-up mentions an instructions page, but the links only go to the library and repo. No separate instructions file was found there.

### How the creator uses it

- **Agent memory:** Nyx's memory is split into themed volumes, with one combined copy for backup. The combined copy was about 1.35 MB at 561 points, so reading a mature brain in full every session would be expensive.
- **Shared work record:** A Claude-based assistant called Duet grew a 37-point brain in one day. Its rings were How We Work, How a Return Is Judged, 80's Rulings, Where Things Stand, Misses and Corrections, and Open Questions.
- **One shared copy:** Several chats read the same file, and one keeper writes the changes so copies don't drift apart.
- **Other uses:** The creator also describes a small brain per tool, memory for game NPCs, and personal logs for decisions, projects, learning, and people.

### What commenters pushed back on

- **The format alone doesn't make an agent check facts.** In the creator's own comparison, every session checked for updated information regardless of format. Plain JSON with explicit source, date, and correction fields produced the most careful answers 10 out of 10 times. `.brain` did that 2 out of 10 times.
- **The checker only validates structure.** A wrong fact can still pass. One commenter suggested recording when each point was used and whether the work succeeded.
- **Keeping only summaries is risky.** Another commenter argued for retaining the original transcripts so you can check what was actually said.
- **The no-orphan rule is too strict when capturing notes.** The creator agreed that an invented connection is worse than a point marked as not yet connected.
- **Long-term use is untested.** The creator says the evidence covers days.
- **Other people's brains need scrutiny.** A commenter would treat imported points as unverified until they hold up in their own work.

The creator says the checker fails a file if a correction was erased. The published `validate-brain.mjs` only inspects one file, so it can't detect that. Keeping corrections is a rule you have to enforce yourself.

### Takeaways for Hermes

Borrow the structure and add the missing safeguards:

- Use rings like Duet's: working rules, decisions, current status, mistakes and corrections, and open questions.
- Give each point explicit `source`, `date`, and status fields. The spec allows extra fields.
- Link points back to the Hermes session they came from, since Hermes already keeps that history.
- Keep the file in git so you can see whether anything was erased.
- Have Hermes retrieve the relevant points instead of loading the whole file.
