# Bid Checklist Graph — Requirements still to port

This document holds what the browser-only app, `bid_checklist_graph.html`,
does and the Phoenix app does not yet do. Each part leaves this document in
the commit that ports it; from then on the Phoenix app's code and tests are
the record of that behaviour. "Remaining work" in `README.md` lists the parts in the
order they are planned.

The text describes the browser-only app: its nav card, Task Card, Node
Details Flyout and file links. The Phoenix app's top bar, task card and
details panel take their places, as "The nav card" below notes.

---

## Definitions

| Term              | Meaning                                                                                                                                                                         |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Template task** | A task kept off the board, listed in the Templates Card, and copied onto the board on demand ("Template tasks")                                                                 |
| **Prereq chain**  | A task, box, gate or link together with everything that has to finish before it can — shown on its own by the Prereqs view ("Prereq chain")                                    |
| **Rank**          | A pairing that puts one task directly above another in importance. Pairs join into chains; tasks in separate chains have no order between them. A task in no pair is unranked |

---

## Ranking

Ranks are pairs: each one puts one task directly above another in
importance. A task can be ranked directly above or below any number of
others, and pairs join into chains — A above X and X above Z puts A above Z
through the chain. Tasks in separate chains have no order between them. A
task in no pair is unranked. Gates and templates are never ranked. A task
group is ranked like any other task — against another group or against a
single task — but never against a task it holds.

**Rank buttons.** A group drawn as a box carries three buttons on the top
border of its box, close to its left border without touching it: **←**,
**×** and **→**. They show while the group is selected or the pointer is
over its header, so they can be used straight from the hover. A single
task's Task Card carries **Rank Higher** and **Rank Lower**, which pick the
same way as **←** and **→**. A single task is also ranked by picking it
from a group's buttons, or with a link's **Make rank** button.

- **×** removes every pair the task is in, leaving it unranked. Each task
  it was directly above is then ranked directly below each task it was
  directly below, so the chains through it hold. It is disabled while the
  task is unranked.
- **←** starts picking: the next task clicked is ranked directly above this
  task, adding that one pair. This task's other pairs stay.
- **→** works the same way the other way round: the next task clicked is
  ranked directly below this task.
- **GIVEN** a task's Task Card is up, **WHEN** **Rank Higher** or **Rank
  Lower** is clicked, **THEN** the Node Details Flyout and the Task Card
  close and rank picking begins from that task, exactly as a box's **←**
  or **→** does.

The arrows are always enabled, whether either task is ranked already or
not. **GIVEN** the clicked task is already ranked directly the other way
round, **WHEN** it is picked, **THEN** that pair flips. While picking, a
task that would close a longer loop — one already ranked the other way
round through a chain — is dimmed, and clicking it cancels. While picking,
clicking a box header picks that group. While picking, clicking the task
itself, a gate, a task the picking group holds, the box header of the group
holding the picking task, or empty canvas, or pressing Escape, cancels
without changing anything. Each rank change is one Ctrl+Z step, and works
the same whether ranking is shown or hidden.

On the Task Card, **Rank Higher** is led by an up-pointing arrow and **Rank
Lower**, beneath it, by a down-pointing arrow, both drawn with a bold
stroke. They sit in the column holding **Add Prerequisite** and **Add
Dependent**, beneath those two and above **Temp Group**.

**Make rank.** A **Make rank** button sits in the bottom-left corner of the
link panel. **GIVEN** a selected link from task A to task B, **WHEN** Make
rank is clicked, **THEN** the link is removed and A is ranked directly above
B, as one Ctrl+Z step, and the link panel closes. If B is already ranked
directly above A, that pair flips, as with the rank buttons. The button is
disabled, with a tooltip giving the reason, when either end is a gate, when
the line stands for a tag-link, or when B is already ranked above A through
a longer chain, since the new pair would close a loop.

**Ranked above** and **Ranked below** — rows of the Node Details Flyout,
for tasks only, below **In** and **Out**: the tasks ranked directly above
this one, and the tasks ranked directly below it, each listed by its
description. Clicking a row opens that task. An empty list reads *None*.
Both lists show the same whether ranking is shown or hidden.

