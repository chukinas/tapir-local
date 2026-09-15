# Claude

- Never commit automatically. Make and leave changes staged or unstaged; only
  run `git commit` when the user explicitly asks for it in that turn.

- **New feature workflow:** two commits per feature, in this order:
  1. Draft the change in `bid_checklist_graph_requirements.md` only — no code.
     Wait for the user's approval, then commit with message
     `[<feature>] - code`.
  2. Only then make the matching code change in `bid_checklist_graph.html`.
     Wait for the user to review the running app, then commit with message
     `[<feature>] - code`.

  `<feature>` is a short name for the feature, consistent across both commit
  messages for that feature.

- **Iterative changes:** when I ask for a small follow-up tweak to a feature
  already underway (wording, a control's placement, a rename, and the like),
  update `bid_checklist_graph_requirements.md` to match, in the same turn as
  the code change — not just the code. When I then have you commit, first
  amend the docs commit with any further changes to the requirements doc or
  this file, rather than adding a separate commit for them.
