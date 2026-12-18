# Bid Checklist Graph — Requirements

Блок-схема is a small set of static files, opened directly in a browser, that
draws an electrical estimating bid checklist as a directed graph and lets the
estimator work the job from it. Its browser tab is titled
**tapir - flowchart**.
This document describes what the app does as of 23 September 2026.

---

## 1. Scope and shape

|              |                                                                     |
| ------------ | ------------------------------------------------------------------- |
| Deliverable  | `bid_checklist_graph.html`, opened directly in a browser, plus a `src/` folder beside it holding `bid_checklist_graph.css` and `bid_checklist_graph_app.js` |
| Data         | The checklist file, `bid_checklist.json`, kept in the repo beside `bid_checklist_graph.html`, plus a JSON bid file per bid; both edited in place through the browser's file API |
| Users        | Liberty Integrated Solutions estimators, one at a time              |
| Network      | An internet connection when the page opens: Tailwind CSS 4, daisyUI 5 and the webfonts load from public CDNs |
| Not in scope | Server, login, multi-user editing, mobile layout                    |

The board shows only what comes from the checklist file and the linked bid
file — or, for a from-scratch bid, the bid file alone (section 7); until
one of those is linked it is empty (section 8). Nothing is written anywhere until the estimator links or
saves a file.

The repo also holds a Phoenix LiveView project, the base for an Elixir
version of this app. `docker compose up` runs its development server at
`http://localhost:4000`, reachable from the PC it runs on. It serves the
pages in "Pages in the Phoenix project" (section 3), and an open page reloads
when the code changes.

---

## 2. Definitions

Terms used elsewhere in this document that aren't obvious from context.

| Term               | Meaning                                                                             |
| ------------------ | ----------------------------------------------------------------------------------- |
| **Predecessor**    | A task on the `from` end of a link into this one — it must finish first             |
| **Successor**      | A task on the `to` end of a link out of this one                                    |
| **Next Up Band**   | The left-most column holding an incomplete task, read left to right — tinted on the board |
| **Task group**     | A special kind of task that has children (one level of nesting only!) and is rendered as a box on the board containing those children |
| **Tag**            | A free-text label a task can carry, matched by a tag-link (section 6, "Tag-based links") instead of naming one task |
| **Template task**  | A task kept off the board, listed in the Templates Card, and copied onto the board on demand (section 6, "Template tasks") |
| **Prereq chain**   | A task, box, gate or link together with everything that has to finish before it can — shown on its own by the Prereqs view (section 6, "Prereq chain") |
| **Rank**           | A pairing that puts one task directly above another in importance. Pairs join into chains; tasks in separate chains have no order between them. A task in no pair is unranked (section 6, "Ranking") |
| **Snoozed**        | Put out of sight until a wake date: a task or box set aside for a number of days, and every task inside a snoozed box (section 6, "Snoozing") |
| **Checklist file** | `bid_checklist.json` in the repo: the permanent checklist, shared by every bid (section 3) |
| **Bid file**       | A JSON file per bid holding that job's progress and its temporary tasks and links (section 3) |
| **Permanent mode** | The edit mode in which new tasks and links join the checklist file rather than the bid; the app starts in temporary mode (section 6, "Temporary and permanent mode") |
| **From-scratch bid** | A bid whose bid file holds the whole board on its own, drawn without the checklist file (section 7, "Starting from scratch") |

---

## 3. The data files

The board is drawn from two JSON files, read together as one document:

- **The checklist file**, `bid_checklist.json`, kept in the repo. It holds
  the permanent checklist, the same for every bid: every task not marked
  temporary, with its permanent fields, the links between those tasks, and
  every template task.
- **The bid file**, one per bid. It holds everything that belongs to that
  job alone: every task marked temporary, whole; the links marked
  temporary, and every link with a temporary task at either end; and, for
  each checklist task, that job's progress on it.

