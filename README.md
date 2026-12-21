# Tapir

The app runs in Docker, with Docker Desktop started first.

* Start it with `docker compose up`, then visit [`localhost:4000`](http://localhost:4000). The first start takes a few minutes.
* Stop it with Ctrl+C, or `docker compose down` from another terminal.
* Run the tests with `docker compose run --rm -e MIX_ENV=test web mix test`.

Edits to the code reload the open page. The server is reachable from this PC only.

Ready to run in production? Please [check our deployment guides](https://phoenix.hexdocs.pm/deployment.html).

## Remaining work

What is left before the Phoenix app can replace `bid_checklist_graph.html`, in
suggested order. Section names in quotes point to `docs/requirements.md`,
which holds the rules for each feature still to port.

### 1. Features for daily bidding

- [x] **Search**: the `/` key, hit count, next and
      previous, highlighted matches.
- [x] **Snoozing**: snooze for a number of days, wake
      now, tasks returning at midnight while the page is open, and **Show it**
      for a hidden task.
- [x] **Temporary groups**: park a task, take
      it out, start a group, add a task inside one, rename or merge groups, and
      choose a group's column.
- [ ] **Ranking** ("Ranking"): Rank Higher, Rank Lower, clear
      ranks, **Make rank** on a link, the Ranked above and below lists, and the
      Ranking shown / hidden button.
- [ ] **Notes panel** ("Notes panel"): list the notes ticked for it.
- [ ] **Save as** ("Save as"): copy a bid under a new name.

### 2. Other features

- [ ] **Duplicate** a task, in place or into chosen boxes ("Duplicating into
      groups").
- [ ] **Templates** ("Template tasks"): the Templates Card, Make
      template, edit, inject and delete.
- [ ] **Reactivate** a task, box, gate or tag ("Reactivate").
- [ ] **Prereqs** view of a task, box, gate or link ("Prereq chain").
- [x] **Tunnel Vision** screen: pick up to three tasks, the scratchpad, and the
      remembered pick.
- [x] **Group Tunnel Vision** for one box.
- [ ] **Drag to regroup**: drag a card into or out of a box ("Drag to
      regroup").

### 3. Finish and feel

- [ ] Tasks glide to their new places, and tasks leaving the board fade out
      ("Motion").
- [ ] A **Saved** notice after each save ("Saved notice").
- [ ] The **?** button listing the keyboard shortcuts ("Keyboard
      shortcuts panel").
- [x] The T key, with Tunnel Vision.
- [x] The tapir's eye as the browser-tab icon.
- [ ] Decide whether the top bar replaces the old logo button and nav card
      ("The nav card").
- [ ] Hovering and clicking the **contains a loop** badge ("Loops").

### 4. Switch over

- [ ] Run one real bid in the new app from start to finish, and fix what
      turns up.
- [ ] Start the app by itself when the PC starts, so it needs no terminal.
- [ ] Delete `bid_checklist_graph.html` and the old files in `src/`.
- [ ] Delete `docs/requirements.md` once everything in it is ported.
- [x] Update `CLAUDE.md`, which named the old HTML and CSS files.
- [ ] Merge `elixir-translation` into `main` and push it.

### 5. Ideas carried over from the TODO list

Ideas and decisions still open.

- [ ] Pressing Enter in a search fits every match in view. *Decide:* how that
      fits with Enter stepping through the matches.
- [ ] Temporary groups keep the links coming into their tasks.
- [ ] Escape in the Notes box saves the text. In the new app it puts the saved
      text back. *Decide:* which one you want.
- [ ] *Decide:* a final name for the app's files and folder.

## Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://phoenix.hexdocs.pm/overview.html
* Docs: https://phoenix.hexdocs.pm
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix
