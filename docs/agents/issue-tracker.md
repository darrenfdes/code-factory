# Issue tracker: Local Markdown

Issues and PRDs for this repo live as markdown files in `.scratch/`.

## Conventions

- One feature per directory: `.scratch/<feature-slug>/`
- The PRD is `.scratch/<feature-slug>/PRD.md`
- Implementation issues are `.scratch/<feature-slug>/issues/<NN>-<slug>.md`, numbered from `01`
- Triage state is recorded as a `Status:` line near the top of each issue file (see `triage-labels.md` for the role strings)
- Comments and conversation history append to the bottom of the file under a `## Comments` heading
- Agent-ready tickets also need `## Acceptance criteria`; claims, `## Progress`, and the path to a PR are in `factory.md`
- Plans for ticket `NN` live in `.scratch/<feature-slug>/plans/<NN>/` (`plan.md` is the final one; see `/plan-feature`)

## When a skill says "publish to the issue tracker"

Create a new file under `.scratch/<feature-slug>/` (creating the directory if needed).

## When a skill says "fetch the relevant ticket"

Read the file at the referenced path. The user will normally pass the path or the issue number directly.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a file with one **child** file per ticket.

- **Map**: `.scratch/<effort>/map.md` — the Notes / Decisions-so-far / Fog body. Notes are standing instructions for every session on that map (skills to invoke, take-order, destination-shaped constraints).
- **Child ticket**: `.scratch/<effort>/issues/NN-<slug>.md`, numbered from `01`, with the question in the body. A `Type:` line records the ticket type (`research`/`prototype`/`grilling`/`task`); a `Status:` line records `claimed`/`resolved`.
- **Identity vs order**: `NN` is the ticket's identity for `Blocked by:` links. It is **not** an implementation sequence. Do not renumber while a ticket is `claimed`.
- **Blocking**: a `Blocked by: NN, NN` line near the top. A ticket is unblocked when every file it lists is `resolved`. Keep this graph complete: if a ticket's question assumes another ticket's answer, list that number here — numbering alone does not encode order.
- **Frontier**: scan `.scratch/<effort>/issues/` for files that are open, unblocked, and unclaimed. Default: first by number wins. **If the map's Notes name a take-order, that overrides numbering** among otherwise takeable tickets.
- **Claim**: set `Status: claimed` and save before any work.
- **Resolve**: append the answer under an `## Answer` heading, set `Status: resolved`, then append a context pointer (gist + link) to the map's Decisions-so-far in `map.md`.
- **Skill after the map**: `/wayfinder` produces decisions, not the destination deliverable. When the way is clear, merge onto `/to-spec` (then `/to-tickets` / `/implement` as that spec requires). Do not `/implement` child tickets unless the map Notes explicitly carry execution into the map.

See `/ask-matt` for how `/wayfinder` sits on the idea → ship flow relative to `/grill-with-docs`, `/to-spec`, and `/implement`.
