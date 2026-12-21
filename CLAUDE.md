# Claude

- Never commit automatically. Make and leave changes staged or unstaged; only
  run `git commit` when the user explicitly asks for it in that turn.

- **New feature workflow:** build the feature in the Phoenix app with its
  tests. If the feature raises implementation questions that need my input,
  ask those first, before changing anything. When I ask you to commit, make
  one commit per feature, holding its code, tests and doc changes together,
  with the message `<feature>`, a short name for the feature, without
  brackets.

- **`docs/requirements.md` only shrinks:** it holds what the browser-only app
  does that the Phoenix app doesn't yet. Every feature commit, and every
  follow-up tweak's commit, removes from it the text for whatever that
  commit ports, Definitions rows and cross-references included, and leaves
  what is still to port. Never add new behaviour to it: the code and tests
  are the record of what the Phoenix app does. Tick the matching item in
  "Remaining work" in `README.md` in the same commit.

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
  GIVEN/WHEN/THEN, write a test that checks it in that same shape, rather
  than rephrasing it. Text left in `docs/requirements.md` keeps its
  "**GIVEN** …, **WHEN** …, **THEN** …" bullets as they are.

- **Say what a thing IS, not what it ISN'T:** in `docs/requirements.md`,
  don't write sentences about absent things ("has no header", "no close
  button", "there is no Status row", "with no explanatory text", "does not
  show the uuid"). A removed element simply goes unmentioned; describe what
  is actually there. A list of what something holds already implies nothing
  else is there.

- **Style with daisyUI and Tailwind classes, not custom CSS:** for every new
  element, and every new style on an existing one, put daisyUI component
  classes and Tailwind utility classes (arbitrary values like `top-[92px]`
  are fine) on the element in the HEEx template. Don't add rules to
  `assets/css/app.css` for it; reach for that file only when no class can
  express the style.

- **No acronyms in names:** spell out feature names in code identifiers —
  ids, classes, functions, variables, constants (`tunnelVisionList`, not
  `tvList`). Acronyms get confusing.
