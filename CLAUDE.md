# Claude

- Never commit automatically. Make and leave changes staged or unstaged; only
  run `git commit` when the user explicitly asks for it in that turn.

- **New feature workflow:** make the `docs/requirements.md` change and the
  matching code change (`bid_checklist_graph.html` and `src/`) together, in
  the same turn — there is no separate docs-approval step. If the feature
  raises implementation questions that need my input, ask those first,
  before changing anything. When I ask you to commit, still make two
  commits per feature, in this order:
  1. `docs/requirements.md` only, message `[<feature>] - docs`.
  2. The code, message `[<feature>] - code`.

  `<feature>` is a short name for the feature, consistent across both commit
  messages for that feature.

- **Iterative changes:** when I ask for a small follow-up tweak to a feature
  already underway (wording, a control's placement, a rename, and the like),
  update `docs/requirements.md` to match, in the same turn as
  the code change — not just the code. Add an explicit line or clause for the
  tweak itself; don't skip the doc edit just because the feature's existing
  wording seems broad enough to already cover the new behavior. When I then
  have you commit, first amend the docs commit with any further changes to
  the requirements doc or this file, rather than adding a separate commit for
  them.

- **"Remember" means write it down here:** when I say something like "make
  sure you remember to...", "keep in mind that...", or "don't forget...",
  that's an instruction to update this file (`CLAUDE.md`) — not just to hold
  it in your own memory for the rest of the session. Add it as its own bullet
  (or fold it into the relevant existing one) in the same turn.

- **`docs/requirements.md` is non-path-dependent:** it
  describes what the app currently does, not how that behavior came to be.
  Don't write "no longer", "used to", "now", "previously", "instead of the
  old X" or similar history-referencing phrasing — state the current
  behavior plainly, as if it had always been that way. This applies even
  when a change (like removing a control or a gesture) is the whole reason
  for the edit: describe the resulting behavior, not the removal.

- **GIVEN/WHEN/THEN wording:** when I describe a behavior as
  GIVEN/WHEN/THEN, write it into `docs/requirements.md` in that same form —
  a bullet reading "**GIVEN** …, **WHEN** …, **THEN** …" — rather than
  rephrasing it into prose.

- **Say what a thing IS, not what it ISN'T:** in `docs/requirements.md`,
  don't write sentences about absent things ("has no header", "no close
  button", "there is no Status row", "with no explanatory text", "does not
  show the uuid"). A removed element simply goes unmentioned; describe what
  is actually there. A list of what something holds already implies nothing
  else is there.

- **Style with daisyUI and Tailwind classes, not custom CSS:** for every new
  element, and every new style on an existing one, put daisyUI component
  classes and Tailwind utility classes (arbitrary values like `top-[92px]`
  are fine) on the element in the HTML. Don't add rules to
  `src/bid_checklist_graph.css` for it; reach for that file only when no
  class can express the style.

- **No acronyms in names:** spell out feature names in code identifiers —
  ids, classes, functions, variables, constants (`tunnelVisionList`, not
  `tvList`). Acronyms get confusing.