**The Ranking button**, in the nav's view toggles below the **Snoozed**
button, led by an icon of three bars stacked top to bottom, each shorter
than the one above, reads **Ranking shown** when the page opens. While
ranking is shown, crowded columns spill right by rank, and within a column
the higher of two tasks ranked relative to each other sits above the other.
Clicking it hides ranking: the button reads **Ranking hidden**, in the
`primary` colour, and the board lays out by its links alone, without
spilling or rank order, and the pull toward the midline stops minding
ranks. Clicking it again shows ranking, putting back the plain **Ranking
shown** button. Either way, the board relays with the usual glide, and Fit
Next Up mode re-frames as after any other redraw. It is a view, never an
edit: nothing about it is saved, and it is not a Ctrl+Z step.

Duplicating a task, making a template from it, and injecting a template
each make an unranked task.

---

## Notes panel

A **Notes** tab in the nav opens a flyout on the left listing every note
ticked for it, once its note has text. Clicking a row opens that task,
whether or not it is currently drawn, and pans the board to it. The flyout
never covers the node details panel.

- The Notes tab sits on the nav's second row, below **Search**, stretched to
  the full width of the card. Its label is led by an icon of a sheet of
  paper with its top-right corner folded over.
- **GIVEN** Fit Next Up mode is on, **WHEN** the Notes flyout opens or
  closes, **THEN** the board re-frames the Next Up Band, its left edge just
  right of the flyout while the flyout is open.
- Clicking a row turns Fit Next Up mode off.

---

## Save as

**Save as** writes the bid under a new name and carries on with the copy,
leaving the original as it was. **Save as** on a from-scratch bid writes a
copy that is itself a from-scratch bid. In the nav it is led by an icon of a
floppy disk with a pencil at its lower right.

---

## Duplicating into groups

**Duplicate**, in the ⋯ menu of the Node Details Flyout, copies a task.

For a task that neither holds nested tasks nor is a gate — a group can't
itself be nested, and gates don't nest either — **Duplicate** opens the same
group-search picker the Group field's Reassign button uses, and can take more
than one pick: each group picked adds a removable chip below the search field,
and the field stays open for the next pick. A **Duplicate** button under the
chips confirms. Escape, or closing the flyout, cancels without duplicating
anything.

Confirming with no group picked makes one copy in place. Confirming with
one or more groups picked makes one full copy per group picked, nested
inside that group instead of wherever the original sits. Every copy — in
place or into a group — is built the same way: fresh uuid, marked temporary
or not by the edit mode, reopened, description suffixed " (copy)", and the
original's links and tags copied onto it. A copy is never snoozed, even when
the original is. Picking the task's own current group is allowed; it makes
the same in-place duplicate that confirming with nothing picked makes.

Only existing groups are offered. A group-holding task (or a gate) skips
the picker and duplicates in place immediately.

---

## Template tasks

A **template task** is a task kept on file for reuse from job to job. It
lives only in the **Templates Card**, never on the board, and it is always
a plain task: never a gate, never a task group, never inside one, and never
linked to anything. Templates are kept in the checklist file, and a
from-scratch bid keeps its own in its bid file.

The **Templates** button in the nav stands alone on the row below the Notes
tab, stretched to the full width of the card. Its label is led by an icon of
three square blocks stacked in an "L" — two side by side on the bottom, one
on top at the left — with a fourth block canted at an angle above the empty
top-right space, about to slot into it. It drops the Templates Card down
from the top edge of the board, horizontally centred, over the logo button,
and closes the nav card. Clicking it again while the card is down closes
the card.

- **GIVEN** the Templates Card is down, **WHEN** a press lands anywhere off
  the card other than the Node Details Flyout or its Task Card, **THEN**
  the card closes.

The card's top edge rests flush on the top of the viewport, with square top
corners and rounded bottom corners. Like the Task Card, it is borderless, a
single solid block of the theme's `info` colour (`bg-info`) with white text
and the Task Card's shadow. It pops down the way the Task Card pops up,
mirrored: it drops from the top edge while growing from a smaller size, its
top edge held on the viewport, swells slightly past its full size, then
settles back to rest, all in about a fifth of a second. It slides back up as
it closes. With reduced motion turned on in the operating system, it appears
and disappears at once.

- **GIVEN** the Templates Card drops down, **WHEN** it drops, **THEN** the
  logo button pops up out of view at the same moment, shrinking toward the
  top edge as it rises.