Each file has two arrays, `nodes` and `edges`. The bid file optionally also
holds a `tempGroupColumns` object mapping a temporary group's name to the
column it sits in: `before`, `next` or `after` (section 6, "Temporary
groups"). A group not listed sits in its Auto column, and an entry naming a
group no task is parked in is dropped on save. Unknown top-level keys
survive a save untouched, each in the file it came from.

A checklist task's progress on this job sits in the bid file as a node entry
carrying the task's `uuid` and only the job fields it uses: `done`, `notes`,
`tempGroup`, `snoozeUntil`, `detailsChecked`, a `group` naming a temporary
box it sits in, and an `outrankedBy` naming the temporary tasks ranked
directly above it. A checklist task with none of these has no entry. Every
other field of a checklist task, and every rank between two checklist
tasks, is kept in the checklist file. Every edit saves to the file its
field belongs to, the moment it is made.

Checklist items in a checklist task's permanent note are ticked per job:
the checklist file always holds them as `[ ]`, and the bid file's
`detailsChecked` lists the text of each item ticked on this job.

A from-scratch bid file carries a top-level `"fromScratch": true`. It is
read on its own, as the whole document: every task, link, template and
field it holds is drawn from it and saved back to it, and the checklist
file is neither read nor written for it (section 7, "Starting from
scratch").

### Files in the Phoenix project

The Phoenix project (section 1) keeps a job as a list of events, and the
checklist as it stands. Its server does the reading and writing, on the disk
of the PC it runs on, through the `Tapir.Board` module.

- The checklist file is `bid_checklist.json` in the repo, the same file the
  browser app links, read and written by the rules in this section.
- Bid files sit in `data/bids/`, which git ignores. A bid's name is its file
  name without `.jsonl`. A name Windows can't store as a file name is refused.
- A bid file holds everything that belongs to that job alone, as what
  happened: see "Bid events" below. A save adds lines to its end and leaves
  every line before them as it is.
- Opening a bid plays its events in order, and joins what they lead to with
  the checklist by the rules on load. A from-scratch bid stands alone.
- A save of the checklist file replaces it in a single step, and only when its
  part of the board changed. Keys keep the order they have in the file.
- **GIVEN** a board is open, **WHEN** something else changes one of its files
  and a save would write to that file, **THEN** the save is refused and both
  files stay as they are.
- **GIVEN** a bid name is taken, in any mix of capitals, **WHEN** a new bid is
  saved under it, **THEN** the save is refused and the existing bid stays as
  it is.
- **GIVEN** a checklist task sits in a temporary box, **WHEN** the board is
  saved, **THEN** the checklist file keeps the task's permanent box and the
  bid holds the temporary one.
- **GIVEN** a bid puts a checklist task in a box that isn't there, **WHEN** the
  bid is opened, **THEN** the task sits in its permanent box.
- **GIVEN** a bid holds progress on a task the checklist has since deleted,
  **WHEN** the bid is opened, **THEN** that progress is passed over. It counts
  again if the task comes back.
- **GIVEN** a bid snoozes or ranks a task the checklist has since made a gate,
  **WHEN** the bid is opened, **THEN** the snooze and the ranks are passed
  over.
- Dates are local to the `TZ` time zone set in `compose.yaml`, US Eastern.

### Checklist item ids

In the Phoenix project, each checklist item in a checklist task's permanent
note has an id, six letters and digits, and a bid's ticks go by it.

- An item's id is worked out from its wording, and stays with it from then on.
- The checklist file records an id once the wording alone doesn't give it, in
  the task's `itemIds`: an object from an item's text to its id.
- **GIVEN** a permanent note is edited, **WHEN** an item has moved to another
  line with the same wording, **THEN** it keeps its id.
- **GIVEN** a permanent note is edited, **WHEN** an item is reworded where it
  stands, **THEN** it keeps its id. Where it stands means that the nearest
  unchanged item before it, or after it, is the same. Reworded means that one
  wording holds every word of the other, or that at least three quarters of
  their letters agree.
- Any other item in an edited note is a new one, with an id of its own.
- **GIVEN** an item is ticked in several bids, **WHEN** it moves or is
  reworded, **THEN** it stays ticked in each of them.
- **GIVEN** a bid ticks an item the note lacks, **WHEN** the bid is opened,
  **THEN** that tick is passed over. It counts again if the item comes back.
- Items reworded outside this app start unticked.

### Bid events

A bid file is a text file with one event per line, oldest first, each a JSON
object:

```
{"id":1,"at":"2026-12-16T13:05:02-05:00","event":"started","from":"checklist"}
{"id":2,"at":"2026-12-16T13:05:10-05:00","task":"b40c4f34-…","event":"completed"}
{"id":3,"at":"2026-12-16T13:06:41-05:00","task":"bac0a605-…","event":"snoozed-until","date":"2026-12-18"}
```

- Each line begins `id`, `at`, then `task` when the event is about one task,
  then `event`, then whatever else the event holds.
- `id` numbers the events from 1. `at` is the local time, with its distance
  from UTC. `task` is a task's `uuid`.
- An event says what happened to the job, in the past tense.
- One change can add several events, which share their `at`.
- A change to the checklist alone, and a change that leaves everything as it
  was, add none.
- **GIVEN** an edit is undone, **WHEN** the board saves, **THEN** the opposite
  events are added: `reopened` after `completed`, and `added`, with the task
  whole, after `deleted`.
- Moving or rewording a ticked checklist item adds no event.
- A snooze running out adds no event: its date is in `snoozed-until`.
- **GIVEN** a line can't be read, or names an event not listed here, **WHEN**
  the bid is opened, **THEN** it stays closed and a message names the line.

| Event                            | Holds                                   | What happened                                                                                                                      |
| -------------------------------- | --------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `started`                        | `from`                                  | The bid began, from the `checklist` or from `scratch`. Always the first event, and only the first                                  |
| `added`                          | `task`, `fields`, `before`              | A task of this job's own was added, with its node fields. `before` names the task it goes ahead of; without it, the task goes last |
| `deleted`                        | `task`                                  | The task went, with its links                                                                                                      |
| `made-temporary`                 | `task`, `fields`, `before`              | A checklist task became this job's own                                                                                             |
| `made-permanent`                 | `task`                                  | A task of this job's own joined the checklist                                                                                      |
| `completed`                      | `task`                                  | The task was ticked, which ends its snooze                                                                                         |
| `reopened`                       | `task`                                  | The task was unticked                                                                                                              |
| `snoozed-until`                  | `task`, `date`                          | The task was snoozed until the start of that date                                                                                  |
| `woken`                          | `task`                                  | Its snooze was ended early                                                                                                         |
| `note-changed`                   | `task`, `text`                          | Its per-job note became `text`, or null for none                                                                                   |
| `item-ticked`                    | `task`, `item`, `text`                  | A checklist item in a checklist task's permanent note was ticked. `item` is its id, `text` its wording then                        |
| `item-unticked`                  | `task`, `item`, `text`                  | Such an item was unticked or deleted                                                                                               |
| `moved-into`                     | `task`, `box`                           | The task was put in a box                                                                                                          |
| `moved-out`                      | `task`                                  | It was taken out. A checklist task goes back to its permanent box                                                                  |
| `parked-in`                      | `task`, `group`                         | The task was parked in the named temporary group                                                                                   |
| `unparked`                       | `task`                                  | It was taken out of its temporary group                                                                                            |
| `temporary-group-column-changed` | `group`, `column`                       | The group's column became `before`, `next` or `after`, or null for Auto                                                            |
| `ranked-below`                   | `task`, `above`                         | The task was ranked directly below the task `above`                                                                                |
| `unranked-below`                 | `task`, `above`                         | That rank was removed                                                                                                              |
| `linked`                         | `from` or `from-tag`, `to`, `temporary` | A link was made                                                                                                                    |
| `unlinked`                       | `from` or `from-tag`, `to`              | It was deleted                                                                                                                     |
| `link-made-temporary`            | `from` or `from-tag`, `to`              | The link became this job's own                                                                                                     |
| `link-made-permanent`            | `from` or `from-tag`, `to`              | It joined the checklist                                                                                                            |

These happen only to a task of the job's own. On a checklist task they change
the checklist file.

| Event                    | Holds                 | What happened                                                                                   |
| ------------------------ | --------------------- | ----------------------------------------------------------------------------------------------- |
| `renamed`                | `task`, `description` | Its description changed                                                                         |
| `permanent-note-changed` | `task`, `text`        | Its permanent note became `text`, or null for none. A tick in that note is a change to its text |
| `note-listed`            | `task`                | Its note was listed in the Notes panel                                                          |
| `note-unlisted`          | `task`                | It was taken off that list                                                                      |
| `tagged`                 | `task`, `tag`         | A tag was added                                                                                 |
| `untagged`               | `task`, `tag`         | A tag was taken off                                                                             |
| `width-changed`          | `task`, `columns`     | Its width changed, null standing for 1                                                          |
| `turned-into-gate`       | `task`                | It became a gate, letting go of what a gate can't hold                                          |
| `turned-into-task`       | `task`                | It became a task                                                                                |
| `hidden-when-cleared`    | `task`                | **Hide when cleared** was ticked on a gate                                                      |
| `shown-when-cleared`     | `task`                | It was unticked                                                                                 |

### Pages in the Phoenix project

Every page has a bar across the top holding the logo and **tapir**, which
link to the home page, and uses daisyUI's `autumn` theme.

**The home page**, `/`, starts and lists bids.

- **Start a bid** takes a name and offers two buttons: **From the checklist**
  and **From scratch** (section 7). Enter does the same as **From the
  checklist**.
- **GIVEN** a name is typed, **WHEN** either button is clicked, **THEN** the
  bid's file is created and its page opens.
- **GIVEN** the name is blank, taken or can't be a file name, **WHEN** either
  button is clicked, **THEN** a message under the name says so, and the name
  stays in the box.
- Below it, every bid is listed by name with the date and time it last
  changed, newest first. Clicking one opens its page.

**A bid's page**, `/bids/<name>`, draws its tasks on the board and fills the
window below the bar.

- The bar holds the bid's name and how many of its tasks are done, such as "2
  of 129 done". Boxes and gates aren't counted. While links run in a circle,
  it also carries a red **contains a loop** badge.
- **Renaming.** Clicking the bid's name in the bar turns it into a box with
  the name selected. Enter renames the bid file and the page's address
  follows. Escape, or clicking outside the box, leaves the name as it was.
- **GIVEN** the new name is taken by another bid, in any mix of capitals, or
  can't be a file name, **WHEN** Enter is pressed, **THEN** a message says so
  and the box stays open. A change of capitals alone is a rename.
- **GIVEN** something else changed the bid file since the page read it,
  **WHEN** Enter is pressed, **THEN** the bid isn't renamed and a message says
  so.
- **GIVEN** a bid is open in two pages, **WHEN** one renames it, **THEN** the
  other's next save fails with a message that the file isn't there.
- Renaming adds no event to the bid file.
- The server works out the board: which tasks show, how gates and boxes stand
  (section 4), and where everything goes (section 5). Text is wrapped from a
  table of the fonts' character widths, `priv/fonts/archivo_medium_widths.json`.
- The board draws task cards, boxes, temporary groups, gates, links and the
  Next Up Band as section 5 describes, with ranking always applied.
- A card, and a box's heading, has a tick box. A box completed by its contents
  shows a derived tick that can't be clicked.
- **Completed tasks hidden / shown** appears while the bid holds finished
  work, and **Snoozed tasks hidden / shown** while it holds snoozed work. Both
  kinds are hidden when the page opens.
- The mouse wheel zooms around the pointer. Dragging empty board with the left
  button, or anything with the middle button, pans.
- The whole board is fitted to the window when the page opens and when the
  window is resized.
- **Fit Next Up** frames the Next Up Band and stays on, following the band
  after every change, until you pan or zoom (section 9). It is disabled while
  nothing is outstanding.
- **GIVEN** Fit Next Up is off, **WHEN** a task is ticked or unticked, **THEN**
  that task keeps its place on screen while the board rearranges around it. If
  it left the board, its box keeps its place; failing that, whatever was
  nearest the middle of the view does.

**Editing on the board.** Every change saves at once. These work as section 6
describes, with the differences given here.

- **Selecting.** Clicking a task, box or gate selects it: its details open on
  the right and its buttons rise at the bottom. Clicking it again, empty board
  or the details' **×**, or pressing Escape, closes them.
- **The details** hold the description with its tick box, **Type** (Task or
  Gate), **Group**, **Width** and **Tags** for a task, **Hide when cleared**
  for a gate, the **In** and **Out** links, the permanent note, and the notes
  with their *list in notes panel* tick. A text box saves as the cursor leaves
  it. Escape in one puts its saved text back.
- **Group** puts a task in a box, or takes it out, and **Add** beside it makes
  a new task inside the selected one.
- **GIVEN** a checklist task sits in a temporary box, **WHEN** it is taken out
  or the box is deleted, **THEN** it goes back to its permanent box.
- **The buttons** are **Add Prerequisite**, **Add Dependent**, **Temporary**
  and **Delete**, for a task, a box and a gate alike, **Tunnel Vision** and
  **Snooze** for a task and a box, and **Temp Group** for a task.
- **GIVEN** **Add Prerequisite**, **Add Dependent** or **Put in a box…** is
  clicked, **WHEN** the link bar opens, **THEN** whatever can't be picked is
  dimmed, and its tooltip says why. Clicking a task on the board or in the
  bar's matches picks it, and **Create** or Enter makes a new one of the name
  typed. Add Prerequisite offers the tags tasks carry too. Cancel or Escape
  goes back to the task.
- **Delete** turns red on the first click and says above it what it will do,
  and for a checklist task that it goes for every bid. The second click
  deletes.
- **GIVEN** a deleted task's links are rejoined, **WHEN** the task or either
  link belongs to this job only, **THEN** the rejoined link does too. A
  tag-link into the deleted task is rejoined as a tag-link.
- **Links.** Clicking a link selects it and opens a card naming its ends, with
  **Permanent** or **Temporary**, and **Delete link**. A tag's lines are
  selected together, and act as the one tag-link they stand for.
- **Checklist items** in the notes on cards and boxes tick with a click.
- **Adding.** The round **+** at the bottom, or N, adds a task and selects it,
  ready for its name to be typed.
- **Permanent mode** in the bar turns red while on, with a red frame around
  the window. While it is off, new tasks and links are temporary.
- **Undo** in the bar, or Ctrl+Z outside a text box, takes back the latest
  change, up to 40 of them since the page opened. Ticks count as changes. It
  adds the opposite events to the bid file (section 3, "Bid events").
- **GIVEN** something else changed the bid or the checklist since the page
  read it, **WHEN** an edit is made, **THEN** the edit is made to the files as
  they are, and Undo reaches back to that point only.
- The keys are N, /, T, Delete, Escape and Ctrl+Z, and in the text boxes those
  listed under "Keyboard shortcuts" (section 9).

**Snoozing.** **Snooze** swaps the task's buttons for the snooze row, which
works as section 6, "Snoozing", describes, with these particulars.

- The day count takes 1 to 9999. **GIVEN** anything else is typed, **WHEN**
  **Snooze** is clicked, **THEN** the browser says what the count takes and
  the row stays open.
- A wake date reads as "Thu 15 Oct", with its year when that isn't this one.
- **GIVEN** snoozed tasks are hidden, **WHEN** a task is snoozed, **THEN** it
  leaves the board and its details close. Its box keeps its place on screen.
- **GIVEN** a hidden snoozed task, or a task in a snoozed box, is selected,
  **WHEN** its details open, **THEN** they hold its wake date and **Show it**.
- **GIVEN** a bid's page is open, on the board or the list, **WHEN** midnight
  passes, **THEN** what was snoozed until that date comes back within half a
  minute, and a message says how many tasks woke up. Midnight is New York's,
  as set in `compose.yaml`.
- Waking up at midnight is not an Undo step.

**Temporary groups.** These work as section 6, "Temporary groups", describes,
with these particulars.

- **Temp Group** steps through three states: a click opens the Temp Group
  List, a second adds the field for a new group's name, and a third closes
  them. With no group in use, the list says how to name one.
- On a window narrower than 640px, the list stands above the buttons.
- The task stays selected once it is parked or taken out.
- A group's **+** adds a task named "New task", with the name selected to be
  typed over. Escape takes it away again, as with any task just added.
- Clicking a group's box, anywhere but a task or its **+**, opens its panel on
  the right with its name, **Column** and **Tasks**, and outlines the box.
- **GIVEN** a group's panel is open, **WHEN** its last task is taken out or
  deleted, **THEN** the panel closes.
- Parking, a rename and a column change are each saved as events in the bid
  file (section 3, "Bid events").

**Tunnel Vision.** It works as section 6, "Tunnel Vision", describes, with
these particulars.

- **Tunnel Vision** sits in the bar, ahead of **Search**, and **Start!** beside
  it while picking. The bar's button and the task card's both carry the
  Tunnel Vision icon: the arched mouth of a stone tunnel. While picking, the button is red and **Search** is
  disabled. A picked card's number is a red badge on its top-right corner.
- The task card's **Tunnel Vision** button stands between **Temporary** and
  **Snooze**. On a task it opens the Tunnel Vision screen, and on a box
  Group Tunnel Vision. A gate has none.
- **GIVEN** a task is selected, **WHEN** T is pressed, **THEN** it does what
  the task card's **Tunnel Vision** button does. **GIVEN** nothing is
  selected, **WHEN** T is pressed, **THEN** the Tunnel Vision opened last
  opens again: the screen on the remembered pick, or Group Tunnel Vision on
  its box.
- The browser remembers each bid's pick, whether its screen was open, and
  the Tunnel Vision opened last, by the bid's name. Renaming the bid takes
  them along.
- The screen's cards hold the description and the **↑**, **↓** and **×**
  buttons on one row, and the notes below in the same text boxes as the
  details. A completed card is drawn at half strength.
- The scratchpad stands to the right of the cards, and below them on a window
  narrower than 1024px.
- **GIVEN** the screen is open, **WHEN** a key is pressed outside its text
  boxes, **THEN** the board's own keys do nothing.
- **Group Tunnel Vision** darkens the board to the theme's `neutral` colour,
  draws the Next Up Band beneath the box, and dims and disables the round
  **+**. The bar stays as it is.
- **GIVEN** Group Tunnel Vision's box is finished, **WHEN** finished work is
  hidden, **THEN** the dark board says that everything in the box is
  finished.

**Searching the board.** **Search** in the bar, or `/`, drops the Search Card
from under the bar at the top left, with the cursor in its box. It works as
section 6, "Search", describes, with these particulars.

- It looks through what is on the board: the names, permanent notes and notes
  of tasks, boxes and gates, and the names of temporary groups. Capitals make
  no difference.
- The box shows how many it found, such as "3 found", or "none". After a
  step it shows which one you are at, such as "2 of 3".
- Next and Previous bring a match to the middle of the board, left to right
  and then top to bottom, and go round at the ends. Stepping turns Fit Next Up
  off.
- **GIVEN** the match last stepped to has left the board, by being ticked for
  instance, **WHEN** Next is clicked, **THEN** the one after it comes up.
- **GIVEN** the Search Card is up, **WHEN** the link bar opens, **THEN** the
  card waits out of sight, with its matches still marked, until the link bar
  closes.
- Switching to the list ends the search.

**The list**, `/bids/<name>/list`, shows the same bid as a plain list. **List**
and **Board**, at the right of the bar, switch between the two.

- The tasks sit in sections: one per temporary group, in name order; one per
  box, in file order; then **Ungrouped**. A task in a temporary group is
  listed there rather than under its box. Tasks keep their file order.
- Each task has a tick box and its description. A finished one is struck
  through and faded. A snoozed one carries a badge with its wake date.
- A box's heading has a tick box of its own. A box completed by its contents
  shows a derived tick that can't be clicked.

**On both**, a tick works the same way.

- **GIVEN** a bid is open, **WHEN** a task's tick box is clicked, **THEN** it is
  ticked or unticked and saved to the bid file at once. The tick box shows
  what is saved.
- **GIVEN** something else changed the bid or the checklist since the page
  read it, **WHEN** a task is clicked, **THEN** the tick is added to the files
  as they are, and the page shows both changes.
- **GIVEN** a save fails, **WHEN** a task is clicked, **THEN** the tick box
  stays as it was and a message says why.
- **GIVEN** a bid can't be opened, **WHEN** its page is visited, **THEN** the
  home page shows with a message saying why.

### Node fields

| Key               | Type                   | Meaning                                            |
| ----------------- | ---------------------- | -------------------------------------------------- |
| `uuid`            | string, required       | Identity. Must be unique                           |
| `description`     | string                 | What the task is                                   |
| `done`            | true                   | Completed. Never written for a gate                |
| `gate`            | true                   | A milestone, not work. Drawn as a circle           |
| `group`           | uuid                   | The "group-task" this task sits within. One level only |
| `tempGroup`       | string                 | Parks the task in a named display-only group       |
| `projectSpecific` | true                   | Marked temporary: belongs to this job only, kept whole in the bid file |
| `notes`           | string                 | Per-job scratch, kept in the bid file              |
| `details`         | string                 | Permanent note, carried job to job in the checklist file |
| `detailsChecked`  | string[]               | Bid file only: the text of each checklist item ticked on this job in a checklist task's permanent note |
| `itemIds`         | object                 | Checklist file only, written by the Phoenix project: the ids of reworded checklist items in the permanent note, by text (section 3, "Checklist item ids") |
| `pinned`          | true                   | List this task's note in the Notes panel           |
| `tags`            | string[]               | Free-text labels this task carries, matched by a tag-link (section 6, "Tag-based links"). Not valid on a gate |
| `width`           | positive integer       | How many columns the task's card spans on the board (section 5). Written only when greater than 1; absent means 1. Not valid on a gate |
| `hideWhenCleared` | true                   | Gate only: the filter hides the gate once none of its prerequisites is left on the board (section 4) |
| `template`        | true                   | A template task (section 6, "Template tasks"). Carried job to job in the checklist file |
| `outrankedBy`     | uuid[]                 | The tasks ranked directly above this one (section 6, "Ranking"). Written only when non-empty. Not valid on a gate or a template |
| `snoozeUntil`     | date `YYYY-MM-DD`      | Snoozed until the start of this local date (section 6, "Snoozing"). Written only while that date is still to come. Not valid on a gate or a template. Marking the task complete clears it |

`review: true` is the old spelling of `tempGroup: "Review"`. It still loads and
is rewritten on the next save.

`parent` is the old spelling of `group`. It still loads and is rewritten on the
next save.

A `focus` or `landmark` field on a node loads without effect and is dropped
on the next save.

`rank` (a fractional-index key) is the old spelling of `outrankedBy`. The
tasks carrying one load as a single chain: sorted by key, compared character
by character (uuid order between equal keys), each is ranked directly below
the one before it. It is rewritten as `outrankedBy` on the next save.

### Edge fields

| Key          | Type           | Meaning                                           |
| ------------ | -------------- | ------------------------------------------------- |
| `from`, `to` | uuid, required | Direction of dependency: `from` must finish first |
| `fromTag`    | string         | Names a tag instead of one task; stands in for `from` — see section 6, "Tag-based links" |
| `temp`       | true           | A link that belongs to this job only, kept in the bid file |

### Rules on load

- In the bid file, a node entry whose `uuid` names a checklist task is read
  for its job fields only; any other field on it is ignored and left off
  the next save. An entry naming a template is ignored the same way. An
  entry with a `details` and no `detailsChecked` has the checklist items
  ticked in that `details` read as its `detailsChecked`.
- In the bid file, a node entry naming no checklist task and not marked
  temporary is dropped, and the nav says so.
- In the bid file, a link not marked temporary whose ends are both
  checklist tasks is ignored and left off the next save; the checklist
  file's links stand.
- In the checklist file, a job field (`done`, `notes`, `tempGroup`,
  `snoozeUntil`, `projectSpecific`, `detailsChecked`) is ignored, as is
  `temp` on a link, and each is left off the next save; a ticked checklist
  item in a permanent note is read as unticked.
- A node with no `uuid` is an error; a duplicate `uuid` is an error.
- An edge names either `from` or `fromTag`, never both; one of the two, plus `to`, is
  required, and `to` must still name a node that's there.
- An edge naming a node that isn't there is dropped, and the nav says so.
- A gate can neither hold nested tasks nor sit inside a box.
- A `width` that isn't a positive integer, or a `width` on a gate, is an error.
- Nesting is one level deep. A task inside a box cannot itself hold tasks.
- A template is a plain task: `gate`, `group`, `done`, `tempGroup`,
  `projectSpecific`, or a task nested inside it, is an error.
- A template sits at neither end of a link. An edge naming a template in
  `from` or `to` is dropped, and the nav says so.
- Self-links and duplicate links — including a duplicate tag-link naming the same tag
  and `to` — are dropped.
- An `outrankedBy` on a gate or a template is an error. An `outrankedBy`
  entry naming the task itself, a task that isn't there, a gate or a
  template is dropped, and the nav says so; a repeated entry is dropped.
  Ranks that close a loop (a task ranked above itself through a chain) are
  an error. An `outrankedBy` entry pairing a group with a task it holds is
  dropped, and the nav says so.
- A `snoozeUntil` on a gate or a template, or one that isn't a
  `YYYY-MM-DD` date, is an error. A `snoozeUntil` whose date has already
  arrived loads as awake and is left off the next save.

---

## 4. Derived state

Nothing below is stored. It is worked out on every load and never saved.

**A box is complete** when it says so itself, or when every task inside it is
complete. A box completed by its contents shows a derived tick that cannot be
clicked off directly.

**A gate is cleared** when it has at least one prerequisite and every one of them
is complete (a cleared gate counts as complete for the gate behind it). A gate
with no prerequisites is never cleared. A tag-link contributes one
prerequisite per task currently carrying its tag; naming a tag nothing
currently carries contributes none, the same as having no prerequisites at
all (section 6, "Tag-based links").

**A gate is spent** — and, unless it is flagged `hideWhenCleared`, only then
may the filter hide it — when it is cleared
*and* everything it touches on both sides is complete. A cleared gate that still
feeds outstanding work stays on the board, drawn faded, because the work waiting
behind it still wants the marker.

**A gate flagged `hideWhenCleared` follows a simpler rule:** the filter hides it
whenever it has at least one prerequisite and none of those prerequisites is
left on the board — each one is hidden, whether finished, snoozed or inside
a closed box. What the gate feeds plays no part. The check runs in link order, so a
flagged gate whose only prerequisites are other hidden gates is hidden too.
With finished work shown, its prerequisites stay on the board and so does the
gate, drawn faded once it is cleared, like any other cleared gate.

**A task is snoozed** while its own `snoozeUntil` date, or that of the box
holding it, is still to come. A snoozed task is outstanding all the same:
it is not complete, so a gate waiting on it stays uncleared.

**A gate with no visible link on either side is dropped** from the view. It marks
nothing, and it is never removed from the file.

---

## 5. The board

### Layout

- Left to right by dependency. A task sits one column right of its latest
  prerequisite.
- Every task lays out on one shared column grid. **Boxes are not laid out** —
  their members are, and the box is drawn around wherever they land. This is what
  lets a box begin in the first column and still reach a member far to the right.
- Each box reserves a band across every column it spans, so nothing that isn't
  its own can come to rest inside it.
- Columns are as wide as their widest member, and each column's contents are
  centred within it.
- **Wide tasks.** A task with a `width` of N sits in its own column and spans
  that column plus the N − 1 columns to its right. Its card stretches across
  all of them, gaps included, and its description and notes wrap at that
  wider measure, so the card is shorter. The card counts as a member of every
  column it spans: it reserves its band in each, and each of those columns'
  springs pull on it, the same as a box spanning several columns. A task fed
  by a wide task sits one column right of the last column the wide task spans.
  A wide task inside a box widens the box to hold it.
- **Links run level wherever they can.** Once every task has its column, the
  board is worked left to right and each task and each box slides up or down
  so the end of its incoming link sits level with the other end — the link
  runs straight across. With several incoming links, it lines up with the
  middle one — with an even number, the upper of the two middle ones — so
  one of them runs level rather than all of them splitting the difference. A box moves as a whole, carrying its members with it, and lines
  up by its own link ends, so a link from one box to another runs level
  between the two box edges. A task or box only settles in space nothing else
  holds; when the level spot is taken, it takes the free spot nearest to it.
- **GIVEN** two or more tasks or boxes in the same column, **THEN** they sit
  as close together as possible, as if springs between neighbours drew them
  together. Each column reads as one tight stack, neighbours separated by
  the standard gap between cards. Pulling a column together outranks
  running a link level: level links decide the order of a column's stack
  and where the stack sits up and down the page, and a link runs level only
  where that leaves its column tight. A box is a neighbour in every column
  it spans, so the springs in all of those columns pull on it at once.
- **Left-most columns pull hardest.** When two columns' springs pull a box
  different ways, the column further left wins, and the columns to its right
  make do with the space left over. The Next Up Band's column and those
  beside it are the tightest stacks on the board, so all the current tasks
  sit together where they can be read at a glance.
- **Everything draws in toward the middle.** Once everything is placed, each
  box and each task outside a box slides up or down toward the board's
  horizontal midline — halfway between the board's top and bottom — taking
  the free spot nearest the midline, on either side of it, whenever that
  spot is nearer the midline than where it sits. A box's members move with
  it. A box or task hops over whatever lies in its way when there is room
  for it on the far side, so gaps between the boxes and tasks in its columns
  fill up and the board reads as one dense block. Those nearest the midline
  move first, and the pass repeats until nothing can move further in. While
  ranking is shown (section 9), a box or task never moves past a task or box
  it is ranked against in a column they share.
- Inside a box, members line up the same way: a member fed by another member
  of the same box sits level with it (the middle one, if several), the rest
  stack from the top of the box, and the box grows to hold them.
- A task parked in a temporary group is held out of the first column, unless
  its group has a column set (section 6, "Temporary groups"), in which case it
  sits in that column.
- A task or gate fed by a tag-link sits one column right of the latest task
  currently carrying that tag — the same rule an ordinary prerequisite earns it.
- **Crowded columns spill right by rank.** While ranking is shown
  (section 9), once every task has its column from the rules above, the
  board's first three columns are worked left to right, starting with the
  left-most. **GIVEN** one of the first three columns holding more than
  three tasks, **WHEN** the board is laid out,
  **THEN** its outranked tasks — each one outranked by another task in the
  same column — move one column right, lowest first, one at a time, until
  the column holds three tasks or none of its tasks is outranked by another
  task there. The lowest is the task outranked by the most tasks in its
  column, with ties broken by uuid order. A task outranked by nothing in its
  column never moves this way, so a column can keep more than three tasks,
  and two tasks in separate chains never push each other out. A task moved this way pushes whatever it
  feeds right too, so each successor still sits right of it. The next
  column to the right is then checked the same way, counting the tasks
  moved into it, through the third column. The fourth column and every
  column past it hold any number of tasks: tasks spilled out of the third
  column join the fourth, and nothing spills from there. Only task cards
  count: gates,
  and tasks parked in a temporary group, are neither counted nor moved.
- **GIVEN** an otherwise empty board with four new, unlinked tasks (A, B, C
  and D) all in the first column, **WHEN** A is ranked higher than B,
  **THEN** A, C and D stay in the first column and B moves to the second.
- **GIVEN** an otherwise empty board with five new, unlinked tasks (A, B,
  C, X and Y) all in the first column, **WHEN** A is ranked higher than X
  and B is ranked higher than Y, **THEN** the first column holds A, B and C
  and the second column holds X and Y.
- **GIVEN** four tasks (A, B, C and D) in the fourth column, **WHEN** A is
  ranked higher than B, **THEN** all four stay in the fourth column.
- **Spilled tasks outrank the rest.** For spilling, a task's **spill
  count** is the number of times the rule above has moved it one column
  right during this layout; being pushed right as the successor of a moved
  task leaves the count as it is. Within a column, between two ranked
  tasks, the one spilled more times outranks the other, whichever chains
  they belong to; between two with the same spill count, the one ranked
  above the other, directly or through a chain of ranks, outranks it.
  Unranked tasks neither outrank nor are outranked. This is the meaning of
  "outranked" in the rule above; the stored ranks themselves stay as they
  are.
- **Ranks order a column's stack.** While ranking is shown (section 9),
  **GIVEN** two tasks in the same column and **GIVEN** they are both ranked
  relative to each other, **THEN** the higher ranked one will be positioned
  above the other. Two tasks are ranked relative to each other when one is
  ranked above the other, directly or through a chain of ranks, with a
  group's ranks passing to its members (section 6, "Ranking"). A box ranked
  against a task or another box in its column stacks above or below it the
  same way, and members stacked inside a box follow the same rule. Tasks not
  ranked relative to each other keep the order their level links give them.

### Loops

A loop has no left-to-right reading. The links that close one are found with a
depth-first walk and set aside for layering; everything else lays out normally,
so one bad link misplaces its own arrow rather than collapsing everything
downstream of it into the first column.

The nav shows a red `contains a loop` badge. Hovering it paints the ring's links
red and fades the rest of the board, task cards off the ring included. Clicking it zooms to the
ring. The badge is inert, with an explanatory tooltip, when the loop lies
entirely inside work the filter has hidden.

### Next Up Band

The **Next Up Band** (see Definitions) is tinted on the board as a vertical
band captioned **Next up**. It always sits on one column: the left-most
column holding an incomplete, awake task outside a temporary group. Tasks parked in
a temporary group play no part in it, so a group set to sit before the band
(section 6, "Temporary groups") leaves the band where it is. Snoozed tasks
play no part in it either, even while the nav's Snoozed button shows them (section 6,
"Snoozing"). Gates play no
part in it either: a gate isn't
work the estimator can pick up, so an outstanding gate never anchors the
band on its column, and a gate sharing the band's column doesn't stretch
it. Left and right, the band fits tightly around that column's own task
cards. Top and bottom, it carries a much wider
margin — five times the left/right one — and a task that belongs to a task
group pushes the band past that box's own top and bottom on top of that
margin, header and footer included, so the tint isn't cut short partway
through it. The band is painted over the boxes and the gates and under the
task cards, so it tints evenly — except in group Tunnel Vision, where it
sits darkened beneath the boxes (section 6, "Tunnel Vision").

### Links

- Ordinary links pass behind the boxes; links touching a nested task ride over
  the box wall, so a link going into a box can't be mistaken for one passing by.
- A link running right to left is drawn as a loop-around.
- Temporary links are dotted.
- A tag-link is drawn as one line per task currently carrying its tag, fanned
  into whatever it feeds, in a dash pattern of its own — distinct from an
  ordinary link and a temporary link's dots. See section 6, "Tag-based links."
- **Task cards sit on top of every link.** The board is two layers: an SVG
  drawing holding the links, arrowheads, group boxes, gates, temporary groups
  and the Next Up Band, and above it a layer of task cards, each one an HTML
  element. Every link passes beneath every task card, a link into a nested
  task included. The card layer pans and zooms in step with the drawing
  beneath it, so each card stays exactly where the layout puts it. The
  cards zoom by being laid out again at their on-screen size, so their text
  stays as crisp as the drawing's at every zoom level.
- **A box's own title draws above every link and every box** — no link covers
  it, even a link riding over the box wall. The rest of the box (its body,
  its ports) keeps its normal place in the drawing's stacking order; only the
  title itself is held above the links. Task cards sit above it, like
  everything else in the drawing.

---

## 6. Working the board

### Completion

- A tick box on each card. Ticking a task off hides it while the finished-work
  filter is on.
- Ticking a box off closes it — but only while finished work is hidden. Asking to
  see finished work means seeing what is inside it.
- Marking a snoozed task or box complete clears its snooze in the same
  step (section 6, "Snoozing"); Undo restores both together.
- A task group is hidden when every task inside it is either complete or
  parked in a temporary group (see "Temporary groups" below), which draws
  the task in its own box. While finished work is shown, a completed task
  still counts as something to show, so the group stays on the board unless
  every task inside it is parked. A box — task group or temporary group —
  whose every task is off the board, at least one of them snoozed, is
  hidden too.

### Reactivate

**Reactivate** reopens a finished piece of work and everything that was
built on it — for when a quote or a takeoff changes and the pricing and
proposal work after it has to be done again. It is offered in two places:

- **A task, box or gate** — *Reactivate* in the ⋯ menu of its Node Details
  Flyout. The task itself is reopened, along with everything downstream of
  it.
- **A tag** — a **↻** button on each tag chip in the flyout's Tags row.
  Every task carrying the tag is reopened, along with everything downstream
  of each of them.

"Downstream" follows every link out, through as many steps as the chain
runs: a task's successors, their successors, and so on. It follows
tag-links too — a task carrying a tag feeds whatever that tag links into.
Links into a box feed every task inside it, so a box reached this way is
reopened along with all of its tasks. A task inside a box reached this way
also reopens that box and carries on through the box's own links out, while
the box's other tasks keep their status. A gate is passed through, never
ticked — it reopens by itself once work before it is open again. Templates
play no part.

The whole reactivation is one Ctrl+Z step,
and a status message says how many tasks it reopened. When nothing it reaches
is complete, it says so and changes nothing.

### Prereq chain

The **Prereqs** view narrows the board to one thing and everything it
waits on, hiding the rest — for seeing exactly what stands between the
estimator and a given milestone.

A **Prereqs** toggle button sits on the Task Card of a task, box or gate
(section 6, "Task Card") and on the link details card, so it always acts
on the item it sits with:

- Clicking it shows that item's chain, switching straight over from any
  other item's chain on show. Selecting a fanned line standing for a
  tag-link picks the tag-link as a whole.
- While the view is built for that item, its Prereqs button shows as on —
  pressed, on the Task Card, like Temporary beside it; the `primary` colour
  on the link details card — and clicking it again shows the whole board.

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
view. A link into a box is a
prerequisite of every task inside it, so a task inside a box brings in the
box's own predecessors as well; the box is drawn around whichever of its
tasks are in the chain, and its other tasks stay hidden. A gate is passed
through like any task. The walk follows the links stored in the file, so a
task parked in a temporary group still brings in its prerequisites, even
though the board leaves those links undrawn. Templates play no part.

While the view is on:

- Only the chain is drawn, laid out on its own by the usual rules
  (section 5), so it packs together rather than leaving gaps where hidden
  work would sit. The Next Up Band and Fit Next Up work from what is drawn.
- The finished-work filter still applies: completed work in the chain stays
  hidden while the filter hides finished work, and shows when it doesn't. A
  box drawn only to hold chain tasks is shown only while at least one of
  those tasks is.
- The chain is worked out afresh on every redraw, so a link added, removed
  or retagged while the view is on grows or shrinks the chain to match.
  Selecting, editing, ticking and Undo work as usual on whatever is drawn.

- **GIVEN** the Prereqs view turns on, **WHEN** the chain is drawn,
  **THEN** the board's background darkens to near-black around it, exactly
  as group Tunnel Vision's does (section 6, "Tunnel Vision"), and the Next
  Up Band dims with it.
- While the view is on, a round **×** button sits in the board's top-right
  corner, like group Tunnel Vision's — just left of the Node Details
  Flyout while that is open. Clicking it turns the view off.

Turning the view on or off frames the board to what is drawn, exactly as
the whole-board fit does (section 9). The view turns off — showing the whole board — when
the chained item's own Prereqs button or the **×** is clicked, when Escape is pressed
with nothing else open for it to close first (section 9), when the item it
is built for is deleted, and when a file is opened or closed. It is a view,
never an edit: nothing about it is saved, and it is not a Ctrl+Z step.

### The finished-work filter

One of the nav's view toggle buttons (section 9, "View controls"), shown
while the board holds any completed work, out-of-scope work or spent gates.
Its label is led by an icon of two staggered checkboxes: an empty one at
the top left and a ticked one set below and to its right — towards half
past four — overlapping its corner and drawn in front of it. By default it reads "Completed tasks hidden", hiding completed work and
spent gates. Clicking it shows that work instead: it then reads "Completed
tasks shown", in the theme's `primary` colour. It is a view, never an edit: the whole document
stays in memory and is what gets saved.

### Node Details Flyout

Clicking a task opens a right-side flyout, closing any other right-side
flyout that was open. Its fields scroll inside the flyout instead of growing
past the top of the screen, no matter how tall the panel gets.

The flyout closes by clicking empty canvas, clicking the open task again, or
Escape.

The flyout opens with the description, editable in place, with a large
checkbox to its left. The checkbox shows the task's status —
ticked when complete, empty when open — and clicking it marks the task
complete or reopens it, the same as the card's tick box on the board. Its
tooltip says what a click will do; for a task holding a box, that includes
that completing it closes the box and hides what's inside. It is disabled
(still showing the state) when there is nothing to toggle directly: on a
gate, which clears itself once nothing it waits on is outstanding, and on a
box whose completion comes from everything inside it being finished — its
tooltip gives the reason.

- **GIVEN** the cursor is in the description, **WHEN** Tab is pressed,
  **THEN** the description is saved and the cursor moves to the Notes box.
  For a template, Tab moves on as usual.

Directly below the description sits the **⋯** button, which opens the ⋯
menu (see below).

Below that, it holds:

- **Group** — an ungrouped task gets a search to put it in one; an already-grouped
  task shows the box's name with an × to take it out, and a Reassign button
  reopening that same search to put it in a different one
- **Hide when cleared** — gates only: a tick that sets `hideWhenCleared`
  (section 4), letting the filter hide the gate once none of its prerequisites
  is left on the board, even while work behind it is still outstanding. A task has no
  Hide when cleared row
- **Width** — tasks only: a number field holding how many columns the task's
  card spans (section 5, "Wide tasks"), reading 1 for a task with no `width`.
  It takes a positive integer; committing it (Enter or leaving the field)
  applies the width and redraws the board as one Ctrl+Z step, and anything
  else — blank, zero, negative or fractional — puts the previous value back.
  Setting it to 1 removes `width` from the task. For a task holding a box, the
  width applies while the task is drawn as a card
- **Tags** — only the tags this task carries, each as a chip holding the
  tag's name, a **↻** that reactivates the tag (see "Reactivate" above) and
  an **×** that removes it from the task, followed by a **+** button that opens the tag picker (see below). Tags the
  task doesn't carry never appear in the flyout itself
- **In** and **Out** — the real links, each removable
- **Ranked above** and **Ranked below** — tasks only: the tasks ranked
  directly above this one, and the tasks ranked directly below it (section
  6, "Ranking"), each listed by its description. Clicking a row opens that
  task. An empty list reads *None*. Both lists show the same whether ranking
  is shown or hidden
- **Permanent note** — shown when the task has one, or added from the ⋯ menu
- **Notes** — per-job, with a tick to list it in the Notes panel. The text
  box shows only the note itself, and is blank until something is typed. The tick
  can be set or cleared at any time, including before any note text has been
  entered; emptying the note text leaves the tick as it is. A ticked task
  appears in the Notes panel once its note has text

The **⋯ menu** holds *Add permanent note*, *Duplicate* (see below), *Make
template* (see "Template tasks" below), *Reactivate* (see "Reactivate"
above), and the *task / gate* switch.

Deleting a task rejoins its parents to its children so the chain isn't broken.
Deleting a box frees what it held rather than deleting it.

#### Tag picker

The Tags row's **+** button opens a modal over the board listing every tag
any task in the file currently carries, sorted alphabetically, each shown as
selected or not for this task. Clicking a tag toggles it on or off for the
task. A field at the bottom takes a new tag name; entering it adds that tag
to the task and to the list, selected. Each change applies to the task the
moment it's made — there's no separate save or cancel — and the flyout's
Tags row updates to match while the modal is open. A tag toggled off stays
listed until the modal closes, even when no task carries it any more, so it
can be toggled straight back on.

The modal closes three ways: its **Close** button, a click anywhere outside
it, or Escape. Closing keeps every change made.

Gates can't carry tags, so a gate's Tags row shows a short "not used for
gates" note and no **+** button.

### Task Card

Clicking a task also raises a **Task Card** from the bottom edge of the
board, horizontally centred, sitting over the **+ Task** button and
covering it. Its bottom edge rests flush on the bottom of the viewport,
with square bottom corners and rounded top corners. It is borderless, a
single solid block of colour, with the shadow every `info`-coloured card
shares (the Task Card, the Search Card, the Templates Card and the nav
card): a tight, darker, crisp-edged shadow cast down and to the right along
its bottom and right edges, over a large soft shadow spreading evenly all
the way around it. It is low: just its row of buttons with a little
padding above and below, tall enough for the three buttons stacked in it. It pops up as the Node Details Flyout opens: it rises from the
bottom edge while growing from a smaller size, its bottom edge held on the
viewport, swells slightly past its full size, then settles back to rest,
all in about a fifth of a second. It slides back down as the flyout
closes. With reduced motion turned on in the operating system, it appears
and disappears at once.

- **GIVEN** the Task Card pops up, **WHEN** it rises, **THEN** the + Task
  button pops down out of view at the same moment, shrinking toward the
  bottom edge as it drops.
- **GIVEN** the Task Card is up, **WHEN** it slides back down, **THEN** the
  + Task button pops back up at the same moment: it rises from the bottom
  edge while growing, swells slightly past its full size, then settles,
  just as the Task Card does when it pops up. Its background is the theme's `info` colour
(`bg-info`), the same as the + Task button's. It holds a **Tunnel Vision** button (section 6,
"Tunnel Vision", "From the Task Card" for a task and "From a group's Task
Card" for a group). A task's Task Card also holds the task's two link
buttons in their own column to the right of the button stack described
below: **Add Prerequisite** on top and **Add Dependent** beneath it
(section 6, "Links"), styled like the buttons in that stack: plain white
labels on the card's background. Each carries an arrow ahead of its label, pointing
the way the board runs: **Add Prerequisite** a left-pointing arrow, towards
where prerequisites sit, and **Add Dependent** a right-pointing arrow. Both
arrows are drawn with a bold, heavy stroke. Beneath them in that same
column sit the task's two rank buttons (section 6, "Ranking"): **Rank
Higher**, led by an up-pointing arrow, and **Rank Lower** beneath it, led by
a down-pointing arrow, both arrows drawn with the same bold stroke. Beneath
**Rank Lower** in that same column sits **Temp Group** (section 6,
"Temporary groups", "From the Task Card"), led by a dashed rounded square,
styled like the rest of the column. A group's Task
Card holds **Tunnel Vision** alone; a group's links start from the ports on
its box. A task's, group's and gate's Task Card also holds a
**Temporary** button, stacked directly above **Tunnel Vision** where that
is shown, in the same spot otherwise. A task's, group's and gate's Task
Card holds a **Prereqs** button (section 6, "Prereq chain") at the top of
that same stack, directly above **Temporary**, styled like the rest of the
stack. It carries a small icon ahead of its label: two small circles on
the left, each joined by a line to a larger circle on the right. A task's and a group's Task Card
also holds a **Snooze** button, stacked directly below **Tunnel Vision**.
Every Task Card holds a **Delete** button at the foot of that same stack,
so the column reads: Prereqs, Temporary, Tunnel Vision, Snooze, Delete. Delete
carries a trash-can icon ahead of its label, **Delete**. Its tooltip
reads *Delete task* for a task, a group or a gate, and *Delete template*
for a template. A gate's Task Card holds Prereqs, Temporary and Delete; a
template's holds Delete alone.

- **Snooze** shows as pressed while the task or box is snoozed. It
  carries a small "zZZ" icon ahead of its label: three line-drawn Zs
  stepping up and to the right, each larger than the one before. The label
  reads **Snooze**, or **Snoozed** while pressed, keeping one fixed width
  sized to its longer label. Clicking it swaps the Task Card's buttons for
  the snooze row (section 6, "Snoozing").
- **Temporary** is a toggle, pressed while the task belongs to this job
  only. It carries a small icon ahead of its label: a rounded square
  crossed by diagonal lines, like a temporary card's stripes. Clicking it
  while the description is being edited saves the description, applies
  the change (the card's stripes included), and puts the cursor back in
  the description where it was, so typing carries on.
- **Temporary**, **Tunnel Vision**, **Snooze** and **Delete** are styled
  like the nav card's buttons: plain white icon and label straight on the
  card's `info` colour, left-aligned, showing a button shape only on hover
  (a faint white wash), while being clicked, and when activated.
  **Temporary** and **Snooze**, when pressed, look depressed: a darker
  wash with an inset shadow along the top edge.

- **GIVEN** the Delete button is clicked once, **WHEN** that first click
  lands, **THEN** the button fills red (the theme's `error` colour) and its
  tooltip says what the delete will do ("Delete, rejoining 2 parents to 3
  children — click again", "Delete, freeing 2 nested tasks — click again",
  "Delete task and 1 link — click again", "Delete task — click again" or
  "Delete template — click again"), and nothing is deleted yet.
- **GIVEN** the Delete button is red, **WHEN** it is clicked again, **THEN**
  the task or template is deleted. Selecting anything else first puts the
  button back to its usual colour, unarmed.

Every button outside that column is a slightly lighter
shade of the `info` colour than the card, so it stands out against it,
with white text and a drop shadow. Each button reacts to the pointer as the + Task button does: it eases
up to a slightly larger size, a touch brighter, with a deeper drop shadow,
and returns to its normal size while pressed.

- **GIVEN** a task's Task Card is up, **WHEN** **Add Prerequisite** or
  **Add Dependent** is clicked, **THEN** the Node Details Flyout and the Task
  Card close and linking begins from that task's In or Out side, exactly
  as clicking a port does on a box or gate.
- **GIVEN** a task's Task Card is up, **WHEN** **Rank Higher** or **Rank
  Lower** is clicked, **THEN** the Node Details Flyout and the Task Card
  close and rank picking begins from that task, exactly as a box's **←**
  or **→** does (section 6, "Ranking").

- **GIVEN** a task is clicked, **WHEN** the Node Details Flyout opens on
  it, **THEN** the Task Card rises with it.
- **GIVEN** a group is clicked, by its box header or its box, **WHEN** the
  Node Details Flyout opens on it, **THEN** the Task Card rises with it too.
- **GIVEN** a gate or a template is clicked, **WHEN** the Node Details
  Flyout opens on it, **THEN** the Task Card rises with it, holding its
  Delete button.

### Temporary and permanent mode

The board is always in one of two edit modes: **temporary mode** or
**permanent mode**. Every page load starts in temporary mode, and the mode
lives outside both files: switching it is a view change, never an edit, and
never a Ctrl+Z step.

- **GIVEN** the board is in temporary mode, **WHEN** a task or link is
  created, **THEN** it is marked temporary (`projectSpecific` / `temp`) and
  belongs to this job alone, kept in the bid file.
- **GIVEN** the board is in permanent mode, **WHEN** a task or link is
  created, **THEN** it is unmarked and joins the checklist file, shared by
  every bid.
- The mode covers every way a task or link is made: **+ Task** and N, a
  task named from the link bar, a task made straight into a box, the box
  made around a task, a duplicate, an injected template, a link picked or
  named from the link bar, and a tag-link. A task added with a temporary
  group's **+** and a task saved from the Tunnel Vision scratchpad are
  always temporary, in either mode. A new template is always kept in the
  checklist file (section 6, "Template tasks"), except on a from-scratch
  bid, which keeps it in its own bid file (section 7, "Starting from
  scratch").
- A task's or link's own **Temporary** toggle still flips that one item
  either way, in either mode.

**Entering permanent mode.** The nav card holds a **Permanent mode** button
on the row below **Templates** (section 9, "View controls"), led by an icon
of a padlock. Clicking it puts the board in permanent mode and closes the
nav card; while on, the button fills with the theme's `error` red.

**While in permanent mode** the whole screen carries a warning frame: a
thick band of the theme's `error` red runs around all four edges of the
window, with a soft red glow bleeding inward from it, drawn over everything
else and letting clicks pass through to whatever sits beneath. A red
**Permanent mode** tag hangs from the frame's top edge in the top-right
corner, holding the words *Permanent mode* and an **×** close button.
While the Node Details Flyout is open, the tag sits just left of it, the
way the *Saved* toast does.

- **GIVEN** the board is in permanent mode, **WHEN** the tag's **×** is
  clicked, **THEN** the board returns to temporary mode, and the frame and
  the tag go away.
- **GIVEN** the board is in permanent mode, **WHEN** the nav's **Permanent
  mode** button is clicked, **THEN** the board returns to temporary mode the
  same way.
- **GIVEN** the board is in permanent mode, **WHEN** the page is reloaded,
  **THEN** it opens in temporary mode.
- While a from-scratch bid is linked (section 7), the board stays in
  temporary mode and the nav's **Permanent mode** button is disabled.
  Linking a from-scratch bid while in permanent mode returns the board to
  temporary mode.
- While the link bar is up, the rubber band from the port is dotted in
  temporary mode and solid in permanent mode, matching the link it will
  make.

### Temporary groups

A task can be parked in a named group. Every task in the same group is gathered
into a drawn-only box named for it, its prerequisites are dropped from the
drawing, and its downstream links are kept. The box is never saved. A task
is parked, and taken back out, from its Task Card's **Temp Group** button
(see "From the Task Card" below); taking it out restores all its original
links.

A **+** control in the box's header adds a new task directly into that
group — blank description, no notes, no permanent
note, no tags, marked **Temporary** — with the group already assigned, and
opens its Node Details Flyout (see above) right away so the description can
be typed in.

#### From the Task Card

A task's Task Card carries a **Temp Group** button beneath **Rank Lower**
(section 6, "Task Card"). It opens the **Temp Group List**: a small card
standing just to the right of the Task Card, its bottom edge on the bottom
of the viewport like the Task Card's, with square bottom corners, rounded
top corners, and the same `info` colour and shadow. It holds one button per
temporary group the file is using, **Review** first and the rest
alphabetically, each styled like the Task Card's column buttons: plain
white label, left-aligned, a faint white wash on hover. The group the task
is parked in shows as pressed, with the same darker wash and inset shadow
as a pressed **Temporary**.

- **GIVEN** a task is parked in a temporary group, **WHEN** it is clicked
  and its Task Card rises, **THEN** **Temp Group** shows as pressed, with
  the same darker wash and inset shadow as a pressed **Temporary**, and its
  tooltip names the group (*In Review — click to change*). While the Temp
  Group List is open the button is red instead.

- **GIVEN** a task's Task Card is up, **WHEN** **Temp Group** is clicked,
  **THEN** the Temp Group List opens beside the Task Card and **Temp Group**
  fills red (the theme's `error` colour), its tooltip reading *New
  temporary group — click again*.
- **GIVEN** the Temp Group List is open, **WHEN** a group in it is clicked,
  **THEN** the task is parked in that group and the list closes. Clicking
  the group the task is already parked in takes it back out, with all its
  links.
- **GIVEN** **Temp Group** is red, **WHEN** it is clicked again, **THEN** a
  *new group…* field appears at the foot of the Temp Group List with the
  cursor in it.
- **GIVEN** the *new group…* field is showing, **WHEN** a name is typed and
  Enter is pressed, **THEN** the task is parked in a group of that name and
  the list closes. An empty name leaves the field open and waiting.
- **GIVEN** the *new group…* field is showing, **WHEN** **Temp Group** is
  clicked a third time, **THEN** the Temp Group List closes and **Temp
  Group** returns to its usual colour.
- **GIVEN** the Temp Group List is open, **WHEN** Escape is pressed or the
  Task Card closes, **THEN** the list closes and **Temp Group** returns to
  its usual colour.

#### Temporary Group Flyout

Clicking a temporary group's box header (anywhere but its **+**) opens the
**Temporary Group Flyout** on the right, closing any other right-side flyout
that was open. It closes by clicking empty canvas, clicking the same box
header again, or Escape. It holds:

- **Name** — the group's name, editable in place. Committing a new name
  (Enter, or leaving the field) moves every task parked under the old name to
  the new one, carrying the group's column setting with it; the box redraws
  under the new name and the flyout stays open on it. Committing a name
  another temporary group already uses merges the two groups, keeping that
  group's column setting. Escape puts the old name back; an empty name is
  refused and the old name put back
- **Column** — which column the group sits in, measured from the Next Up
  Band, as one horizontal button group with the current choice pressed:
  - **Auto** — the group sits wherever its tasks' own links put it, held out
    of the first column (section 5, "Layout")
  - **Before next up** — the column just left of the Next Up Band. When the
    band is already in the first column, everything else moves one column
    right to make room
  - **Next up** — the Next Up Band's own column
  - **After next up** — the column just right of the Next Up Band
- **Tasks** — every task parked in the group, by description; clicking one
  opens it in the Node Details Flyout

Each task in the group sits in the chosen column. The column choice
is saved with the file (`tempGroupColumns`, section 3), belongs to the
group's name, and lasts as long as some task is parked under that name. A
rename and a column change are each one Ctrl+Z step.

### Duplicating into groups

For a task that neither holds nested tasks nor is a gate — a group can't
itself be nested, and gates don't nest either — **Duplicate** opens the same
group-search picker the Group field's Reassign button uses, and can take more
than one pick: each group picked adds a removable chip below the search field,
and the field stays open
for the next pick. A **Duplicate** button under the chips confirms. Escape, or
closing the flyout, cancels without duplicating anything.

Confirming with no group picked makes one copy in place, same as before this
feature existed. Confirming with one or more groups picked makes one full copy
per group picked, nested inside that group instead of wherever the original
sits. Every copy — in place or into a group — is built the same way: fresh
uuid, marked temporary or not by the edit mode (section 6, "Temporary and
permanent mode"), reopened, description suffixed " (copy)", and the
original's links and tags copied onto it. A copy is never
snoozed, even when the original is. Picking the task's own current group is
allowed; it makes the same in-place duplicate that confirming with nothing
picked makes.

Only existing groups are offered — this doesn't create a new group on the fly
the way Reassign does. A group-holding task (or a gate) skips the picker and
duplicates in place immediately, as Duplicate always has.

### Links

- Start a link from a task's Task Card (**Add Prerequisite** or **Add Dependent**,
  section 6, "Task Card"), or from a port on a box or gate, then pick a card
  or use the in/out search bar to link to an existing task or name a new one.
- A task named this way inherits two things from the task it's linked from:
  its Task group (`group`) and its Temporary group (`tempGroup`). Everything
  else starts fresh — open, no notes, no permanent note, no tags.
- The edit mode (section 6, "Temporary and permanent mode") decides whether
  a new link, and a task named from the link bar, is temporary.
- A box never links to a task it holds.
- On a task or gate's In side, the search bar also offers matching tags
  alongside matching tasks; picking one adds a tag-link naming that tag
  instead of naming a single task. Tags aren't offered on the Out side. See
  "Tag-based links" below.

#### Selecting a link

A link has a 16px invisible hit strip along it, held at a constant screen width
whatever the zoom, so it stays clickable on a board that's zoomed well out.

| State    | Stroke               | Width | Opacity | Arrowhead |
| -------- | -------------------- | ----- | ------- | --------- |
| Resting  | `--line-strong` grey | 1.5   | 0.75    | grey      |
| Hovered  | accent               | 2.25  | 1       | accent    |
| Selected | accent               | **3** | 1       | accent    |

Accent is the app's rust orange, `#b1552a`. So a
click both colours the link and thickens it, head included, and hovering previews
the same colour a step thinner. Dashes are kept: a right-to-left link stays dashed
when selected, as does a temporary link.

The head follows the line from CSS rather than from an attribute, so it tracks
hover on its own. A link on a loop
ring keeps its red head even while hovered.

Selecting a link opens a panel naming both ends, with a Delete button and a
toggle for whether the link is temporary. Escape or clicking the canvas clears
the selection; the Delete key removes the selected link.

**Make rank.** A **Make rank** button sits in the bottom-left corner of the
link panel. **GIVEN** a selected link from task A to task B, **WHEN** Make
rank is clicked, **THEN** the link is removed and A is ranked directly above
B (section 6, "Ranking"), as one Ctrl+Z step, and the link panel closes. If B
is already ranked directly above A, that pair flips, as with the rank
buttons. The button is disabled, with a tooltip giving the reason, when
either end is a gate, when the line stands for a tag-link, or when B is
already ranked above A through a longer chain, since the new pair would
close a loop.

### Tag-based links

A task carries zero or more free-text **tags**, added through the tag picker
in its Node Details Flyout (see above); gates can't carry tags. A tag isn't a node in its own
right — it exists only as long as some task carries it, and drops out of
every picker the moment the last task carrying it loses it.

A **tag-link** takes the place of an ordinary In-link on any task or gate.
Add one the same way as an ordinary link, through the in/out search bar,
which offers matching tags alongside matching tasks; picking a tag adds a
tag-link naming it instead of naming one task. Naming a tag nothing currently
carries is allowed — the link just contributes nothing until some task picks
that tag up. Tags aren't offered on the Out side; a tag-link only ever feeds
prerequisites in.

On the board, a tag-link is drawn as one line per task currently carrying its
tag, fanned into whatever it feeds (section 5, "Links"), and it earns that
target a column the same way an ordinary prerequisite would (section 5,
"Layout"). A gate fed by a tag-link is cleared only once every task currently
carrying that tag is complete — one prerequisite per matching task, the same
rule as an ordinary gate prerequisite (section 4). Only tasks on the board
match a tag; a template carrying the tag is never one of them.

Only the tag-link itself is stored in the file, as one edge naming the tag;
none of the fanned lines are. In the fed task or gate's own In list, it shows
as a single row naming the tag and how many tasks currently match, removable
as a unit — not one row per matching task. Selecting a fanned line on the
board explains that it stands for a tag-link and points to where the real
thing lives: the tag on the task's Tags field, or the tag-link itself in the
fed node's In list.

A tag is only ever edited task by task, on the Tags field — there's no rename
or merge across every task carrying it.

### Ranking

Ranks are pairs: each one puts one task directly above another in
importance. A task can be ranked directly above or below any number of
others, and pairs join into chains — A above X and X above Z puts A above Z
through the chain. Tasks in separate chains have no order between them. A
task in no pair is unranked. Gates and templates are never ranked. A task
group is ranked like any other task — against another group or against a
single task — but never against a task it holds. While ranking is shown (section 9), the ranks decide which
tasks spill out of a crowded column (section 5, "Layout"). Gate clearing,
Reactivate and the Prereqs view follow links only.

**Group ranks pass to members.** For spilling, a task inside a group counts
as ranked directly above everything its group is ranked directly above, and
directly below everything its group is ranked directly below; where the
other end is a group too, that means each task inside it. The group's box
itself is never moved by a rank — only the cards inside it spill.

- **GIVEN** group P holding tasks P1 and P2, and group Q holding tasks Q1
  and Q2, **WHEN** P is ranked above Q, **THEN** for spilling, P1 and P2
  each outrank Q1 and Q2.
- **GIVEN** group P holding task P1, and a task X outside any group,
  **WHEN** X is ranked above P, **THEN** for spilling, X outranks P1.

**Storage.** Each task lists the tasks ranked directly above it
(`outrankedBy`, section 3).

**Rank buttons.** A group drawn as a box carries three buttons on the top
border of its box, close to its left border without touching it: **←**,
**×** and **→**. They show while the group is selected or the pointer is
over its header, so they can be used straight from the hover. A single
task's Task Card carries **Rank Higher** and **Rank Lower** (section 6,
"Task Card"), which pick the same way as **←** and **→**. A single task
is also ranked by picking it from a group's buttons, or with a link's
**Make rank** button.

- **×** removes every pair the task is in, leaving it unranked. Each task
  it was directly above is then ranked directly below each task it was
  directly below, so the chains through it hold. It is disabled while the
  task is unranked.
- **←** starts picking: the next task clicked is ranked directly above this
  task, adding that one pair. This task's other pairs stay.
- **→** works the same way the other way round: the next task clicked is
  ranked directly below this task.

The arrows are always enabled, whether either task is ranked already or
not. **GIVEN** the clicked task is already ranked directly the other way
round, **WHEN** it is picked, **THEN** that pair flips. While picking, a
task that would close a longer loop — one already ranked the other way
round through a chain — is dimmed, and clicking it cancels. While picking,
clicking a box header picks that group. While picking, clicking the task
itself, a gate, a task the picking group holds, the box header of the group
holding the picking task, or empty canvas, or pressing Escape, cancels
without changing anything. Each rank
change is one Ctrl+Z step, and works the same whether ranking is shown or
hidden.

A link between two tasks turns into a rank with the link panel's **Make
rank** button ("Selecting a link" above).

Deleting a ranked task keeps the chains through it, the same way × does. Duplicating a
task, making a template from it, and injecting a template each make an
unranked task.

### Snoozing

Snoozing sets a task or a task group aside for a number of days — for work
that can't move until something comes back — and brings it back on its own.

**The snooze row.** The Task Card's **Snooze** button (see "Task Card"
above) swaps the card's buttons for the snooze row, in the card's own
style: the same `info` colour, with lighter-shaded buttons. The Task Card
keeps its usual height while the snooze row shows, the row centred in it,
so the + Task button stays covered. The row reads, left to right:

- a round **←** back button, a small full circle at the row's left;
- the "zZZ" icon and the label **Snooze for**;
- a round **−** button, the day count in a recessed field (a darker wash
  with an inset shadow along the top edge), and a round **+** button;
- **day** or **days**, matching the count;
- a **Snooze** button.

- **GIVEN** the Task Card's **Snooze** button is clicked, **WHEN** the
  snooze row appears, **THEN** the day count reads 1 and holds the cursor,
  selected, so typing replaces it.
- **−** and **+**, and the Down and Up arrow keys in the field, step the
  count down and up by one day; **−** stops at 1. Enter in the field does
  the same as the **Snooze** button.
- **GIVEN** the snooze row is showing, **WHEN** **←** is clicked, Escape is
  pressed, or anywhere outside the Task Card is clicked, **THEN** the
  card's usual buttons come back. The Task Card sliding down puts them back
  too, ready for the next time it rises.

- **GIVEN** a task or box, **WHEN** it is snoozed for one day, **THEN** it
  shows up again at the next midnight.
- Snoozed for N days, it shows up again at the Nth midnight from now, on
  the computer's local calendar. The field takes a positive integer;
  anything else leaves the task as it was.
- The task stores the date it wakes on (`snoozeUntil`, section 3).
  Snoozing a task already snoozed sets a new wake date in place of the old.
- While the task is snoozed, the snooze row holds a second line naming
  its wake date ("Snoozed until Thu 15 Oct"), which the Task Card's
  **Snooze** button's tooltip names too, and at its right end a **Wake
  now** button, styled like **Temporary**, that ends the snooze straight
  away.
- Snoozing a box snoozes every task inside it along with it.
- Each snooze and each Wake now is one Ctrl+Z step.

**On the board.** While snoozed tasks are hidden — the default, set from
the nav's Snoozed button (section 9) — a snoozed task, or a snoozed box with
everything inside it, is off the board, the same way hidden finished work
is: its links aren't drawn, so what it feeds lays out as though it weren't
there. Snoozing a task while snoozed tasks are hidden closes its flyout.
Snoozed tasks stay hidden even when that leaves nothing else on the board.
While snoozed tasks are shown, each is drawn faded in its usual
place.

- A snoozed task is still outstanding: it is not complete, and a gate
  waiting on it stays uncleared (section 4).
- Snoozed tasks take no part in the Next Up Band (section 5), whether shown
  or hidden.
- Opening a hidden snoozed task — from the Notes panel, say — shows its
  wake date in the Node Details Flyout with a **Show it** button that turns
  the nav's Snoozed button to shown.

**Waking up.** At midnight, while the page is open, every task whose wake
date has arrived returns to the board, and a status message says how many
woke up. A task whose wake date passed while the page was closed is awake
when the file opens.

Marking a snoozed task complete ends its snooze (see "Completion" above).

### Notes panel

A **Notes** tab in the nav (section 9, "View controls") opens a flyout listing
every note ticked for it. Clicking a row opens that task, whether or not it
is currently drawn. The flyout never covers the node details panel.

### Template tasks

A **template task** is a task kept on file for reuse from job to job. It
lives only in the **Templates Card**, never on the board, and it is always
a plain task: never a gate, never a task group, never inside one, and never
linked to anything.

The **Templates** button in the nav (section 9, "View controls") drops the
Templates Card down from the top edge of the board, horizontally centred,
over the logo button, and closes the nav card. Clicking it again while the card is down
closes the card.

- **GIVEN** the Templates Card is down, **WHEN** a press lands anywhere off
  the card other than the Node Details Flyout or its Task Card, **THEN**
  the card closes. The card's top edge rests flush on the top of the
viewport, with square top corners and rounded bottom corners. Like the Task
Card (section 6, "Task Card"), it is borderless, a single solid block of the
theme's `info` colour (`bg-info`) with white text and the Task Card's
shadow. It pops
down the way the Task Card pops up, mirrored: it drops from the top edge
while growing from a smaller size, its top edge held on the viewport, swells
slightly past its full size, then settles back to rest, all in about a fifth
of a second. It slides back up as it closes. With reduced motion turned on
in the operating system, it appears and disappears at once.

- **GIVEN** the Templates Card drops down, **WHEN** it drops, **THEN** the
  logo button pops up out of view at the same moment, shrinking toward the
  top edge as it rises.
- **GIVEN** the Templates Card is down, **WHEN** it slides back up, **THEN**
  the logo button pops back down at the same moment: it drops from the top
  edge while growing, swells slightly past its full size, then settles.
- **GIVEN** a flyout is open on the right, **WHEN** the Templates Card is
  down, **THEN** the card stays centred on the window, at its full width.

The card's top row holds the label *Templates* at its left, then, at its
right, a **+** button, centred in line above the rows' Inject buttons. **+** adds a blank template and
opens it in the Node Details Flyout so its description can be typed in.
Escape closes the card, once nothing is selected.
Below that row the card lists every template, sorted alphabetically by
description, one row each; the list scrolls once it is taller than half the
window. Every button on the card is the Task Card's slightly lighter shade
of `info`, with white text and a drop shadow, and reacts to the pointer as
the Task Card's buttons do.

**Make template**, in the ⋯ menu of a task's Node Details Flyout, makes a
template from that task: a new template carrying the task's description,
tags and permanent note. The task itself stays on the board
unchanged. The Templates Card drops down with the new template's row selected,
and the Node Details Flyout switches to the new template, ready for its
description to be edited. Ctrl+Z undoes it in one step. *Make template* is
offered for plain tasks only — a gate or a task holding a box shows the ⋯
menu with its other items.

Each row holds the template's description and, to its right, an **Edit**
button — a small round button marked with a pencil — and then an
**Inject** button — a small round button marked **+**:

- **Clicking the description** opens that template in the Node Details
  Flyout on the right — the same panel a board task opens — and marks the
  row as selected, shaded a lighter tint of the card, while the panel
  shows it. For a template, the panel holds the
  description, editable in place; then the Tags row and the Permanent note. Its Task Card holds the Delete button (section 6, "Task Card"). The Permanent note field is always
  shown for a template, blank until something is typed. Edits save like any
  other edit.
- **Edit** opens that template in the Node Details Flyout the same way,
  with its description focused and selected, ready to be typed over — as
  **+** leaves a new template. Clicking Edit on a template already open
  keeps it open.
- **Inject** puts a copy of the template on the board: fresh uuid, marked
  temporary or not by the edit mode (section 6, "Temporary and permanent
  mode"), open, carrying the template's description, tags and
  permanent note. The copy is an ordinary task from then on — it
  can be given predecessors and successors, nested in a group, parked in a
  temporary group, and so on — and it is kept in the bid file along with
  every other temporary task, or, made in permanent mode, in the checklist
  file (section 3). The template itself is unchanged and can be
  injected again as many times as needed. The board pans to the new copy
  and opens its Node Details Flyout; the Templates Card stays down. Ctrl+Z
  undoes an injection in one step.

Deleting a template removes it from the file. Copies already injected stay
on the board.

### Drag to regroup

A task card can be dragged by click-and-hold onto a group box to nest it
there — the same change the flyout's Group field makes. Only an eligible
task can be dragged this way: the same eligibility the Group field already
enforces (not a gate, not itself holding tasks). Dragging anything else with
the left button — another card, a gate, a group box, a port, or a tickbox —
does nothing. Left-drag starting on empty canvas pans the board instead
(section 9, "View controls").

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

### Search

A **Search** button in the nav (section 9, "View controls"), stretched to
the full width of the card and led by a magnifying-glass icon, closes the
nav card and drops the **Search Card** down from the top edge of the board
in the top-left corner. The Search Card sits 16px in from the left edge,
its top edge flush on the viewport, with square top corners and rounded
bottom corners, borderless in the theme's `info` colour. It drops in the
way the Templates Card does, sliding down from the top edge while growing
from a smaller size, and it stays clear of the logo button at the top
centre. It is its own card, separate from the Task Card: the two can be up
at the same time, and the + Task button stays where it is while the Search
Card is up. It holds the search box, with the hit count inside it at the
right, then a **Previous** (up chevron) and a **Next** (down chevron)
button, and then a **×** button, all three styled like the Task Card's
buttons. Previous and Next are greyed out and inert while the search has no
hits. The
cursor lands in the search box as the card rises. `/` on the board raises
it the same way.

- **GIVEN** the Task Card is up, **WHEN** the Search button is clicked or
  `/` is pressed, **THEN** the Search Card drops in at the top left and the
  Task Card, the Node Details Flyout and the selection all stay as they
  are.
- **GIVEN** the Search Card is up, **WHEN** a task, box, gate or template is
  clicked, **THEN** the Task Card rises at the bottom and the Search Card
  stays up at the top left, the search still active.
- **GIVEN** the Search Card is up, **WHEN** its **×** is clicked, or Escape
  is pressed in the search box or on the board with nothing else open for
  it to close first, **THEN** the search clears and the Search Card slides
  back up out of view.
- **GIVEN** a search has hits, **WHEN** the Next button is clicked, **THEN**
  the board steps to the next hit, exactly as Enter does; **WHEN** the
  Previous button is clicked, **THEN** it steps back, exactly as Shift+Enter
  does. The cursor stays in the search box.

The search matches description, notes and permanent note. Enter steps
through hits, Shift+Enter steps back. The whole board keeps its usual
strength during a search, matches and non-matches alike, and a matching
task, box or gate keeps its usual fill and outline: the highlighted words
are the one mark of a match. In each match, the words that match the search are
highlighted in the theme's `warning` colour wherever they show on the board
— in the task, box or gate's name and in its notes — every occurrence on
every line. On a task card the highlight is a solid `warning` background
behind the matched letters; on a box or gate it is a `warning` marker-pen
band behind them. Each wrapped line is highlighted on its own, so the
highlight marks matches that fall within a single line. While a search is active, the search box itself takes the
red/orange accent styling used elsewhere for an active toggle.

### Tunnel Vision

**Tunnel Vision** shuts out the rest of the board and shows just a few
chosen tasks — for heads-down work on a short list.

**Picking.** A **Tunnel Vision** toggle button in the nav (section 9, "View
controls") starts picking: the button takes the red/orange accent
highlight, and a **Start!** button appears immediately to its right.

- Clicking a task card while picking adds it to the pick, and clicking a
  picked card again takes it back out. A picked card carries a small
  accent badge with a number (1, 2 or 3) on its top-right corner
  giving its place in the pick order.
- Up to three tasks can be picked. **GIVEN** two tasks are picked, **WHEN**
  a third is picked, **THEN** picking ends and the Tunnel Vision screen
  opens straight away, exactly as clicking **Start!** does.
- Only tasks can be picked: clicking a gate, a task holding a box, a box
  header or empty canvas does nothing.
- Picking opens no Node Details Flyout; any flyout open when picking starts
  closes.
- **Start!** is disabled until at least one task is picked; it opens the
  screen with one or two.
- **GIVEN** a pick is remembered (see "The remembered pick" below),
  **WHEN** the Tunnel Vision button is clicked, **THEN** picking starts
  with the remembered tasks already picked and numbered in their saved
  order, so **Start!** opens the screen on them straight away; they can be
  unpicked and others picked as usual.
- Clicking the Tunnel Vision button again, or Escape, cancels picking and
  leaves the remembered pick as it was when picking started.

**From the Task Card.** The Task Card's **Tunnel Vision** button (section
6, "Task Card") opens the Tunnel Vision screen on the clicked task without
picking.

- **GIVEN** a task's Task Card is up, **WHEN** its **Tunnel Vision** button
  is clicked, **THEN** the task becomes the first task of the remembered
  pick, the rest of the remembered pick follows it in its saved order, and
  the Tunnel Vision screen opens on that pick, exactly as **Start!** does.
- **GIVEN** the remembered pick already holds three tasks, **WHEN** the
  Task Card's **Tunnel Vision** button is clicked on a fourth, **THEN** the
  last task of the remembered pick drops out, and the screen opens on the
  clicked task followed by the remaining two.
- **GIVEN** the clicked task is already in the remembered pick, **WHEN**
  the Task Card's **Tunnel Vision** button is clicked, **THEN** that task
  moves to first place and the others keep their order behind it.
- The Node Details Flyout and the Task Card close as the screen opens.
- T, with a task selected, does the same as this button (section 9,
  "Keyboard shortcuts").

**From a group's Task Card.** A group's Task Card holds the same **Tunnel
Vision** button. On a group it opens **group Tunnel Vision**: the board
itself narrows to that one group, rather than opening the Tunnel Vision
screen.

- **GIVEN** a group's Task Card is up, **WHEN** its **Tunnel Vision** button
  is clicked, **THEN** the board shows only that group — its box and the
  tasks inside it — framed centred in the window, and the board's
  background darkens to near-black around it.
- The group keeps the left-to-right order its tasks have on the whole
  board, with its tasks packed into consecutive columns. **GIVEN** a group
  whose tasks sit in columns with empty columns between them on the whole
  board, **WHEN** group Tunnel Vision opens on it, **THEN** those empty
  columns close up, and every column from the group's first to its last
  holds at least one of its tasks.
- Closing up the empty columns is the only change to the group's columns:
  each task keeps its place in the flow relative to the others.
  **GIVEN** a task in the group sits in a later column on the whole board,
  with empty columns to its left because its prerequisites lie outside the
  group, **WHEN** group Tunnel Vision opens, **THEN** it stays right of
  every task of the group that sits in an earlier column on the whole
  board, and level with any that share its column.
- The Node Details Flyout and the Task Card close as group Tunnel Vision
  opens. The tasks in the group are then worked as on the board: clicking
  one opens its flyout and Task Card, ticking, editing and Undo work as
  usual, and a task's own Task Card **Tunnel Vision** button opens the
  Tunnel Vision screen as described above. The finished-work filter applies
  as on the whole board.
- While group Tunnel Vision is open, the nav's **Tunnel Vision** button
  reads **Tunnel Vision:** followed by the group's name and takes the
  red/orange accent highlight, like any active toggle.
- The logo button and the **+ Task** button stay in place behind the
  group, darkened along with the background and out of reach of the
  pointer.
- The Next Up Band stays on its column behind the group, darkened along
  with the background: it is painted beneath the group's box, so the box
  and its task cards sit over it untinted.
- An **×** close button sits in the board's top-right corner while group
  Tunnel Vision is open — a stock DaisyUI large circle button
  (`btn btn-circle btn-lg`), the same as the Tunnel Vision screen's **×**.
  While the Node Details Flyout is open, the **×** sits just left of it.
- **GIVEN** group Tunnel Vision is open, **WHEN** its **×** button or the
  nav's **Tunnel Vision** button is clicked, or Escape is pressed with
  nothing else open for Escape to close first (section 9), **THEN** the
  whole board shows again, framed by the whole-board fit (section 9).
- Turning on the Prereqs view closes group Tunnel Vision, and opening group
  Tunnel Vision turns the Prereqs view off. Group Tunnel Vision also closes
  when its group is deleted or holds no more tasks, and when a file is
  opened or closed.
- Group Tunnel Vision is a view, never an edit: nothing about it is saved
  or remembered, and opening or closing it is not a Ctrl+Z step. In the
  code its ids, classes, functions and variables spell out
  `groupTunnelVision` in full.

**The Tunnel Vision screen.** Clicking **Start!** ends picking and opens a
full-window layer over everything else in the app — board, nav and flyouts
alike — with a near-black backdrop that lets only a faint trace of the board
show through. The screen is a modal dialog (a DaisyUI `modal`, opened as a
native `<dialog>`): it fades in and out, and while it is open everything
behind it is out of reach of the mouse and keyboard, the **?** shortcuts
button excepted (section 9, "Keyboard shortcuts"). On opening, the focus
lands on its **×** button. In the code, every id, class, function and
variable belonging to Tunnel Vision spells out `tunnelVision` in full
(`tunnelVisionScreen`, `tunnelVisionList`, `tunnelVisionPad` and so on).

- The picked tasks sit centred on it, stacked one on top of the other in
  pick order, each as a large card holding a checkbox and the task's
  description, then the task's notes below them:
  - **Permanent note** — when the task has one, its whole text in a text
    box, editable in place.
  - **Notes** — the task's per-job note in a text box, editable in place,
    blank until something is typed. Its heading row carries a "list in
    notes panel" tick at the right, wired to the same setting as the Node
    Details Flyout's tick (section 6, "Node Details Flyout"): setting or
    clearing it is one Ctrl+Z step, and the Notes panel follows straight
    away.

  Both note boxes edit the same way. An edit saves when the cursor leaves
  the box, or on Ctrl+Enter, the same as the Node Details Flyout's
  Permanent note and Notes fields, and as one Ctrl+Z step; Escape in the
  box puts back the saved text and leaves the box, keeping the screen
  open. Enter on a checklist line starts the next `- [ ] ` item, and
  Ctrl+L adds or toggles the current line's checklist marker, and clicking
  the character between an item's `[` and `]` toggles it, as in the
  flyout (section 10, "Checklists in notes").
- The checkbox is wired to the task's status, the same as the card's tick
  box on the board: ticking it marks the task complete, and unticking it
  reopens it, each as one Ctrl+Z step.
- **GIVEN** a task on the Tunnel Vision screen, **WHEN** its description is
  clicked, **THEN** the task's status stays as it was; only a click on the
  checkbox itself ticks or unticks it.
- Completed tasks always sit at the bottom of the list, below every open
  task, however they came to be completed — including tasks already
  complete when the screen opens. That order is the pick order.
- **GIVEN** a task on the screen, **WHEN** its checkbox is ticked, **THEN**
  its card moves to the bottom of the list, below any task completed
  earlier. **GIVEN** a completed task on the screen, **WHEN** its checkbox
  is unticked, **THEN** its card moves to just above the completed tasks,
  at the bottom of the open ones.
- **GIVEN** one task on the screen is still open, **WHEN** its checkbox is
  ticked, **THEN** the screen closes and returns to the board, as the
  window's **×** does, and the remembered pick is cleared, so picking next
  starts with nothing picked.
- A completed task stays on the screen, greyed out — the whole
  card, its notes included, drawn halfway between its usual look and the
  screen's near-black backdrop — with its description struck through. Its
  checkbox, note boxes and card buttons still work as usual.
- Each card's top-right corner holds three small buttons: **↑**, **↓** and
  **×**.
  - **↑** and **↓** swap the card with the one above or below it, and the
    new order is the pick order from then on (the remembered pick and the
    numbers on the board when picking next starts). A card moves only
    among cards of its own kind — open among open, completed among
    completed — so **↑** is disabled on the top card of its kind and **↓**
    on the bottom one.
  - **×** takes the task off the screen and out of the remembered pick; the
    task itself is untouched on the board, and the cards below it move up.
    **GIVEN** one task is on the screen, **WHEN** its **×** is clicked,
    **THEN** the screen closes and returns to the board, as the window's
    **×** does.
- An **×** button in the top-right corner of the window closes the screen
  and returns to the board, as does Escape. The board then shows every
  change made on the screen. The **×** is the dialog's own close button,
  the submit button of a `method="dialog"` form inside it, pinned to the
  window's top-right corner by Tailwind's `fixed top-4 right-5` classes.
  It is a stock DaisyUI large circle button (`btn btn-circle btn-lg`) in
  the theme's default button colours.

**The remembered pick.** Opening the screen, whether by **Start!**, by
picking a third task or by the Task Card's **Tunnel Vision** button, remembers that pick in the browser on this machine,
apart from the bid file.

- Closing the screen with **×** or Escape keeps the pick remembered, ready
  for the next time the Tunnel Vision button is clicked.
- **GIVEN** the Tunnel Vision screen is open, **WHEN** the page is
  reloaded, **THEN** the screen opens again on the same tasks in the same
  order once the bid has loaded.
- A remembered task that is no longer on the board drops out of the pick,
  and the rest keep their order.
- The browser also remembers which kind of Tunnel Vision was opened last:
  the Tunnel Vision screen, or group Tunnel Vision along with its group.
  Bare T reopens it (section 9, "Keyboard shortcuts").

**The scratchpad.** To the right of the picked tasks sits a **Scratchpad**
— a blank text box for jotting down whatever comes up mid-work — with a
**Save as task** button beneath it, disabled while the box is empty. Its
top lines up with the top card. In a window too narrow for the two side by
side, the scratchpad sits below the picked tasks.

- **GIVEN** the scratchpad holds text, **WHEN** **Save as task** is clicked
  or Ctrl+Enter is pressed in the box, **THEN** a new task is added to the
  board, placed as **+ Task** places one: open, marked **Temporary**, its
  description "Scratchpad" followed by the date and time it was saved
  (e.g. "Scratchpad 2026-10-08 14:32"), and its per-job note holding the
  scratchpad's text, with no links, tags or permanent note.
  The scratchpad then empties, ready for the next one. This is one Ctrl+Z
  step.
- The new task joins the board only; the picked tasks on the screen stay as
  they are.
- **GIVEN** the scratchpad holds text, **WHEN** the screen closes, **THEN**
  that text is saved as a task first, exactly as **Save as task** does.
- Enter on a checklist line and Ctrl+L work in the scratchpad as in the
  Notes box. Escape in the scratchpad leaves the box, keeping its text and
  keeping the screen open.

Picking, the remembered pick, and opening or closing the screen are views,
never edits: the pick lives outside the bid file, and none of them is a
Ctrl+Z step. Edits made on the screen — ticking a task, editing its notes,
saving the scratchpad — are ordinary edits to the bid.

---

## 7. Starting a new bid

A new bid starts from the checklist alone. With the checklist file linked
and no bid file linked — on opening the page with no bid file remembered, or
after **Close** — the board shows the whole checklist fresh: every task
open, with no per-job notes, no temporary groups, no snoozes, no temporary
tasks or links, and every checklist item in every permanent note unticked.

- **GIVEN** the checklist file is linked and no bid file is linked,
  **WHEN** **Save as** is clicked and a new file named, **THEN** the board's
  job state is written to that file, it is linked as the bid file, and edits
  to the job save to it automatically from then on.
- **GIVEN** no bid file is linked, **WHEN** the board's job state changes —
  a task completed, a note typed, a temporary task added — **THEN** that
  change waits, with **Save now** enabled, until **Save as** names a bid
  file for it. A change to the checklist itself saves to the checklist file
  straight away.

### Starting from scratch

A bid can start on a blank board instead of the checklist: a from-scratch
bid. Its bid file holds the whole board on its own (section 3), and the
checklist file plays no part in it.

- **GIVEN** any board, **WHEN** **New from scratch** is clicked and a new
  file named, **THEN** anything pending is written to the linked bid file,
  the new file is written as an empty from-scratch bid and linked, the
  board shows nothing, the nav card closes, and edits save to the new file
  automatically from then on.
- A from-scratch bid needs no checklist file linked: **New from scratch**,
  **Open**, the Recent list and a page load all link one whether or not
  the checklist file is linked.
- While a from-scratch bid is linked:
  - The nav's **Checklist** button reads **No checklist** and is disabled.
  - **+ Task** and N are enabled.
  - Every task, link and template made is kept in the bid file. The
    Templates Card lists the from-scratch bid's own templates.
  - The board stays in temporary mode (section 6, "Temporary and permanent
    mode").
- **GIVEN** a from-scratch bid is linked, **WHEN** **Close** is clicked,
  **THEN** the board shows the checklist fresh when the checklist file is
  linked, and is empty otherwise.
- **GIVEN** a from-scratch bid is linked, **WHEN** a checklist bid is
  opened, **THEN** the board shows the checklist joined with that bid, and
  the other way round. Ctrl+Z starts over with nothing to undo whenever the
  board switches between the two kinds of bid.
- **Save as** on a from-scratch bid writes a copy that is itself a
  from-scratch bid.

---

## 8. Files

- **File name.** The linked bid file's name floats in the bottom-left
  corner of the board, in small monospace type, reading "no file linked"
  while no bid file is linked. A long name is cut short with an ellipsis before it reaches the
  **+ Task** button. The left flyout panels slide over it.
- **File controls.** The file controls sit in the nav immediately after the
  Views group (section 9), under a **Files** heading styled like the Views
  heading — bold white text well larger than the buttons' labels, lined
  up with the buttons' icons — then one
  per row, top to bottom, each stretched to the full width of the card:
  1. **Checklist**, led by an icon of a list with a tick beside its first
     line, reading the linked checklist file's name, or **Link checklist**
     while no checklist file is linked.
  2. **Open**, led by an icon of an open folder.
  3. **New from scratch** (section 7, "Starting from scratch"), led by an
     icon of a blank page with a plus at its lower right.
  4. **Save now**, led by an icon of a floppy disk; disabled while nothing
     is pending.
  5. **Save as**, led by an icon of a floppy disk with a pencil at its
     lower right.
  6. **Close**, led by an icon of a folder with an × on it; disabled while
     no bid file is linked.

  In a browser that can't write files directly, Checklist, Open, New from
  scratch, Save now and Close are left out, and Save as reads **Download JSON**, keeping its
  icon, and downloads the bid file.
- **Checklist** picks the checklist file (`bid_checklist.json` in the repo)
  and links it: its tasks load onto the board, joined by the linked bid
  file's job state, and every edit to the checklist from then on writes
  straight to it. The link is remembered across reloads.
  - **GIVEN** the checklist file is remembered from before and the browser
    needs its write access re-granted, **WHEN** **Checklist** is clicked,
    **THEN** the browser asks for write access and, once granted, the
    checklist loads, without a file picker.
  - **GIVEN** the checklist file is linked, **WHEN** **Checklist** is
    clicked and another file picked, **THEN** that file becomes the
    checklist and the board redraws from it, joined by the job state on the
    board.
- **Open** picks a bid file, loads its job state onto the checklist on the
  board and links it: every edit to the job from then on writes straight to
  that file.
  - **GIVEN** no checklist file is linked, **WHEN** Open or a file on the
    Recent list is clicked and the file is a checklist bid, **THEN** an
    error status message says to link the checklist first, and nothing
    opens. A from-scratch bid opens (section 7, "Starting from scratch").
- **Close** writes anything pending to the linked bid file, then disconnects
  from it: the file is forgotten across reloads, the file name reads "no
  file linked", the board shows the checklist fresh (section 7), and Ctrl+Z
  starts over with nothing to undo. When that save fails, the file stays
  linked and open.
- **The board is empty whenever neither the checklist file nor a
  from-scratch bid is linked** — on opening the page with neither
  remembered, and while a remembered checklist waits for write access. An
  empty board shows a single centred line
  pointing to the nav's **Link checklist** button, and **+ Task** is
  disabled.
- **GIVEN** the page opens with a bid file remembered, **WHEN** the
  checklist file is linked, **THEN** the bid file loads onto it and is
  linked. Until then the bid file waits at the top of the Recent list.
- **GIVEN** the page opens with a from-scratch bid remembered and the
  browser still holds its write access, **WHEN** the page loads, **THEN**
  the from-scratch bid loads and is linked, whether or not the checklist
  file is linked.
- The bid file's link is remembered across reloads.
- **Recent files.** Below the file controls, under a **Recent** heading
  styled like the Files heading, with the same dividing line above it, the
  nav lists the last five files linked, newest first, one per row, each
  styled like the other file controls and reading the file's name, cut short
  with an ellipsis when long. The linked file is left off the list. The group shows only while the
  list holds a file, and only in a browser that can write files directly.
  The list is remembered across reloads; Close keeps the closed file on it.
  - **GIVEN** the Recent list shows a file, **WHEN** it is clicked, **THEN**
    the browser asks for write access to it and, once granted, anything
    pending is written to the linked file, then the clicked file loads onto
    the board and is linked, exactly as Open does, and it moves to the top
    of the list.
  - **GIVEN** the nav card is open, **WHEN** a file on the Recent list is
    clicked, **THEN** the nav card closes when that file opens.
  - **GIVEN** a file on the Recent list has moved or been deleted, **WHEN**
    it is clicked, **THEN** a status message says it could not be reopened
    and it drops off the list.
  - **GIVEN** the page opens with a file remembered from before whose write
    access the browser needs re-granted, **WHEN** the page loads, **THEN**
    that file sits at the top of the Recent list, the file name reads "no
    file linked", and clicking the file on the list reconnects to it.
- **GIVEN** a file that can't be drawn as a graph, **WHEN** Checklist, Open,
  the Recent list or a page load reads it, **THEN** the only status message says
  the graph couldn't be drawn and why, and the board and the linked file stay
  as they were.
- **Saved notice.** Every successful write to the checklist file or the
  linked bid file pops a small
  **Saved** notice into the top-right corner of the screen: a pill in the
  theme's `info` colour with white text and a drop shadow. It fades and
  slides in, stays for about a second and a half, then fades away; a
  save that lands while it is showing keeps it up for another second and a
  half. It never takes a click — the pointer passes through to whatever is
  beneath it. With reduced motion turned on in the operating system, it
  appears and disappears at once.
  - **GIVEN** the Node Details Flyout is open, **WHEN** a save lands,
    **THEN** the Saved notice pops up just left of the flyout, clear of it.
- **Status messages** — the outcome of a file action (a file linked or
  closed, a save failure) — appear as a short notice centred near the bottom of the
  board, just above the **+ Task** button, fading after a few seconds. An error stays until clicked.
- A failed render puts back the last graph that worked and shows the error as
  a status message.

---

## 9. View controls

| Action            | How                                                                      |
| ----------------- | ------------------------------------------------------------------------ |
| Pan               | Middle-drag from anywhere, or left-drag starting on empty canvas         |
| Zoom              | Wheel                                                                    |
| Fit to Next Up    | The Fit Next Up button, framing the Next Up Band instead of the whole board |
| Prereq chain      | The Task Card's or link card's Prereqs button, showing only that item and what it waits on |
| Ranking view      | The nav's Ranking button, showing or hiding ranks' spill of crowded columns and stack order |
| Finished work     | The nav's Completed tasks button, showing or hiding finished work        |
| Snoozed work      | The nav's Snoozed tasks button, showing or hiding snoozed tasks          |
| Tunnel Vision     | The Tunnel Vision button, then pick up to three tasks and click Start!   |
| Group Tunnel Vision | A group's Task Card Tunnel Vision button, showing only that group, centred on a darkened board |
| Undo              | Ctrl+Z                                                                   |
| Close what's open | Escape, innermost first: menu, then the nav card, then link mode, then selection |

**The nav card.** The nav — every control listed in this section and in
section 8's file controls — lives in a card that drops open from the logo
button. The card holds controls only, with the logo button as the app's one
mark on screen. The board fills the whole window beneath it.
- **GIVEN** the nav card is closed, **WHEN** the logo button is clicked,
  **THEN** the card appears just below the logo, horizontally centred under
  it, in the theme's `info` colour (the same as the logo button's background), borderless, a
  single solid block of colour like the Task Card, with rounded corners and
  the Task Card's shadow (section 6, "Task Card"): sharp along the bottom
  and right edges, soft and large all the way around.
- The card stays open while its controls are used, until a file on its
  Recent list opens (section 8, "Recent files") or **Permanent mode** is
  clicked.
- Clicking the logo button again, pressing anywhere outside the card, or
  Escape closes it.
- The card stacks its controls vertically, one control or button group per
  row, each row centred, in this order top to bottom: the Search button
  (section 6, "Search"), the Notes tab, the Templates button, the
  Permanent mode button (section 6, "Temporary and permanent mode"), the Views
  group (below), then the file controls (section 8), then the Recent list
  (section 8, "Recent files").
- The card's buttons read as plain rows of white text on the card: no
  border, no fill of their own and no shadow, so each sits flush on the
  card's `info` colour. Under the pointer a button's row lights up with a
  soft white tint, fading in and out over a moment. Each button's icon and
  label sit left-aligned, against the button's left edge. A toggle that is
  on fills with the theme's `primary` colour. **Start!** carries a `primary`
  fill throughout, flat, with the same white text.
- A button that can't be clicked right now — **Save now** with nothing
  pending, say, or **Close** with no file linked — is ghosted: its icon and
  label fade to a faint, see-through white, and the pointer raises no tint
  on it.
- The buttons stack tightly: each is a short 28px row, touching the rows
  above and below it with no gap between them.
- The **Views**, **Files** and **Recent** headings start on the same line as the
  buttons' icons, inset from the card's edge by the buttons' own inner
  padding. Above each heading, a thin, faint white dividing line runs the
  full width of the card's contents, with a generous gap of about 16px
  above it and a little space below, setting the group well apart from the
  rows before it.

The **Search** button sits at the top of the nav, stretched to the full
width of the card. The **Notes** tab (section 6, "Notes panel") sits on the
row below it, also stretched to the full width of the card. Its label is led by an icon of a
sheet of paper with its top-right corner folded over.
The **Templates** button (section 6, "Template tasks") stands alone on the
row below it, also stretched to the full width of the card. Its label is led
by an icon of three square blocks stacked in an "L" — two side by side on
the bottom, one on top at the left — with a fourth block canted at an angle
above the empty top-right space, about to slot into it.
The **Permanent mode** button stands alone on the row below **Templates**,
also stretched to the full width of the card, and fills `error` red while
on (section 6, "Temporary and permanent mode").

**The Views group** comes next: a **Views** heading in bold white text
well larger than the buttons' labels, lined up with the buttons' icons,
then the view buttons directly beneath it, one per row, each stretched to
the full width of the card, top to bottom: **Fit Next Up**, led by an icon
of four corner brackets framing a single upright column, the **Tunnel Vision** toggle button (section 6,
"Tunnel Vision") with the **Start!** button on the row below it while
picking, then the view toggles (below). The file controls (section 8) come after the
Views group, at the bottom of the nav.

**The + Task button.** The **+ Task** button is a circle in the theme's
`info` colour (the same as the logo button's background) holding a
single white **+**, floating over the board near its bottom edge, horizontally
centred. The **+** sits at the exact centre of the circle, both horizontally
and vertically. The circle is a flat fill of that colour and casts the
shadow every `info`-coloured card shares (section 6, "Task Card") — sharp
along its bottom and right, soft and large all the way around — the same as
the logo button. Clicking it adds a new task.
- **GIVEN** the pointer is over the board, **WHEN** it moves onto the + Task
  button, **THEN** the button reacts the same way as the logo button: it eases
  up to a slightly larger size, a touch brighter, with a deeper drop shadow,
  and eases back when the pointer leaves. While pressed, it returns to its
  normal size.

**The logo button.** A 96px-wide, 72px-tall button with rounded corners
holds the
logo (a dark tapir with a pale body), with a narrow, roughly even padding of about 10px around the tapir on all
four sides. The logo image is the tapir alone on a transparent ground; the
ground behind it is the button's own background colour, the autumn theme's
info colour,
and floats
over the board 12px below its top edge, horizontally centred, casting the
shadow every `info`-coloured card shares (section 6, "Task Card") — sharp
along its bottom and right, soft and large all the way around. Clicking it
opens and closes the nav card (above). Under the pointer, both this button
and the + Task button deepen that shadow: the sharp part reaches a little
further down and right, and the soft part spreads wider and darker.
- **GIVEN** the pointer is over the board, **WHEN** it moves onto the logo
  button, **THEN** the button eases up to a slightly larger size, a touch
  brighter, with a deeper drop shadow, and eases back when the pointer
  leaves. While pressed, it returns to its normal size.

**The view toggles.** At the end of the Views group, below Tunnel Vision,
sit three toggle buttons, each on its own row stretched to the full width
of the card, top to bottom: the finished-work filter (section 6, "The
finished-work filter"), the **Snoozed** button and the **Ranking** button.
Clicking one flips it and shows its new label; one switched away from its
default takes the theme's `primary` colour, as any toggle that is on does.

**The Snoozed button**, shown while any task or box is snoozed (section 6,
"Snoozing"), reads **Snoozed tasks hidden** when the page opens, and
snoozed tasks are off the board. Clicking it shows them: it reads
**Snoozed tasks shown**, in the `primary` colour, and each snoozed task is
drawn faded in its place. Clicking it again hides them. The board relays
with the usual glide. It is a view, never an edit: nothing about it is
saved, and it is not a Ctrl+Z step.

**The Ranking button**, led by an icon of three bars stacked top to bottom,
each shorter than the one above, reads **Ranking shown** when the page opens. While
ranking is shown, crowded columns spill right by rank, and within a column
the higher of two tasks ranked relative to each other sits above the other
(section 5, "Layout"). Clicking it hides ranking: the button reads
**Ranking hidden**, in the `primary` colour, and the board lays out by its
links alone. Clicking it again shows ranking, putting back the plain
**Ranking shown** button. Either way, the board relays with the usual glide, and Fit Next Up
mode re-frames as after any other redraw. It is a view, never
an edit: nothing about it is saved, and it is not a Ctrl+Z step.

The cursor shows a compass-rose move icon only over the board background,
where left-drag actually pans. Everywhere else — a card, a port, an edge —
the cursor still reflects what that spot does instead (pointer to select,
crosshair to link, and so on).

The Fit Next Up button frames the same rectangle the Next Up Band tint covers — the band's column
plus its margins — so a task group's header and footer land in view along with
the tasks in it. The zoom is the largest at which that whole rectangle fits in
the visible part of the board. The band then sits vertically centred and as
far left as it can go while staying fully in view: its left edge lands just
right of the Notes flyout while it is open, or just inside the board's
left edge when it is closed. It
is disabled, with an explanatory title, when there is no Next Up Band because
nothing is outstanding. It is a deliberate view move: it cancels
position-hold rather than fighting it (see "Position is held across rebuilds"
below).

**Fit Next Up is a mode that stays on.** Clicking Fit Next Up frames the band
and turns the mode on, and the Fit Next Up button stays highlighted for as long as the
mode is on. While it is on, the board re-frames the Next Up Band, exactly as
the button does, after every change that redraws the board: ticking a task
complete or reopening it, an edit, an Undo, toggling the finished-work
filter, and so on. So when finishing the last outstanding task in the band's
column moves the band on to the next column, the view follows it there. It
also re-frames when the Notes flyout opens or closes and when the window is
resized, so the band keeps its place just right of the flyout. Framing the
band takes the place of position-hold.

The mode stays on until one of these turns it off, which also clears the
button's highlight:

- panning the board yourself, by drag or otherwise
- zooming by wheel
- anything else that pans the board to a particular task, such as clicking a
  row in the Notes panel
- the whole-board fit that opening the page, opening a Recent file or opening a JSON
  file makes

When nothing is left outstanding the band disappears and the button disables;
the mode turns off with it.

**A task-group or temporary-group box's name holds its on-screen size as you
zoom out**, rather than shrinking away with the rest of the board, so group
names stay readable at a glance. Nothing caps how far it grows, and the box
itself never resizes to make room for it — the label simply spills past the
box's edges, sideways or up and down, once it needs more room than the box
has. A multi-line name keeps its own lines from running into each other as
it grows, but otherwise the box's size, and everything outside the box, is
left alone. Zooming in past 100% is unaffected; the label scales up with the
board as usual. Regular task cards are unaffected either way.

**A gate's label grows the same way.** Zooming out, a gate's label holds its
on-screen size exactly as a group's name does, staying centred on the
gate's circle — spilling past the circle once it needs more room — while
the circle itself keeps its size on the board.

**Position is held across rebuilds.** Any change that relays the board keeps the
task you are working on in the same place on screen — the view pans to compensate,
in step with the nodes' animation. If that task disappears, the nearest surviving
task to the middle of the view is held instead. A deliberate view move — the
whole-board fit, centring on a new task, a zoom, your own pan — calls the hold off rather than
fighting it.

- **GIVEN** a task is in a task group, **WHEN** I complete that task (from its
  card or from the details panel), **THEN** that group box stays fixed to its
  position on screen while the board rearranges around it.

**A freshly opened board is fitted to the screen.** Opening the page,
opening a file from the Recent list, and opening a JSON file each make the
**whole-board fit**: the whole board is centred in the visible part of the
screen at the largest zoom at which all of it fits, however far that has to
zoom out. Resizing the window makes the whole-board fit too, while
Fit Next Up mode is off. The fit lands after the webfonts finish loading, so the final framing matches the
board as it is actually drawn.

Nodes glide to their new places on a structural edit; anything leaving fades out.

### Keyboard shortcuts

A **?** button floats in the bottom-right corner of the screen, on top of
everything else — the board, the nav, every flyout and the Tunnel Vision
screen — so it is visible and clickable in Tunnel Vision too. Clicking it
opens a small panel upward from above it listing every keyboard shortcut,
one row per key, the key on the left and what it does on the right. The rows
sit in four groups, each under a small heading naming where its keys work:
**On the board**, **In any multi-line text box**, **In a note box or the
scratchpad** and **In the search box**. The panel lists exactly these rows, in
this order:

| Group                          | Key         | Does                                                       |
| ------------------------------ | ----------- | ---------------------------------------------------------- |
| On the board                   | T           | Open **Tunnel Vision** on the active task, or with nothing selected, the last Tunnel Vision opened |
| On the board                   | Delete      | Delete the active task, gate, box or link                  |
| On the board                   | N           | Add a new task, as **+ Task** does                         |
| On the board                   | /           | Open the Search Card                                       |
| On the board                   | Ctrl+Z      | Undo                                                       |
| On the board                   | Ctrl+S      | Save now                                                   |
| On the board                   | Esc         | Close what's open, innermost first                         |
| In any multi-line text box     | Ctrl+J      | Move the cursor down a line                                |
| In any multi-line text box     | Ctrl+K      | Move the cursor up a line                                  |
| In a note box or the scratchpad | Ctrl+L     | Add a checklist marker to the line, or tick / untick it    |
| In a note box or the scratchpad | Enter      | On a checklist line, start the next item                   |
| In a note box or the scratchpad | Ctrl+Enter | Save the note; in the scratchpad, save it as a task        |
| In the search box              | Enter       | Next match                                                 |
| In the search box              | Shift+Enter | Previous match                                             |

Each key behaves as described with its feature: Ctrl+L and Enter on a
checklist line with the note checklists (section 10), Ctrl+Enter with each
note box and the scratchpad, `/` and the search box keys under section 6,
"Search", and Ctrl+Z and Escape in section 9. Ctrl+S, when there are unsaved
changes, saves to the linked file, or opens **Save as** when no file is
linked; it works from inside a text field too. The panel grows no wider than the screen
allows and scrolls when it is taller than the screen.

Clicking **?** again, clicking anywhere outside the panel, or Escape
closes it.

- **GIVEN** the Tunnel Vision screen is open and the shortcuts panel is
  open over it, **WHEN** Escape is pressed, **THEN** the panel closes and
  the Tunnel Vision screen stays open.

Ctrl+J and Ctrl+K are Vim-style line moves for every multi-line text box:
the Node Details Flyout's description, Details and both note fields, the
Tunnel Vision screen's note boxes and its scratchpad.

- **GIVEN** the cursor is in a multi-line text box, **WHEN** Ctrl+J is
  pressed, **THEN** the cursor moves down one line.
- **GIVEN** the cursor is in a multi-line text box, **WHEN** Ctrl+K is
  pressed, **THEN** the cursor moves up one line.
- A line is a line of the text as typed, from one Enter to the next; a long
  line wrapped across several rows of the box is one line. When Ctrl+J or
  Ctrl+K moves the cursor onto another line, it lands at the end of that
  line, just before its newline (on the last line, which has none, at the
  end of the text). On the last line, Ctrl+J moves the cursor to the end of
  the text; on the first line, Ctrl+K moves it to the start.
- The move collapses any selection, changes no text and is not a Ctrl+Z
  step; the box keeps focus. The key goes to the box only — the browser does
  nothing else with it.

T, Delete and N, the single-key shortcuts, work as follows.

The **active** item is the one currently selected: the task, gate or box
whose Node Details Flyout is open, or the selected link.

- **GIVEN** a task is selected, **WHEN** T is pressed, **THEN** the task
  goes into the remembered Tunnel Vision pick and the Tunnel Vision screen
  opens on it, exactly as clicking the Task Card's **Tunnel Vision** button
  does (section 6, "Tunnel Vision", "From the Task Card"). A Tunnel Vision
  pick in progress ends first.
- **GIVEN** nothing is selected, **WHEN** T is pressed, **THEN** the
  Tunnel Vision opened last opens again: the Tunnel Vision screen on the
  remembered pick, or group Tunnel Vision on the remembered group (section
  6, "Tunnel Vision", "The remembered pick"). A Tunnel Vision pick in
  progress ends first, and the Tunnel Vision screen closes group Tunnel
  Vision as it opens.
- **GIVEN** nothing is selected, and the Tunnel Vision opened last has
  nothing left to show — an empty remembered pick, or a remembered group
  that is gone or holds no tasks — **WHEN** T is pressed, **THEN** nothing
  happens.
- **GIVEN** the selected item is a gate, box, template or link, **WHEN** T
  is pressed, **THEN** nothing happens.
- **GIVEN** a task, gate or box is selected, **WHEN** Delete is pressed,
  **THEN** it is deleted straight away — parents rejoined to
  children, anything it held freed, the flyout closed — as one Ctrl+Z step.
- **GIVEN** a link is selected, **WHEN** Delete is pressed, **THEN** the link
  is deleted, as clicking the link panel's Delete does (section 6, "Selecting
  a link").
- **GIVEN** nothing is selected, or the selected item is a template or a
  task the finished-work filter has hidden from the board, **WHEN** Delete
  is pressed, **THEN** nothing happens.
- **WHEN** N is pressed, **THEN** a new task is added exactly as clicking
  **+ Task** does — whatever is selected — with its flyout open and the
  cursor in its description, ready to type its name. The N itself is never
  typed into that description.
- **GIVEN** the cursor is outside every text field, and **GIVEN** N has been
  pressed to add a new task, **WHEN** Escape is pressed, **THEN** the new
  task disappears. This holds while the cursor is still in the new task's
  description, where N put it, whatever has been typed there: the board goes
  back to how it was before N, leaving no Ctrl+Z step behind. Once the
  description is committed (Enter, or leaving the field), the task is an
  ordinary one and Escape acts on it as on any other.
- Shortcuts act only while the cursor is outside every text field — typing
  T into a description, note, search box or any other field types the
  letter. They respond to the bare key only; with Ctrl, Alt or Meta held the
  key goes to the browser. Shift is ignored, so T and t both act.

---

## 10. Presentation

- **Theme.** The whole app uses daisyUI's stock `autumn` theme, a light
  theme of soft greys with a deep crimson primary, whatever the browser's light/dark preference.
- The board's background is a single flat colour: the theme's `base-300`, well darker than the task cards so they stand out against it.
- **Styling.** The app's controls — the toolbar, buttons, flyouts, menus,
  dialogs, panels and form fields — are daisyUI components laid out with
  Tailwind CSS utility classes, in the `autumn` theme. Button labels are flat
  text, crisp on a standard-density screen. Control text is regular weight:
  13px on the toolbar-sized buttons and inputs, 12px on the smallest ones
  (the Node Details Flyout's button rows, chips and menus' inline buttons).
  **Task cards** are daisyUI cards — borderless, with daisyUI's card
  rounding and a medium drop shadow that lifts them off the board — styled
  with Tailwind utility classes: the tick
  and a checklist item's box are daisyUI checkboxes. A task's link buttons
  live on its Task Card (section 6, "Task Card"). A card's styling is kept to a few
  states: a soft glowing aura in the daisyUI theme's `info` colour around the selected
  card (holding its on-screen width as you zoom out), a diagonal-stripe
  background on a temporary card, and a struck-through title on completed work. The
  rest of the board — group boxes, gates, links, arrowheads, the Next Up
  Band and loop rings — keeps its own stylesheet. Its neutral colours come from the
  `autumn` theme: task cards in a near-white — `base-100` mixed about half
  and half with white, lighter than the theme's own base — lines in
  `base-300`, and text in `base-content`, with lighter text and stronger
  lines mixed from those. A gate takes the theme's `primary`, the same
  colour as the browser-tab icon: its circle outlined in `primary` and filled with
  a light tint of it. The circle is roomy: about a third wider than the
  least that would fit its label, and never under 125px across. The board's other signal colours are its own,
  including the rust-orange accent (section 6, "Links") and loop rings.
- **App icon.** The browser tab's icon (favicon) is the logo zoomed in close
  on the tapir's eye, which sits centred side to side and a little above
  the middle. The dark
  face fills most of the square, the white band around the head sweeps down
  its right side, and the blue shows in a wave along the bottom and beyond
  the white band at the top right, where the band meets the blue directly.
  The ground is the logo button's blue (the autumn
  theme's `info` colour), in a square with rounded corners. The icon is an
  SVG, so it stays sharp at any size: embedded in the browser-only app's HTML
  file, and served by the Phoenix app as `/images/favicon.svg`, which every
  page links as its icon.
- **Tunnel Vision icon.** A stone railway tunnel arch, drawn in line art in
  the button's text colour: a semicircular arch of wedge-shaped stones on
  two block piers, standing on a ground line, its mouth left open and
  empty. It is drawn at 19px square, a little taller than the label's
  text. It sits just left of the label on both the nav's
  **Tunnel Vision** button and the Task Card's **Tunnel Vision** button.
- Selecting a task marks only its own card, with the aura above; every
  link and every other card keeps its usual look.
- A completed task's title is struck through; a completed box or gate is
  dashed. Out-of-scope styling is gone.
- **A temporary task's** card has a background of wide diagonal stripes —
  a faint tint of the text colour over the card's usual near-white — and
  keeps the ordinary card outline. Each stripe is about 8px wide, and the
  gap between stripes is the same width as a stripe. The card's checkboxes
  — the task's own tick and any checklist items' boxes — sit on top of the
  stripes: an unticked box is filled with the card's near-white and casts a
  small shadow.
  Selection draws alongside it as on any card, and it
  stays the same once the task is completed.
- **A temporary task group's** box has the same diagonal stripes over its
  usual recessed background, turned 90° from a card's: a card's stripes
  rise left to right, a group's fall left to right. The box keeps its
  ordinary outline. Its tick
  sits on top of the stripes, filled and casting a small shadow, like a
  temporary card's. A temporary gate's circle is outlined with a dashed
  line in the accent colour.
- A card shows the whole text of each note it carries, permanent or per-job,
  wrapped, the card growing as tall as its notes need. The first note sits
  under the title across a plain gap of whitespace, wider than the gap
  between note lines. A card carrying both shows the permanent note first,
  then the per-job note below it under a separator line.
- Every task card is drawn in the same plain card colour, edge to edge.
- A card's header, including a group box's or a temporary group's, holds
  its title, its tick or add button, and its notes. The tick (or a
  temporary group's add button) sits in the header's top-left corner, with
  the title to its right. Both kinds of note below are indented from the
  card's left padding by the same amount, far enough that the first letter
  of an unindented checklist item's text, in either note, starts a couple of
  pixels right of the title's first letter; the item's checkbox sits just
  left of that, under the tick. The last note (or the title, when there are no
  notes) is followed only by the card's bottom padding. Under a note that
  padding is tight: about one note line's height below the last line of
  text.
- A group box's header flows straight into the tasks it holds across plain
  whitespace. Without notes, the header ends a few pixels below the title,
  and the first task inside starts close under it.
- The two kinds of note are styled apart on a card: a permanent note is
  upright (not italic), regular weight, in the card's full-strength text
  colour; a per-job note is in the lighter secondary text colour. Both are
  flush left and use the same monospace face, size and weight, so neither
  competes with the task's title. On completed work both fade to the same
  muted colour.
- **Checklists in notes.** In either kind of note, a line written as
  `- [ ] text` or `- [x] text` is drawn on the card as a checkbox followed by
  the text — empty for `[ ]`, ticked for `[x]` — keeping that note's styling
  and indent. Leading spaces before the `-` indent the item, box and all; a
  long item wraps with its continuation lines aligned under the item's text,
  clear of the box. The box is small and drawn in the note's muted colour —
  an outline when empty, filled with a tick mark when ticked, the tick
  filling nearly the whole box with a one-pixel margin around it — and outlines
  in the accent colour on hover or keyboard focus; on completed work it fades
  with the note. Clicking the box on the card, or pressing Enter or Space
  while it has focus, toggles it and rewrites that
  line's marker in the note's text (`[ ]` ↔ `[x]`), saved like any other
  edit; the click toggles the box only, leaving the task's selection and
  flyout as they are. The note's text is the source of truth: the flyout's
  note fields show and edit the raw text, markers included, and every other
  line of the note is drawn as plain text.
  - **GIVEN** the cursor is in either the permanent note or the per-job
    note text box in the flyout, and **GIVEN** the cursor is on a line
    beginning with `- [ ] ` or `- [x] `, **WHEN** Enter is pressed, **THEN** the cursor
    moves to the next line after a newly inserted `- [ ] `. A line whose
    marker follows leading spaces counts too; the inserted `- [ ] ` starts
    at the beginning of its line, unindented. With the cursor partway
    through the item's text, the text after the cursor moves onto the new
    item's line, following the inserted `- [ ] `.
  - **GIVEN** the cursor is on a line containing a checkbox (checked or
    unchecked), **WHEN** Enter is pressed, **THEN** the next line only ever
    has one checkbox. With the cursor in the line's leading spaces or its
    `- [ ] ` / `- [x] ` marker, an empty `- [ ] ` item is inserted above and
    the line moves down whole, marker and tick state included, with the
    cursor at the start of its text. With a selection that starts in the
    marker, the marker stays on its line and the selected text after it is
    replaced; with a selection that ends inside another line's marker, that
    marker is replaced along with the selection.
  - **GIVEN** the current line is an empty unchecked item, `- [ ] ` with the
    cursor right after it (leading spaces allowed), **WHEN** Enter is
    pressed, **THEN** the checkbox marker is wiped out: that line becomes an
    empty line, and the cursor sits at the start of a new plain line below
    it.
  - **GIVEN** the cursor is in either note text box in the flyout and on a
    line not starting with `- [ ] ` or `- [x] `, **WHEN** Ctrl+L is pressed,
    **THEN** `- [ ] ` is added to the start of the line.
  - **GIVEN** the cursor is in either note text box in the flyout and on a
    line starting with `- [ ] `, **WHEN** Ctrl+L is pressed, **THEN** `- [ ] `
    is replaced with `- [x] `.
  - **GIVEN** the cursor is on a line with an incomplete checkbox, **WHEN**
    Ctrl+L is pressed, **THEN** the checkbox gets checked **AND** the cursor
    stays on that line, with the text it was in.
  - **GIVEN** the cursor is in either note text box in the flyout and on a
    line starting with `- [x] `, **WHEN** Ctrl+L is pressed, **THEN** `- [x] `
    is replaced with `- [ ] `.
  - For Ctrl+L, a marker that follows leading spaces counts as starting the
    line, and is rewritten where it stands. A line starting with `- [ ]` or
    `- [x]` with no space after the bracket counts as starting with the
    marker too: Ctrl+L toggles its `[ ]` ↔ `[x]` and adds the space after
    the bracket, so `- [ ]foo` becomes `- [x] foo`. Whether Ctrl+L adds a
    marker, ticks an item or unticks one, the cursor stays with the text it
    was in. The box
    keeps focus; the change saves like any other typing
    in the box. Inside a note box, Ctrl+L acts on the note only.
  - **GIVEN** the Tunnel Vision screen or the Node Details Flyout showing a
    note box with a checklist item, **WHEN** the `x` or ` ` between that
    item's `[` and `]` is clicked, **THEN** the checkbox is toggled. The
    click rewrites the marker in place (`[ ]` ↔ `[x]`), the cursor stays
    where the click put it, and the change saves like any other typing in
    the box. A click with Shift, Ctrl, Alt or Meta held, or a double or
    triple click, places the cursor or selects text as usual.

---

## 11. Deliberately not features

- **Upstream / Downstream** counts were removed from the node panel; the real In
  and Out link lists stayed.
- Transitive links across finished work are not shown.
- The app never deletes a file, and never writes anywhere but the checklist
  file and the linked bid file.

---

## 12. Editing this document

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

---

## TODO

- Drop the "HOLDS N" count from the box-picker rows in the Group field's
  Reassign and Duplicate pickers (section 6, "Duplicating into groups") — it's
  clutter in the picker list, the same way it was on the board's box headers.
- Pressing Escape while typing in the task **Notes** field (section 6, "Node
  Details Flyout") should commit the text and blur the field, instead of
  whatever it currently does.
- Let a temporary group have predecessors. Section 6, "Temporary groups"
  currently drops a parked task's prerequisites from the drawing entirely
  (only its downstream links are kept); this would keep incoming links to
  the temp-group box instead of dropping them.
- Rename the app's file(s) and the folder they live in to match its actual
  name (section 1) — target name not decided yet.
- Set up a remote for this repo and push it there — no remote is configured
  yet (`git remote -v` is empty).
- New feature: pressing Enter after a search (section 6, "Search") should
  pan/zoom the board to fit every match in view. Needs a decision on how this
  relates to the existing step-through-hits behavior Enter has today — e.g.
  fit-all on the first Enter, then step through on subsequent presses, or fit
  is a separate trigger entirely.
