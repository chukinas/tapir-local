# Remaining work

What is left before the Phoenix app can replace `bid_checklist_graph.html`, in
suggested order. Section numbers point to `docs/requirements.md`, which holds
the rules for each feature.

## 1. Features for daily bidding

- [x] **Search** (section 6, "Search"): the `/` key, hit count, next and
      previous, highlighted matches.
- [x] **Snoozing** (section 6, "Snoozing"): snooze for a number of days, wake
      now, tasks returning at midnight while the page is open, and **Show it**
      for a hidden task.
- [x] **Temporary groups** (section 6, "Temporary groups"): park a task, take
      it out, start a group, add a task inside one, rename or merge groups, and
      choose a group's column.
- [ ] **Ranking** (section 6, "Ranking"): Rank Higher, Rank Lower, clear
      ranks, **Make rank** on a link, the Ranked above and below lists, and the
      Ranking shown / hidden button.
- [ ] **Notes panel** (section 6, "Notes panel"): list the notes ticked for it.
- [ ] **Save as** (section 7): copy a bid under a new name.

## 2. Other features

- [ ] **Duplicate** a task, in place or into chosen boxes (section 6,
      "Duplicating into groups").
- [ ] **Templates** (section 6, "Template tasks"): the Templates Card, Make
      template, edit, inject and delete.
- [ ] **Reactivate** a task, box, gate or tag (section 6, "Reactivate").
- [ ] **Prereqs** view of a task, box, gate or link (section 6, "Prereq chain").
- [ ] **Tunnel Vision** screen: pick up to three tasks, the scratchpad, and the
      remembered pick (section 6, "Tunnel Vision").
- [ ] **Group Tunnel Vision** for one box (same section).
- [ ] **Drag to regroup**: drag a card into or out of a box (section 6, "Drag
      to regroup").

## 3. Finish and feel

- [ ] Tasks glide to their new places, and tasks leaving the board fade out
      (section 9).
- [ ] A **Saved** notice after each save (section 8).
- [ ] The **?** button listing the keyboard shortcuts (section 9, "Keyboard
      shortcuts").
- [ ] The T key, with Tunnel Vision.
- [ ] The tapir's eye as the browser-tab icon (section 10).
- [ ] Decide whether the top bar replaces the old logo button and nav card, and
      bring sections 6, 8, 9 and 10 into line with the answer.

## 4. Switch over

- [ ] Run one real bid in the new app from start to finish, and fix what
      turns up.
- [ ] Start the app by itself when the PC starts, so it needs no terminal.
- [ ] Delete `bid_checklist_graph.html` and the old files in `src/`.
- [ ] Rewrite `docs/requirements.md` to describe the Phoenix app alone: the
      file linking rules in section 8 and the pages section's "differences"
      go into the main sections.
- [ ] Update `CLAUDE.md`, which still names the old HTML and CSS files.
- [ ] Merge `elixir-translation` into `main` and push it.

## 5. Ideas carried over from the TODO list

From the end of `docs/requirements.md`.

- [ ] Pressing Enter in a search fits every match in view. *Decide:* how that
      fits with Enter stepping through the matches.
- [ ] Temporary groups keep the links coming into their tasks.
- [ ] Escape in the Notes box saves the text. In the new app it puts the saved
      text back. *Decide:* which one you want.
- [ ] *Decide:* a final name for the app's files and folder.
- [ ] Clear two finished items off that list: the "holds N" count, which the new
      box picker leaves out, and setting up a remote, which is GitHub.