- **GIVEN** the Templates Card is down, **WHEN** it slides back up, **THEN**
  the logo button pops back down at the same moment: it drops from the top
  edge while growing, swells slightly past its full size, then settles.
- **GIVEN** a flyout is open on the right, **WHEN** the Templates Card is
  down, **THEN** the card stays centred on the window, at its full width.

The card's top row holds the label *Templates* at its left, then, at its
right, a **+** button, centred in line above the rows' Inject buttons. **+**
adds a blank template and opens it in the Node Details Flyout so its
description can be typed in. Escape closes the card, once nothing is
selected. Below that row the card lists every template, sorted
alphabetically by description, one row each; the list scrolls once it is
taller than half the window. Every button on the card is the Task Card's
slightly lighter shade of `info`, with white text and a drop shadow, and
reacts to the pointer as the Task Card's buttons do.

**Make template**, in the ⋯ menu of a task's Node Details Flyout, makes a
template from that task: a new template carrying the task's description,
tags and permanent note. The task itself stays on the board unchanged. The
Templates Card drops down with the new template's row selected, and the
Node Details Flyout switches to the new template, ready for its description
to be edited. Ctrl+Z undoes it in one step. *Make template* is offered for
plain tasks only — a gate or a task holding a box shows the ⋯ menu with its
other items.

Each row holds the template's description and, to its right, an **Edit**
button — a small round button marked with a pencil — and then an
**Inject** button — a small round button marked **+**:

- **Clicking the description** opens that template in the Node Details
  Flyout on the right — the same panel a board task opens — and marks the
  row as selected, shaded a lighter tint of the card, while the panel shows
  it. For a template, the panel holds the description, editable in place;
  then the Tags row and the Permanent note. Its Task Card holds the Delete
  button alone, whose tooltip reads *Delete template*, and *Delete template —
  click again* once armed. The Permanent note field is always shown for a
  template, blank until something is typed. Edits save like any other edit.
  Tab in a template's description moves on as usual.
- **Edit** opens that template in the Node Details Flyout the same way,
  with its description focused and selected, ready to be typed over — as
  **+** leaves a new template. Clicking Edit on a template already open
  keeps it open.
- **Inject** puts a copy of the template on the board: fresh uuid, marked
  temporary or not by the edit mode, open, carrying the template's
  description, tags and permanent note. The copy is an ordinary task from
  then on — it can be given predecessors and successors, nested in a group,
  parked in a temporary group, and so on — and it is kept in the bid file
  along with every other temporary task, or, made in permanent mode, in the
  checklist file. The template itself is unchanged and can be injected again
  as many times as needed. The board pans to the new copy and opens its Node
  Details Flyout; the Templates Card stays down. Ctrl+Z undoes an injection
  in one step.

Deleting a template removes it from the file. Copies already injected stay
on the board. A template carrying a tag never matches a tag-link.

---

## Reactivate

**Reactivate** reopens a finished piece of work and everything that was
built on it — for when a quote or a takeoff changes and the pricing and
proposal work after it has to be done again. It is offered in two places:

- **A task, box or gate** — *Reactivate* in the ⋯ menu of its Node Details
  Flyout. The task itself is reopened, along with everything downstream of
  it.
- **A tag** — a **↻** button on each tag chip in the flyout's Tags row,
  between the tag's name and its **×**. Every task carrying the tag is
  reopened, along with everything downstream of each of them.

"Downstream" follows every link out, through as many steps as the chain
runs: a task's successors, their successors, and so on. It follows
tag-links too — a task carrying a tag feeds whatever that tag links into.
Links into a box feed every task inside it, so a box reached this way is
reopened along with all of its tasks. A task inside a box reached this way
also reopens that box and carries on through the box's own links out, while
the box's other tasks keep their status. A gate is passed through, never
ticked — it reopens by itself once work before it is open again. Templates
play no part.

The whole reactivation is one Ctrl+Z step, and a status message says how
many tasks it reopened. When nothing it reaches is complete, it says so and
changes nothing.

---

## Prereq chain

The **Prereqs** view narrows the board to one thing and everything it
waits on, hiding the rest — for seeing exactly what stands between the
estimator and a given milestone.

A **Prereqs** toggle button sits on the Task Card of a task, box or gate
and on the link details card, so it always acts on the item it sits with:

- Clicking it shows that item's chain, switching straight over from any
  other item's chain on show. Selecting a fanned line standing for a
  tag-link picks the tag-link as a whole.
- While the view is built for that item, its Prereqs button shows as on —
  pressed, on the Task Card, like Temporary beside it; the `primary` colour
  on the link details card — and clicking it again shows the whole board.
- On the Task Card it sits at the top of the button stack, directly above
  **Temporary**, styled like the rest of the stack. It carries a small icon
  ahead of its label: two small circles on the left, each joined by a line
  to a larger circle on the right.

The chain is the chosen item plus everything upstream of it: its
predecessors, their predecessors, and so on, as far back as the links run.

- For a **task or gate**, the chain starts at it.
- For a **link**, the chain holds the link itself, the task or gate it
  feeds, and everything upstream of its `from` end. For a tag-link, that is
  every task currently carrying the tag and everything upstream of each.
- For a **box**, the chain holds the box, every task inside it, and
  everything upstream of the box and of each of those tasks — a box is
  finished only once everything inside it is.

Walking upstream follows every link in, tag-links included: a tag-link
brings in every task currently carrying its tag. A box reached on the way
upstream brings in every task inside it, the same as a box chosen for the
view. A link into a box is a prerequisite of every task inside it, so a task
inside a box brings in the box's own predecessors as well; the box is drawn
around whichever of its tasks are in the chain, and its other tasks stay
hidden. A gate is passed through like any task. The walk follows the links
stored in the file, so a task parked in a temporary group still brings in
its prerequisites, even though the board leaves those links undrawn.
Templates play no part.

While the view is on:

- Only the chain is drawn, laid out on its own by the usual layout rules,
  so it packs together rather than leaving gaps where hidden work would sit.
  The Next Up Band and Fit Next Up work from what is drawn.
- The finished-work filter still applies: completed work in the chain stays
  hidden while the filter hides finished work, and shows when it doesn't. A
  box drawn only to hold chain tasks is shown only while at least one of
  those tasks is.
- The chain is worked out afresh on every redraw, so a link added, removed
  or retagged while the view is on grows or shrinks the chain to match.
  Selecting, editing, ticking and Undo work as usual on whatever is drawn.

- **GIVEN** the Prereqs view turns on, **WHEN** the chain is drawn,
  **THEN** the board's background darkens to near-black around it, exactly
  as group Tunnel Vision's does, and the Next Up Band dims with it.
- While the view is on, a round **×** button sits in the board's top-right
  corner, like group Tunnel Vision's — just left of the Node Details
  Flyout while that is open. Clicking it turns the view off.

Turning the view on or off frames the board to what is drawn, exactly as
the whole-board fit does. The view turns off — showing the whole board —
when the chained item's own Prereqs button or the **×** is clicked, when
Escape is pressed with nothing else open for it to close first, when the
item it is built for is deleted, and when a file is opened or closed.
Turning on the Prereqs view closes group Tunnel Vision, and opening group
Tunnel Vision turns the Prereqs view off. It is a view, never an edit:
nothing about it is saved, and it is not a Ctrl+Z step.

---

## Drag to regroup

A task card can be dragged by click-and-hold onto a group box to nest it
there — the same change the flyout's Group field makes. Only an eligible
task can be dragged this way: the same eligibility the Group field already
enforces (not a gate, not itself holding tasks). Dragging anything else with
the left button — another card, a gate, a group box, a port, or a tickbox —
does nothing. Left-drag starting on empty canvas pans the board instead.

- The gesture starts once the press is on an eligible card and moves past a
  short threshold, distinguishing it from a plain click, which opens the
  card's details.
- While dragging, the card follows the pointer, and the box under the
  pointer previews the drop the same way hovering already previews a
  Group pick — highlighted when it would accept the task, inert when it
  wouldn't (itself, a task already inside a box, or a box holding tasks of
  its own).
- Dropping on a box that would accept it makes the same change completing a
  Group pick makes. Dropping on the task's own current box leaves it
  unchanged. Dropping on empty canvas takes it out of its box, the same as
  clicking the × next to the box's name in the Group field. Dropping on
  anything else that wouldn't accept it cancels the drag and leaves the task
  where it was.
- Escape cancels the drag mid-gesture, same as it cancels every other
  picking mode.
- Starting a card drag while linking, nesting from the flyout, or
  duplicate-picking is in progress isn't possible; those modes resolve by
  click, not by dragging a card.
- The move is a structural edit like any other regroup: Ctrl+Z undoes it in
  one step, and the task glides to its new position instead of jumping
  there.

---

## Loops

Hovering the `contains a loop` badge paints the ring's links red and fades
the rest of the board, task cards off the ring included. Clicking it zooms
to the ring. The badge is inert, with an explanatory tooltip, when the loop
lies entirely inside work the filter has hidden.

---

## Motion

- Nodes glide to their new places on a structural edit; anything leaving
  fades out.
- **Position is held across rebuilds.** The view pans to keep the task you
  are working on in place in step with the nodes' glide.
- The Snoozed and Ranking buttons, and the finished-work filter, relay the
  board with the usual glide.

**The Task Card's pop.** It pops up as the Node Details Flyout opens: it
rises from the bottom edge while growing from a smaller size, its bottom
edge held on the viewport, swells slightly past its full size, then settles
back to rest, all in about a fifth of a second. It slides back down as the
flyout closes. With reduced motion turned on in the operating system, it
appears and disappears at once.

- **GIVEN** the Task Card pops up, **WHEN** it rises, **THEN** the + Task
  button pops down out of view at the same moment, shrinking toward the
  bottom edge as it drops.
- **GIVEN** the Task Card is up, **WHEN** it slides back down, **THEN** the
  + Task button pops back up at the same moment: it rises from the bottom
  edge while growing, swells slightly past its full size, then settles,
  just as the Task Card does when it pops up.

---

## Saved notice

Every successful write to the checklist file or the bid file pops a small
**Saved** notice into the top-right corner of the screen: a pill in the
theme's `info` colour with white text and a drop shadow. It fades and slides
in, stays for about a second and a half, then fades away; a save that lands
while it is showing keeps it up for another second and a half. It never
takes a click — the pointer passes through to whatever is beneath it. With
reduced motion turned on in the operating system, it appears and disappears
at once.

- **GIVEN** the Node Details Flyout is open, **WHEN** a save lands,
  **THEN** the Saved notice pops up just left of the flyout, clear of it.

---

## Keyboard shortcuts panel

A **?** button floats in the bottom-right corner of the screen, on top of
everything else — the board, the nav, every flyout and the Tunnel Vision
screen — so it is visible and clickable in Tunnel Vision too. Clicking it
opens a small panel upward from above it listing every keyboard shortcut,
one row per key, the key on the left and what it does on the right. The rows
sit in four groups, each under a small heading naming where its keys work:
**On the board**, **In any multi-line text box**, **In a note box or the
scratchpad** and **In the search box**. The panel lists exactly these rows, in
this order:

| Group                           | Key         | Does                                                                                               |
| ------------------------------- | ----------- | -------------------------------------------------------------------------------------------------- |
| On the board                    | T           | Open **Tunnel Vision** on the active task, or with nothing selected, the last Tunnel Vision opened |
| On the board                    | Delete      | Delete the active task, gate, box or link                                                          |
| On the board                    | N           | Add a new task, as **+ Task** does                                                                 |
| On the board                    | /           | Open the Search Card                                                                               |
| On the board                    | Ctrl+Z      | Undo                                                                                               |
| On the board                    | Esc         | Close what's open, innermost first                                                                 |
| In any multi-line text box      | Ctrl+J      | Move the cursor down a line                                                                        |
| In any multi-line text box      | Ctrl+K      | Move the cursor up a line                                                                          |
| In a note box or the scratchpad | Ctrl+L      | Add a checklist marker to the line, or tick / untick it                                            |
| In a note box or the scratchpad | Enter       | On a checklist line, start the next item                                                           |
| In a note box or the scratchpad | Ctrl+Enter  | Save the note; in the scratchpad, save it as a task                                                |
| In the search box               | Enter       | Next match                                                                                         |
| In the search box               | Shift+Enter | Previous match                                                                                     |

The panel grows no wider than the screen allows and scrolls when it is
taller than the screen. Clicking **?** again, clicking anywhere outside the
panel, or Escape closes it.

- **GIVEN** the Tunnel Vision screen is open and the shortcuts panel is
  open over it, **WHEN** Escape is pressed, **THEN** the panel closes and
  the Tunnel Vision screen stays open.

---

## The nav card

The browser-only app keeps its controls in a nav card under a logo button,
where the Phoenix app has its top bar. "Remaining work" in `README.md` holds the
decision on which stays; the text below describes the nav card.

The nav — every control — lives in a card that drops open from the logo
button. The card holds controls only, with the logo button as the app's one
mark on screen. The board fills the whole window beneath it.

- **GIVEN** the nav card is closed, **WHEN** the logo button is clicked,
  **THEN** the card appears just below the logo, horizontally centred under
  it, in the theme's `info` colour (the same as the logo button's
  background), borderless, a single solid block of colour like the Task
  Card, with rounded corners and the Task Card's shadow: sharp along the
  bottom and right edges, soft and large all the way around.
- The card stays open while its controls are used, until a file on its
  Recent list opens or **Permanent mode** is clicked.
- Clicking the logo button again, pressing anywhere outside the card, or
  Escape closes it.
- The card stacks its controls vertically, one control or button group per
  row, each row centred, in this order top to bottom: the Search button,
  the Notes tab, the Templates button, the Permanent mode button, the Views
  group, then the file controls, then the Recent list.
- The card's buttons read as plain rows of white text on the card: no
  border, no fill of their own and no shadow, so each sits flush on the
  card's `info` colour. Under the pointer a button's row lights up with a
  soft white tint, fading in and out over a moment. Each button's icon and
  label sit left-aligned, against the button's left edge. A toggle that is
  on fills with the theme's `primary` colour. **Start!** carries a `primary`
  fill throughout, flat, with the same white text.
- A button that can't be clicked right now is ghosted: its icon and label
  fade to a faint, see-through white, and the pointer raises no tint on it.
- The buttons stack tightly: each is a short 28px row, touching the rows
  above and below it with no gap between them.
- The **Views**, **Files** and **Recent** headings start on the same line as
  the buttons' icons, inset from the card's edge by the buttons' own inner
  padding, in bold white text well larger than the buttons' labels. Above
  each heading, a thin, faint white dividing line runs the full width of the
  card's contents, with a generous gap of about 16px above it and a little
  space below, setting the group well apart from the rows before it.
- The **Search** button is led by a magnifying-glass icon, **Fit Next Up**
  by an icon of four corner brackets framing a single upright column,
  **Permanent mode** by a padlock, and the finished-work filter by an icon of
  two staggered checkboxes: an empty one at the top left and a ticked one
  set below and to its right — towards half past four — overlapping its
  corner and drawn in front of it.

**The logo button.** A 96px-wide, 72px-tall button with rounded corners
holds the logo (a dark tapir with a pale body), with a narrow, roughly even
padding of about 10px around the tapir on all four sides. The logo image is
the tapir alone on a transparent ground; the ground behind it is the
button's own background colour, the autumn theme's info colour. It floats
over the board 12px below its top edge, horizontally centred, casting the
shadow every `info`-coloured card shares — sharp along its bottom and right,
soft and large all the way around. Clicking it opens and closes the nav
card.

- **GIVEN** the pointer is over the board, **WHEN** it moves onto the logo
  button, **THEN** the button eases up to a slightly larger size, a touch
  brighter, with a deeper drop shadow, and eases back when the pointer
  leaves. While pressed, it returns to its normal size.

**The + Task button.** The **+ Task** button is a circle in the theme's
`info` colour holding a single white **+**, floating over the board near its
bottom edge, horizontally centred, casting the same shadow as the logo
button. It reacts to the pointer the same way as the logo button.

**The shared shadow.** Every `info`-coloured card (the Task Card, the
Search Card, the Templates Card and the nav card) casts a tight, darker,
crisp-edged shadow down and to the right along its bottom and right edges,
over a large soft shadow spreading evenly all the way around it.

---

## Deliberately not features

- **Upstream / Downstream** counts in the node panel; the real In and Out
  link lists stand in their place.
- Transitive links across finished work.
- Deleting files, or writing anywhere but the checklist file and the bid
  files.

---

## Editing this document

Pad the cells in every markdown table so each column is the same width in the
raw file, separator row included — this document is read as plain text at least
as often as it is rendered, and ragged pipes are hard to scan.

```
| State    | Stroke               | Width |
| -------- | -------------------- | ----- |
| Resting  | `--line-strong` grey | 1.5   |
```

not

```
| State | Stroke | Width |
|---|---|---|
| Resting | `--line-strong` grey | 1.5 |
```
