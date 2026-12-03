(function () {
  "use strict";

  const NS = "http://www.w3.org/2000/svg";
  const EMPTY = JSON.stringify({ nodes: [], edges: [] }, null, 2);   // the board with no file linked
  const TEMP_BOX = "tempgroup:__display__:";   // prefix for the drawn-only group boxes
  const NODE_W = 216;
  const PAD_X = 14;
  const PAD_TOP = 13;
  const LINE_H = 18;
  const MAX_LINES = 3;
  const TICK_ROOM = 22;       // room the header tick (or add button) takes ahead of a title
  const GATE_TEXT_W = 116;
  const GATE_GROW = 1.3;       // a gate's circle, over the least that fits its label
  const NOTE_LINE_H = 13;
  const NOTE_FONT = '400 10.5px "IBM Plex Mono", ui-monospace, Menlo, monospace';
  const H_GAP = 88;
  const V_GAP = 22;
  const LABEL_BASE = 14;         // group/temp-group header label size at 100% zoom
  const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

  // A local calendar date as YYYY-MM-DD, so dates compare as plain strings.
  function dayKey(d) {
    const p = (k) => String(k).padStart(2, "0");
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate());
  }
  // The local date `days` midnights from now.
  function daysFromToday(days) {
    const d = new Date();
    return dayKey(new Date(d.getFullYear(), d.getMonth(), d.getDate() + days));
  }
  function showDay(key) {
    const [y, m, d] = key.split("-").map(Number);
    return new Date(y, m - 1, d).toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" });
  }

  const $ =(id) => document.getElementById(id);
  const svg = $("canvas");
  const view = $("view");
  const gBand = $("gBand");
  const gGhosts = $("gGhosts");
  const gEdges = $("gEdges");
  const gGroups = $("gGroups");
  const gGates = $("gGates");
  const gEdgesTop = $("gEdgesTop");
  const gNodes = $("gNodes");
  const gTitleGhosts = $("gTitleGhosts");
  const gTitles = $("gTitles");
  // Task cards are HTML, in a layer over the whole SVG drawing, so every link
  // runs beneath them; cardView carries the same pan and zoom as #view.
  const cardLayer = $("cardLayer");
  const cardView = $("cardView");
  const cardGhosts = $("cardGhosts");
  const cardNodes = $("cardNodes");
  // Board-wide state (linking, dragging, picking, the loop ring) goes on both
  // layers, so the drawing's CSS and the cards' Tailwind variants both see it.
  const boardClasses = {
    add(c) { svg.classList.add(c); cardLayer.classList.add(c); },
    remove(c) { svg.classList.remove(c); cardLayer.classList.remove(c); },
    toggle(c, on) { svg.classList.toggle(c, on); cardLayer.classList.toggle(c, on); }
  };

  let G = null;          // laid-out graph
  let selected = null;   // uuid
  let tf = { x: 0, y: 0, k: 1 };
  let groupLabelEls = [];     // the <text class="label"> for every group/temp-group header, current render
  let labelZoomK = null;      // tf.k last applied to those labels, so a pan alone skips the work

  /* ---------- text measurement ---------- */

  const meas = document.createElement("canvas").getContext("2d");
  function wrap(text, maxWidth, font, maxLines) {
    const LIMIT = maxLines || MAX_LINES;
    meas.font = font;
    const words = String(text).split(/\s+/).filter(Boolean);
    const lines = [];
    let cur = "";
    for (const w of words) {
      const t = cur ? cur + " " + w : w;
      if (meas.measureText(t).width <= maxWidth || !cur) {
        cur = t;
      } else {
        lines.push(cur);
        cur = w;
      }
    }
    if (cur) lines.push(cur);
    if (lines.length > LIMIT) {
      const kept = lines.slice(0, LIMIT);
      let last = kept[LIMIT - 1];
      while (last.length > 1 && meas.measureText(last + "…").width > maxWidth) last = last.slice(0, -1);
      kept[LIMIT - 1] = last + "…";
      return kept;
    }
    return lines.length ? lines : [""];
  }

  // A note line written "- [ ] text" or "- [x] text" is a checklist item,
  // drawn on the card as a checkbox and the text.
  const CHECK_RE = /^( *)- \[([ xX])\] ?(.*)$/;
  const CHECK_W = 15;         // room the checkbox takes ahead of an item's text
  // A note sits in far enough that a checklist item's text starts just right of
  // the card's title.
  const NOTE_INDENT = TICK_ROOM - CHECK_W + 2;

  function wrapNoteLine(line, maxWidth) {
    const out = [];
    const indent = (line.match(/^ */) || [""])[0];
    while (line.length) {
      if (meas.measureText(line).width <= maxWidth) { out.push(line); break; }
      let cut = line.length;
      while (cut > 1 && meas.measureText(line.slice(0, cut)).width > maxWidth) cut--;
      let brk = line.lastIndexOf(" ", cut);
      if (brk <= indent.length) brk = cut;          // one long word: hard break
      out.push(line.slice(0, brk));
      line = indent + line.slice(brk).replace(/^ +/, "");
    }
    return out;
  }

  // Each drawn line is { text, dx }, dx being how far in from the note's left
  // edge it starts. The first line of a checklist item also carries
  // box: { line, checked, dx } — its source line in the note and where the
  // checkbox sits.
  function noteLines(text, maxWidth) {
    meas.font = NOTE_FONT;
    const out = [];
    const src = String(text).split("\n");
    for (let i = 0; i < src.length; i++) {
      const line = src[i].replace(/\t/g, "    ");
      if (!line.trim()) { out.push({ text: "", dx: 0 }); continue; }
      const m = CHECK_RE.exec(line);
      if (m) {
        const boxDx = meas.measureText(m[1]).width;
        const dx = boxDx + CHECK_W;
        const parts = m[3] ? wrapNoteLine(m[3], Math.max(20, maxWidth - dx)) : [""];
        parts.forEach((t, k) => out.push(k
          ? { text: t, dx: dx }
          : { text: t, dx: dx, box: { line: i, checked: m[2] !== " ", dx: boxDx } }));
        continue;
      }
      wrapNoteLine(line, maxWidth).forEach((t) => out.push({ text: t, dx: 0 }));
    }
    return out;
  }

  /* ---------- parse + validate ---------- */

  // Where a temporary group can be pinned, measured from the Next Up Band.
  const TG_COLS = ["before", "next", "after"];

  // A task can be parked in a named temporary group. "review: true" is how the
  // first version of this wrote it, so those files still open.
  function tempGroupOf(n) {
    if (typeof n.tempGroup === "string" && n.tempGroup.trim()) return n.tempGroup.trim();
    return n.review === true ? "Review" : null;
  }

  // "parent" is how earlier files spelled this field, before it was renamed
  // to "group" to match how it's actually talked about. Those files still open.
  function groupOf(n) {
    if (typeof n.group === "string" && n.group) return n.group;
    return typeof n.parent === "string" && n.parent ? n.parent : null;
  }

  // Free-text labels a task carries, matched by a tag-link elsewhere in the
  // file. Not valid on a gate. Trimmed and deduplicated on load.
  function tagsOf(n) {
    if (n.gate === true || !Array.isArray(n.tags)) return [];
    const seen = new Set();
    const out = [];
    n.tags.forEach((t) => {
      if (typeof t !== "string") return;
      const v = t.trim();
      if (v && !seen.has(v)) { seen.add(v); out.push(v); }
    });
    return out;
  }

  // Ranks are pairs: each task lists the tasks ranked directly above it
  // (`above`, saved as `outrankedBy`), and pairs join into chains. Every
  // task's set of tasks ranked above it through a chain, keyed by uuid.
  // A group's ranks pass to the tasks it holds: a member takes on its
  // group's own pairs, and a pair naming a group names its members too.
  function ranksAbove(nodes) {
    const kidsOf = new Map();
    nodes.forEach((n) => {
      if (!n.group) return;
      if (!kidsOf.has(n.group)) kidsOf.set(n.group, []);
      kidsOf.get(n.group).push(n.uuid);
    });
    const byUuid = new Map(nodes.map((n) => [n.uuid, n]));
    const widen = (ids) => ids.flatMap((p) => [p].concat(kidsOf.get(p) || []));
    const direct = new Map(nodes.map((n) => {
      const box = n.group ? byUuid.get(n.group) : null;
      return [n.uuid, widen((n.above || []).concat(box ? box.above || [] : []))];
    }));
    const out = new Map();
    nodes.forEach((n) => {
      const s = new Set();
      const todo = direct.get(n.uuid).slice();
      while (todo.length) {
        const p = todo.pop();
        if (s.has(p)) continue;
        s.add(p);
        (direct.get(p) || []).forEach((q) => todo.push(q));
      }
      out.set(n.uuid, s);
    });
    return out;
  }

  // The old `rank` field: fractional-index keys compared character by
  // character, most important first; equal keys fall back to uuid order.
  function byRank(a, b) {
    if (a.rank !== b.rank) return a.rank < b.rank ? -1 : 1;
    return a.uuid < b.uuid ? -1 : a.uuid > b.uuid ? 1 : 0;
  }

  function parse(raw) {
    let data;
    try {
      data = JSON.parse(raw);
    } catch (e) {
      throw new Error("Invalid JSON: " + e.message);
    }
    if (!data || typeof data !== "object") throw new Error("Expected an object with nodes and edges.");
    if (!Array.isArray(data.nodes)) throw new Error("Missing a nodes array.");
    if (!Array.isArray(data.edges)) throw new Error("Missing an edges array.");

    const nodes = [];
    const byId = new Map();
    const today = dayKey(new Date());
    // Template tasks live off the board: kept apart from everything the
    // layout, gates and links work over, so a link naming one finds nothing
    // there and is dropped like any other dangling link.
    const templates = [];
    const tmplById = new Map();
    data.nodes.forEach((n, i) => {
      if (!n || typeof n !== "object") throw new Error("nodes[" + i + "] is not an object.");
      const uuid = n.uuid;
      if (typeof uuid !== "string" || !uuid) throw new Error("nodes[" + i + "] has no uuid.");
      if (byId.has(uuid) || tmplById.has(uuid)) throw new Error("Duplicate uuid: " + uuid);
      if (n.width !== undefined) {
        if (n.gate === true) throw new Error("Gate " + uuid + " can't carry a width.");
        if (!Number.isInteger(n.width) || n.width < 1) {
          throw new Error("Task " + uuid + " has width " + JSON.stringify(n.width) + " — it must be a positive integer.");
        }
      }
      if (n.outrankedBy !== undefined || n.rank !== undefined) {
        if (n.gate === true) throw new Error("Gate " + uuid + " can't carry a rank.");
        if (n.template === true) throw new Error("Template " + uuid + " can't carry a rank.");
      }
      if (n.snoozeUntil !== undefined) {
        if (n.gate === true) throw new Error("Gate " + uuid + " can't be snoozed.");
        if (n.template === true) throw new Error("Template " + uuid + " can't be snoozed.");
        if (typeof n.snoozeUntil !== "string" || !DATE_RE.test(n.snoozeUntil)) {
          throw new Error("Task " + uuid + " has snoozeUntil " + JSON.stringify(n.snoozeUntil) + " — it must be a YYYY-MM-DD date.");
        }
      }
      if (n.outrankedBy !== undefined && !Array.isArray(n.outrankedBy)) {
        throw new Error("Task " + uuid + " has outrankedBy " + JSON.stringify(n.outrankedBy) + " — it must be a list of uuids.");
      }
      if (n.template === true) {
        const bad =["gate", "done", "projectSpecific", "review"].filter((k) => n[k] === true)
          .concat(["group", "parent", "tempGroup"].filter((k) => typeof n[k] === "string" && n[k]));
        if (bad.length) throw new Error("Template " + uuid + " can't carry " + bad.join(", ") + ".");
        const t = {
          uuid: uuid,
          description: typeof n.description === "string" ? n.description : "",
          doneSelf: false, done: false, gate: false,
          notes: typeof n.notes === "string" ? n.notes : "",
          details: typeof n.details === "string" ? n.details : "",
          pinned: false, hideCleared: false,
          groupSelf: null, group: null, tgroup: null, pSpec: false,
          tags: tagsOf(n), span: n.width || 1,
          kids: [], raw: n, template: true, above: [], ranked: false, in: [], out: [], layer: 0
        };
        tmplById.set(uuid, t);
        templates.push(t);
        return;
      }
      const node = {
        uuid: uuid,
        description: typeof n.description === "string" ? n.description : "",
        doneSelf: n.gate !== true && n.done === true,
        done: n.gate !== true && n.done === true,   // containers recompute below
        gate: n.gate === true,
        notes: typeof n.notes === "string" ? n.notes : "",
        details: typeof n.details === "string" ? n.details : "",
        pinned: n.pinned === true,
        hideCleared: n.gate === true && n.hideWhenCleared === true,
        groupSelf: groupOf(n),
        group: groupOf(n),
        tgroup: tempGroupOf(n),
        pSpec: n.projectSpecific === true,
        tags: tagsOf(n),
        span: n.width || 1,           // columns the card stretches across
        // the local date it wakes on; one already reached is simply awake
        snoozeUntil: typeof n.snoozeUntil === "string" && n.snoozeUntil > today ? n.snoozeUntil : null,
        above:Array.isArray(n.outrankedBy) ? n.outrankedBy.slice() : [],   // tasks ranked directly above
        oldRank: typeof n.rank === "string" ? n.rank : null,                // the old spelling, folded in below
        kids: [],
        raw: n,                       // kept so unknown fields survive a save
        in: [], out: [], layer: 0
      };
      byId.set(uuid, node);
      nodes.push(node);
    });
    // Old `rank` keys load as one chain, each ranked directly below the one
    // before it in key order.
    const oldRanked = nodes.filter((n) => n.oldRank !== null)
      .sort((a, b) => byRank({ rank: a.oldRank, uuid: a.uuid }, { rank: b.oldRank, uuid: b.uuid }));
    oldRanked.forEach((n, i) => { if (i) n.above.push(oldRanked[i - 1].uuid); });
    nodes.forEach((n) => { delete n.oldRank; });
    nodes.forEach((n) => {
      if (n.group && tmplById.has(n.group)) {
        throw new Error("Task " + n.uuid + " sits inside template " + n.group + " — templates hold nothing.");
      }
    });

    // Nesting goes one level and no further: a box holds tasks, and a task in a
    // box holds nothing. Gates are circles, so they stay out of it either way.
    nodes.forEach((n) => {
      if (!n.group) return;
      const p = byId.get(n.group);
      if (!p || p === n || p.gate || n.gate) n.group = n.groupSelf = null;
    });
    const holds = new Set(nodes.filter((n) => n.group).map((n) => n.group));
    nodes.forEach((n) => { if (n.group && holds.has(n.uuid)) n.group = n.groupSelf = null; });

    // A rank naming itself, a missing task, a gate, a template (templates
    // aren't in byId yet), or pairing a group with a task it holds is
    // dropped; a repeat goes quietly.
    let rankDropped = 0;
    nodes.forEach((n) => {
      const keep = [];
      n.above.forEach((p) => {
        const o = typeof p === "string" ? byId.get(p) : null;
        if (!o || o === n || o.gate || n.group === p || o.group === n.uuid) { rankDropped++; return; }
        if (keep.indexOf(p) === -1) keep.push(p);
      });
      n.above = keep;
    });
    const rankUp = ranksAbove(nodes);
    nodes.forEach((n) => {
      if (rankUp.get(n.uuid).has(n.uuid)) {
        throw new Error("Task " + n.uuid + " is ranked above itself through a loop of ranks.");
      }
    });
    nodes.forEach((n) => { n.ranked = n.above.length > 0; });
    nodes.forEach((n) => n.above.forEach((p) => { byId.get(p).ranked = true; }));
    // a task in a ranked group spills by its group's ranks
    nodes.forEach((n) => { n.rankedEff = n.ranked || (!!n.group && byId.get(n.group).ranked); });

    // A temporary assignment is a way of looking at a task, not a change to the
    // plan: everything put in the same group is gathered into a box of its own
    // for the duration. The box is drawn, never saved, and each task keeps
    // whatever real box the file says it belongs to.
    nodes.forEach((n) => { if (n.gate || holds.has(n.uuid)) n.tgroup = null; });
    const groups = new Map();
    nodes.forEach((n) => {
      if (!n.tgroup) return;
      if (!groups.has(n.tgroup)) groups.set(n.tgroup, []);
      groups.get(n.tgroup).push(n);
    });
    [...groups.keys()].sort((a, b) => a.localeCompare(b)).forEach((name) => {
      const id = TEMP_BOX + name;
      if (byId.has(id)) return;
      const box = {
        uuid: id, description: name,
        doneSelf: false, done: false, gate: false,
        notes: "", details: "", pinned: false,
        groupSelf: null, group: null, tgroup: null, pSpec: false,
        tags: [], span: 1, snoozeUntil: null,
        kids: [], raw: null, synthetic: true, above: [], ranked: false, in: [], out: [], layer: 0
      };
      byId.set(id, box);
      nodes.push(box);
      groups.get(name).forEach((n) => { n.group = id; });
    });

    nodes.forEach((n) => { if (n.group) byId.get(n.group).kids.push(n.uuid); });

    // Snoozed: its own wake date, or its box's, is still to come.
    nodes.forEach((n) => {
      n.asleep = !!n.snoozeUntil || (!!n.groupSelf && !!byId.get(n.groupSelf).snoozeUntil);
    });

    // Each group's chosen column, keyed by its name. One naming a group
    // nothing is parked in any more is left behind.
    const tgCols = new Map();
    const colsIn = data.tempGroupColumns;
    if (colsIn && typeof colsIn === "object" && !Array.isArray(colsIn)) {
      groups.forEach((_, name) => {
        if (TG_COLS.indexOf(colsIn[name]) !== -1) tgCols.set(name, colsIn[name]);
      });
    }

    // A box whose every task is parked has nothing of its own left to draw —
    // each of them is drawn in its temporary group instead.
    nodes.forEach((n) => { n.emptied = holds.has(n.uuid) && !n.kids.length; });

    const allNodes = nodes;
    const allEdges = [];
    const seen = new Set();
    const seenTag = new Set();
    let dropped = 0;
    data.edges.forEach((e, i) => {
      if (!e || typeof e !== "object") throw new Error("edges[" + i + "] is not an object.");
      const hasFrom = typeof e.from === "string" && e.from !== "";
      const hasTag = typeof e.fromTag === "string" && e.fromTag.trim() !== "";
      const t = e.to;
      if (hasFrom === hasTag) { dropped++; return; }   // exactly one of from/fromTag required
      if (!byId.has(t)) { dropped++; return; }
      if (hasFrom) {
        const f = e.from;
        if (!byId.has(f)) { dropped++; return; }
        const key = f + " " + t;
        if (seen.has(key) || f === t) { dropped++; return; }
        seen.add(key);
        allEdges.push({ from: f, to: t, raw: e, temp: e.temp === true });
      } else {
        const tag = e.fromTag.trim();
        const key = tag + " " + t;
        if (seenTag.has(key)) { dropped++; return; }
        seenTag.add(key);
        allEdges.push({ fromTag: tag, to: t, raw: e, temp: e.temp === true });
      }
    });

    // A tag-link stands for one prerequisite per task currently carrying its
    // tag. Everything downstream (gate clearance, layout, drawing) works off
    // this expanded list; only allEdges — the literal, one-edge-per-tag-link
    // set — gets saved back to the file.
    const byTag = new Map();
    nodes.forEach((n) => { n.tags.forEach((t) => {
      if (!byTag.has(t)) byTag.set(t, []);
      byTag.get(t).push(n.uuid);
    }); });
    const expEdges = [];
    allEdges.forEach((e) => {
      if (e.fromTag === undefined) { expEdges.push(e); return; }
      (byTag.get(e.fromTag) || []).forEach((uuid) => {
        expEdges.push({ from: uuid, to: e.to, raw: e.raw, temp: e.temp, tagSrc: e });
      });
    });

    // Hiding finished work is a view, never an edit: the whole document stays in
    // allNodes/allEdges (that is what gets saved) and the chain is rebuilt around
    // anything hidden, so the remaining work still reads as one flow.
    // A box is finished when it says so itself, or when there is nothing left
    // inside it to do.
    allNodes.forEach((n) => {
      if (!n.kids.length) { n.done = n.doneSelf; n.groupDone = false; return; }
      const ks = n.kids.map((k) => byId.get(k));
      const clear = ks.every((c) => c.done);
      n.done = n.doneSelf || clear;
      n.groupDone = clear && !n.doneSelf;
    });

    // A gate is passed once nothing it waits on is still outstanding. A passed
    // gate satisfies the gates downstream of it, so chains of milestones clear
    // in order. Computed in topological order so that resolves in one pass.
    const parentsOf = new Map();
    const kids = new Map();
    const indeg = new Map();
    allNodes.forEach((n) => { parentsOf.set(n.uuid, []); kids.set(n.uuid, []); indeg.set(n.uuid, 0); });
    expEdges.forEach((e) => {
      parentsOf.get(e.to).push(e.from);
      kids.get(e.from).push(e.to);
      indeg.set(e.to, indeg.get(e.to) + 1);
    });
    const queue = allNodes.filter((n) => indeg.get(n.uuid) === 0).map((n) => n.uuid);
    const settled = new Set();
    while (queue.length) {
      const id = queue.shift();
      const n = byId.get(id);
      if (n.gate) {
        // A gate clears when nothing it waits on is still outstanding — but a
        // gate that waits on nothing has cleared nothing, so it stays put.
        // (every() on an empty list is true, which had them vanish at birth.)
        const waits = parentsOf.get(id);
        n.passed = waits.length > 0 && waits.every((p) => {
          const q = byId.get(p);
          return q.done || (q.gate && q.passed);
        });
      } else {
        n.passed = false;
      }
      settled.add(id);
      kids.get(id).forEach((k) => {
        indeg.set(k, indeg.get(k) - 1);
        if (indeg.get(k) === 0) queue.push(k);
      });
    }
    allNodes.forEach((n) => { if (!settled.has(n.uuid)) n.passed = false; });   // sits on a cycle

    // Clearing a gate's prerequisites doesn't retire it. A milestone earns its
    // place as long as anything either side of it is still outstanding — the
    // work waiting on the far side still wants the marker in front of it. Only
    // when everything it touches is finished does it go. A gate flagged
    // hide-when-cleared follows its own rule instead (see below).
    const done = (id) => { const q = byId.get(id); return q.done || (q.gate && q.passed); };
    allNodes.forEach((n) => {
      n.spent = n.gate && n.passed && !n.hideCleared
             && parentsOf.get(n.uuid).concat(kids.get(n.uuid)).every(done);
    });

    // The Prereqs view: the chosen item and everything upstream of it, walked
    // through the stored links (tag-links fanned out). A box waits on
    // everything inside it; a task inside a box waits on the box's own
    // predecessors. A box drawn only to hold a chain task is a container —
    // its other tasks stay out.
    const outside = new Set();
    const holders = new Set();     // boxes in the chain only to hold chain tasks
    if (prereqFor) {
      const chain = new Set();
      const reached = new Set();
      const ownKids = (id) => allNodes.filter((k) => k.groupSelf === id).map((k) => k.uuid);
      const reach = (id) => {
        if (reached.has(id) || !byId.has(id)) return;
        reached.add(id);
        chain.add(id);
        parentsOf.get(id).forEach(reach);
        const n = byId.get(id);
        if (!n.synthetic) ownKids(id).forEach(reach);
        if (n.groupSelf) { chain.add(n.groupSelf); parentsOf.get(n.groupSelf).forEach(reach); }
      };
      const p = prereqFor;
      let found;
      if (p.uuid) {
        found = byId.has(p.uuid) && !byId.get(p.uuid).synthetic;
        if (found) reach(p.uuid);
      } else {
        found = allEdges.some((e) => e.to === p.to
          && (p.tag !== undefined ? e.fromTag === p.tag : e.from === p.from));
        if (found) {
          if (p.tag !== undefined) (byTag.get(p.tag) || []).forEach(reach);
          else reach(p.from);
          chain.add(p.to);
          if (byId.get(p.to).groupSelf) chain.add(byId.get(p.to).groupSelf);
        }
      }
      if (!found) prereqFor = null;
      else {
        // whatever a chain task is drawn inside comes along as its container
        [...chain].forEach((id) => { const g = byId.get(id).group; if (g) chain.add(g); });
        chain.forEach((id) => { if (!reached.has(id) && id !== p.to) holders.add(id); });
        allNodes.forEach((n) => { if (!chain.has(n.uuid)) outside.add(n.uuid); });
      }
    }
    // Group Tunnel Vision: the one group and what it holds, nothing else.
    if (groupTunnelVisionFor) {
      const box = byId.get(groupTunnelVisionFor);
      if (!box || box.synthetic || !box.kids.length) groupTunnelVisionFor = null;
      else {
        const keep = new Set([box.uuid].concat(box.kids));
        allNodes.forEach((n) => { if (!keep.has(n.uuid)) outside.add(n.uuid); });
      }
    }

    const inactive = (n) => n.done || n.spent;
    const inactiveCount = allNodes.filter(inactive).length;
    const hidden = new Set(hideInactive ? allNodes.filter(inactive).map((n) => n.uuid) : []);
    allNodes.forEach((n) => { if (n.emptied) hidden.add(n.uuid); });
    // Snoozed work stays out of sight even when nothing else is left.
    const asleep = new Set(hideSnoozed ? allNodes.filter((n) => n.asleep).map((n) => n.uuid) : []);
    const snoozedCount = allNodes.filter((n) => n.snoozeUntil).length;
    const awake = allNodes.filter((n) => !asleep.has(n.uuid));
    let filterOverridden = false;
    if (awake.length && awake.every((n) => hidden.has(n.uuid) || outside.has(n.uuid))) {
      hidden.clear();                        // nothing would be left — show it all
      filterOverridden = true;
    }
    outside.forEach((id) => hidden.add(id));
    asleep.forEach((id) => hidden.add(id));

    // A box that is hidden takes what it holds with it. Ticking a box off also
    // closes it — but only while finished work is being hidden: asking to see
    // finished work is asking to see what is inside it, not just its lid.
    const collapse = () => allNodes.forEach((n) => {
      if (!n.kids.length) return;
      if (hidden.has(n.uuid) || (hideInactive && n.doneSelf)) n.kids.forEach((k) => hidden.add(k));
    });
    collapse();
    // A box left holding nothing on the board, snoozed work among it, goes too.
    allNodes.forEach((n) => {
      if (n.kids.length && n.kids.every((k) => hidden.has(k)) && n.kids.some((k) => asleep.has(k))) {
        hidden.add(n.uuid);
      }
    });
    // A box drawn only to hold chain tasks goes once none of them is left.
    holders.forEach((id) => {
      if (byId.get(id).kids.every((k) => hidden.has(k))) hidden.add(id);
    });

    // A gate flagged hide-when-cleared goes once nothing in front of it is
    // left on the board. Repeated until it settles, so a chain of flagged
    // gates folds away behind its last hidden prerequisite.
    if (hideInactive && !filterOverridden) {
      let grew = true;
      while (grew) {
        grew = false;
        allNodes.forEach((n) => {
          if (!n.gate || !n.hideCleared || hidden.has(n.uuid)) return;
          const waits = parentsOf.get(n.uuid);
          if (waits.length && waits.every((p) => hidden.has(p))) { hidden.add(n.uuid); grew = true; }
        });
      }
    }
    let shown = allNodes.filter((n) => !hidden.has(n.uuid));
    if (!shown.length && awake.length) {
      hidden.clear();
      outside.forEach((id) => hidden.add(id));
      asleep.forEach((id) => hidden.add(id));
      shown = allNodes.filter((n) => !hidden.has(n.uuid));
      filterOverridden = true;
    }
    allNodes.forEach((n) => {
      n.openKids = n.kids.filter((k) => !hidden.has(k));
      n.collapsed = n.kids.length > 0 && n.openKids.length === 0;
    });

    // A link with a hidden end is simply not drawn — hiding finished work
    // leaves a gap in the chain rather than inventing a link across it.
    const visibleById = new Map(shown.map((n) => [n.uuid, n]));
    const edges = [];
    expEdges.forEach((e) => {
      const head = byId.get(e.to);
      if (head && head.tgroup) return;      // parked: nothing comes before it
      if (!visibleById.has(e.from) || !visibleById.has(e.to)) return;
      // A box never points at what it holds.
      if (byId.get(e.from).group === e.to || byId.get(e.to).group === e.from) return;
      edges.push({ from: e.from, to: e.to, raw: e.raw, temp: e.temp === true,
                   tagSrc: e.tagSrc || null });
      visibleById.get(e.from).out.push(e.to);
      visibleById.get(e.to).in.push(e.from);
    });

    // A gate is a milestone on a chain, not work of its own. Once the filter has
    // taken away everything on both sides of it, it marks nothing — so it goes
    // too, rather than sitting on the board as a lone circle. It touches no
    // edge by definition, so nothing else has to be rebuilt.
    const lone = shown.filter((n) => n.gate && !n.in.length && !n.out.length);
    if (lone.length && lone.length < shown.length) {
      lone.forEach((n) => { visibleById.delete(n.uuid); hidden.add(n.uuid); });
      shown = shown.filter((n) => visibleById.has(n.uuid));
    }

    // Templates are found by uuid like anything else (the node details flyout
    // opens them), but never walked as part of the board.
    templates.forEach((t) => byId.set(t.uuid, t));
    templates.sort((a, b) => (a.description || a.uuid).localeCompare(b.description || b.uuid));

    return { nodes: shown, byId: visibleById, allById: byId, edges: edges, allNodes: allNodes,
             templates: templates, tgCols: tgCols,
             allEdges: allEdges, inactiveCount: inactiveCount, snoozedCount: snoozedCount,
             filterOverridden: filterOverridden,
             hiddenCount: hidden.size, dropped: dropped, rankDropped: rankDropped,
             rankUp: rankUp, source: data };
  }

  /* ---------- layout ---------- */

  // The Next Up Band's column: the left-most one holding an incomplete task
  // that isn't parked in a temporary group or snoozed. Null when there is none.
  function bandColumn(items) {
    const open = items.filter((it) => !it.node.gate && !it.node.tgroup && !it.node.done && !it.node.asleep);
    return open.length ? Math.min(...open.map((it) => it.layer)) : null;
  }

  // Vertical placement of one column, top to bottom in the order given.
  //
  // Each column is solved, not nudged: given where every item would *like* its
  // centre to sit, find the ordered, non-overlapping arrangement closest to
  // those wishes. That's isotonic regression, solved by pool-adjacent-violators.
  // It depends only on the wishes, so repeated passes converge instead of
  // ratcheting the column off up the canvas.
  function placeRun(L, want) {
    const n = L.length;
    if (!n) return;
    const off = new Array(n);       // minimum offset of item i from item 0
    let acc = 0;
    for (let i = 0; i < n; i++) { off[i] = acc; acc += L[i].h + V_GAP; }

    const d = new Array(n);         // wished-for top, in offset-free space
    for (let i = 0; i < n; i++) d[i] = (want[i] - L[i].h / 2) - off[i];

    const val = [], cnt = [];       // pool adjacent violators
    for (let i = 0; i < n; i++) {
      let v = d[i], c = 1;
      while (val.length && val[val.length - 1] > v) {
        const pv = val.pop(), pc = cnt.pop();
        v = (v * c + pv * pc) / (c + pc);
        c += pc;
      }
      val.push(v); cnt.push(c);
    }
    let i = 0;
    for (let bkt = 0; bkt < val.length; bkt++) {
      for (let k = 0; k < cnt[bkt]; k++, i++) L[i].y = val[bkt] + off[i];
    }
  }

  // One left-to-right layered arrangement, used twice: once for the canvas, and
  // again inside every box that holds nested tasks. Items come in as
  // {id, w, h}; they go out with x/y relative to the block's top-left corner,
  // and the block's own size comes back in the result.
  function arrange(items, links, opts) {
    opts = opts || {};
    const out = { w: 0, h: 0, depth: 0, cyclic: false, layers: [] };
    if (!items.length) return out;

    const byId = new Map(items.map((it) => [it.id, it]));
    const IN = new Map(), OUT = new Map();
    items.forEach((it) => { IN.set(it.id, []); OUT.set(it.id, []); });
    const seen = new Set();
    const SPAN = new Map();      // columns the target must sit after the source
    links.forEach((e) => {
      if (!byId.has(e.from) || !byId.has(e.to) || e.from === e.to) return;
      const k = e.from + " " + e.to;
      const span = e.span === undefined ? 1 : e.span;
      if (seen.has(k)) { SPAN.set(k, Math.max(SPAN.get(k), span)); return; }
      seen.add(k);
      SPAN.set(k, span);
      OUT.get(e.from).push(e.to);
      IN.get(e.to).push(e.from);
    });
    const spanOf = (f, t) => SPAN.get(f + " " + t);

    // A loop has no left-to-right reading, so the links that close one are set
    // aside and everything else is layered around them. Finding them with a
    // depth-first walk keeps the damage to the loop itself: the old pass gave up
    // on any task it couldn't reach topologically, which meant one accidental
    // loop dumped it AND everything downstream of it into the first column.
    const back = new Set();
    const state = new Map(items.map((it) => [it.id, 0]));   // 0 new, 1 open, 2 closed
    const walk = (root) => {
      const stack = [{ id: root, at: 0 }];
      state.set(root, 1);
      while (stack.length) {
        const top = stack[stack.length - 1];
        const outs = OUT.get(top.id);
        if (top.at >= outs.length) { state.set(top.id, 2); stack.pop(); continue; }
        const w = outs[top.at++];
        const st = state.get(w);
        if (st === 1) back.add(top.id + " " + w);          // closes a loop
        else if (st === 0) { state.set(w, 1); stack.push({ id: w, at: 0 }); }
      }
    };
    // start where the work starts, so the link that gets set aside is the one
    // reaching backwards rather than an arbitrary one in the middle
    items.filter((it) => !IN.get(it.id).length).forEach((it) => { if (!state.get(it.id)) walk(it.id); });
    items.forEach((it) => { if (!state.get(it.id)) walk(it.id); });

    // Walk each closing link back around its circle, so the badge can show the
    // whole ring rather than the single arrow that happens to close it.
    const ring = new Set();
    back.forEach((key) => {
      const cut = key.indexOf(" ");
      const f = key.slice(0, cut), t = key.slice(cut + 1);
      const prev = new Map([[t, null]]);
      const trail = [t];
      while (trail.length) {
        const v = trail.shift();
        if (v === f) break;
        OUT.get(v).forEach((w) => {
          if (prev.has(w) || (v === f && w === t)) return;
          prev.set(w, v);
          trail.push(w);
        });
      }
      if (!prev.has(f)) return;
      let cur = f;
      while (prev.get(cur)) { ring.add(prev.get(cur) + " " + cur); cur = prev.get(cur); }
      ring.add(key);
    });
    links.forEach((l) => { if (ring.has(l.from + " " + l.to)) l.ring = true; });
    out.ring = ring;

    const feeds = (id) => IN.get(id).filter((sc) => !back.has(sc + " " + id));
    const indeg = new Map(items.map((it) => [it.id, feeds(it.id).length]));
    const order = [];
    const q = items.filter((it) => !indeg.get(it.id)).map((it) => it.id);
    while (q.length) {
      const id = q.shift();
      order.push(id);
      OUT.get(id).forEach((t) => {
        if (back.has(id + " " + t)) return;
        indeg.set(t, indeg.get(t) - 1);
        if (indeg.get(t) === 0) q.push(t);
      });
    }
    const reached = new Set(order);
    items.forEach((it) => { if (!reached.has(it.id)) order.push(it.id); });
    const bump = new Map();                // id -> a column a crowded column spilled it to
    const layerAll = () => order.forEach((id) => {
      const it = byId.get(id);
      // a column this item can't start before
      let L = Math.max(it.floor || 0, bump.get(id) || 0);
      // a wide task feeds on from the last column it spans, not its first
      feeds(id).forEach((sc) => {
        const s = byId.get(sc);
        L = Math.max(L, s.layer + (s.span || 1) - 1 + spanOf(sc, id));
      });
      it.layer = L;
    });
    layerAll();
    // Crowded columns spill right by rank, left-most column first, across
    // the board's first three columns only (the fourth column on takes any
    // number of tasks, including what spills out of the third): past three
    // tasks, a task outranked by another in its column moves one column
    // right, taking what it feeds with it, one at a time, lowest first (the
    // one outranked by the most there; ties by uuid). The next column is
    // checked counting the newcomers. A task nothing in its column outranks
    // never moves. Only items marked `spill` count or move. Between ranked
    // tasks, one spilled more times outranks one spilled fewer (any spill
    // beats none); equal counts fall back to the chains of ranks (`above`,
    // everything ranked above the item). Being pushed as a successor isn't a
    // spill.
    const CROWD = 3, SPILL_COLUMNS = 3;
    if (items.some((it) => it.spill && it.ranked)) {
      const spills = new Map();            // id -> times spilled this layout
      const count = (it) => spills.get(it.id) || 0;
      const outranks = (p, q) => p.ranked && q.ranked
        && (count(p) !== count(q) ? count(p) > count(q) : q.above.has(p.id));
      const firstColumn = Math.min(...items.map((it) => it.layer));
      for (let c = firstColumn; c < firstColumn + SPILL_COLUMNS; c++) {
        for (;;) {
          const col = items.filter((it) => it.spill && it.layer === c);
          if (col.length <= CROWD) break;
          let low = null, lowBy = 0;
          col.forEach((q) => {
            const by = col.filter((p) => p !== q && outranks(p, q)).length;
            if (by && (by > lowBy || (by === lowBy && q.id > low.id))) { low = q; lowBy = by; }
          });
          if (!low) break;
          bump.set(low.id, c + 1);
          spills.set(low.id, count(low) + 1);
          layerAll();
        }
      }
    }
    // a floor that every item shares says nothing — slide the block back to 0
    const floorL = Math.min(...items.map((it) => it.layer));
    if (floorL > 0) items.forEach((it) => { it.layer -= floorL; });
    // packed: a column nothing sits in (or spans) closes up
    if (opts.compact) {
      const used = new Set();
      items.forEach((it) => { for (let c = it.layer; c < it.layer + (it.span || 1); c++) used.add(c); });
      const to = new Map([...used].sort((a, b) => a - b).map((c, i) => [c, i]));
      items.forEach((it) => { it.layer = to.get(it.layer); });
    }
    out.cyclic = back.size > 0;

    const depth = Math.max(...items.map((it) => it.layer + (it.span || 1)));
    const layers = Array.from({ length: depth }, () => []);
    items.forEach((it) => layers[it.layer].push(it));

    // Columns are as wide as their widest box, so a box holding nested tasks
    // pushes the next column clear of it instead of being overlapped. A wide
    // task doesn't set any column's width; it stretches across the columns it
    // spans, gaps included, and is measured again at that width.
    const narrow = (it) => (it.span || 1) === 1;
    const colX = [], colW = [];
    let x = 0;
    layers.forEach((L, c) => {
      const ws = L.filter(narrow).map((it) => it.w);
      colX[c] = x;
      colW[c] = ws.length ? Math.max(...ws) : NODE_W;
      L.forEach((it) => { it.x = x; });
      x += colW[c] + H_GAP;
    });
    items.forEach((it) => {
      if (narrow(it)) return;
      const last = it.layer + it.span - 1;
      it.w = colX[last] + colW[last] - colX[it.layer];
      if (it.fit) it.h = it.fit(it.w);
    });
    out.w = Math.max(0, x - H_GAP);

    // barycenter ordering to cut crossings
    const pos = new Map();
    layers.forEach((L) => L.forEach((it, i) => pos.set(it.id, i)));
    const bary = (it, dir) => {
      const refs = dir > 0 ? IN.get(it.id) : OUT.get(it.id);
      const vals = refs.map((id) => pos.get(id)).filter((v) => v !== undefined).sort((a, b) => a - b);
      if (!vals.length) return pos.get(it.id);
      const m = vals.length >> 1;
      return vals.length % 2 ? vals[m] : (vals[m - 1] + vals[m]) / 2;
    };
    for (let pass = 0; pass < 12; pass++) {
      const dir = pass % 2 === 0 ? 1 : -1;
      const seq = dir > 0 ? layers.slice(1) : layers.slice(0, -1).reverse();
      for (const L of seq) {
        L.sort((a, b) => bary(a, dir) - bary(b, dir));
        L.forEach((it, i) => pos.set(it.id, i));
      }
      layers.forEach((L) => L.forEach((it, i) => pos.set(it.id, i)));
    }

    // Vertical placement: each layer is solved by placeRun.
    const place = placeRun;
    const centreOf = (it) => it.y + it.h / 2;

    // start every layer stacked on a shared midline
    layers.forEach((L) => place(L, L.map(() => 0)));

    // then let each layer settle toward its neighbours
    const wish = (L, dir) => L.map((it) => {
      const refs = dir > 0 ? IN.get(it.id) : OUT.get(it.id);
      if (!refs.length) return centreOf(it);
      let sum = 0;
      refs.forEach((id) => { sum += centreOf(byId.get(id)); });
      return sum / refs.length;
    });

    for (let pass = 0; pass < 24; pass++) {
      const down = pass % 2 === 0;
      const seq = down ? layers.slice(1) : layers.slice(0, -1).reverse();
      seq.forEach((L) => place(L, wish(L, down ? 1 : -1)));
    }

    // Keep the whole run on one horizontal band: any residual drift between the
    // first and last layer is spread back out, so it reads as a band rather
    // than a diagonal climb.
    const mid = (L) => {
      if (!L.length) return null;
      const ys = L.map(centreOf).sort((a, b) => a - b);
      return ys[ys.length >> 1];
    };
    const filled = layers.map((L, i) => ({ i: i, m: mid(L) })).filter((x2) => x2.m !== null);
    if (filled.length > 1) {
      const first = filled[0], last = filled[filled.length - 1];
      const slope = (last.m - first.m) / (last.i - first.i);
      layers.forEach((L, i) => {
        const shift = slope * (i - first.i);
        L.forEach((it) => { it.y -= shift; });
      });
    }

    // Spacing inside a column follows where each box would *like* to sit — the
    // average of its neighbours — which can leave a chasm between two of them
    // when their neighbours are far apart. Keep the differential, cap the void.
    const MAX_GAP = V_GAP * 3;
    layers.forEach((L) => {
      if (L.length < 2) return;
      const col = L.slice().sort((a2, b2) => a2.y - b2.y);
      const last = col.length - 1;
      const was = (col[0].y + col[last].y + col[last].h) / 2;
      let shift = 0;
      for (let i = 1; i < col.length; i++) {
        col[i].y -= shift;
        const gap = col[i].y - (col[i - 1].y + col[i - 1].h);
        if (gap > MAX_GAP) { col[i].y -= gap - MAX_GAP; shift += gap - MAX_GAP; }
      }
      // put the column back where it sat, so the columns stay level with each other
      const now = (col[0].y + col[last].y + col[last].h) / 2;
      col.forEach((it) => { it.y += was - now; });
    });

    const minY = Math.min(...items.map((it) => it.y));
    items.forEach((it) => { it.y -= minY; });

    // A column is as wide as its widest member, so anything narrower — a small
    // task, or a gate's circle — was left hard against the column's left edge
    // with all the slack dumped on its right. Split the slack instead, so a
    // column reads as one centred stack. Nothing can reach past the column's
    // own right edge, so this can't collide with the column that follows.
    layers.forEach((L, c) => {
      L.forEach((it) => { if (narrow(it)) it.x += (colW[c] - it.w) / 2; });
    });

    out.w = Math.max(...items.map((it) => it.x + it.w));
    out.h = Math.max(...items.map((it) => it.y + it.h));
    out.depth = depth;
    out.layers = layers;
    return out;
  }

  // Room inside a box for the tasks it holds: the header carries the box's own
  // label, tick and note, and the rest is the nested block plus a margin.
  const GROUP_PAD = 16;
  const GROUP_TOP = 8;
  const GROUP_FOOT = 16;

  // The header height a label needs, and where its permanent note and its
  // per-job note (if either) start, at whatever line-height its lines are
  // currently drawn at. Takes a line-height rather than assuming LABEL_BASE's
  // so the zoomed-out header can be re-measured at its grown label size and
  // grow along with it. The permanent note, if any, sits above the per-job
  // note, under a separator; the first note sits under the title with a
  // plain gap, and the last is followed only by NOTE_FOOT. A box's header with
  // no notes ends TITLE_FOOT below its title, its tasks starting just under it.
  const NOTE_GAP = 20;        // title's last baseline to the first note's top
  const NOTE_FOOT = 14;       // the last note line's baseline to the card's bottom
  const TITLE_FOOT = 8;       // a box's last title baseline to the end of its header
  function headMetrics(n, lineH) {
    const titleBase = PAD_TOP + 13 + (n.lines.length - 1) * lineH;
    const pnoteTop = titleBase + NOTE_GAP;
    const noteTop = pnoteTop + (n.pnoteLines.length ? n.pnoteLines.length * NOTE_LINE_H + 9 : 0);
    const last = n.noteLines.length ? [noteTop, n.noteLines.length]
               : (n.pnoteLines.length ? [pnoteTop, n.pnoteLines.length] : null);
    const head = last ? last[0] + 2 + (last[1] - 1) * NOTE_LINE_H + NOTE_FOOT
               : (n.openKids && n.openKids.length) ? titleBase + TITLE_FOOT
               : PAD_TOP * 2 + n.lines.length * lineH + 15;
    return { head: head, pnoteTop: pnoteTop, noteTop: noteTop };
  }

  // Label, notes and the height they need, at whatever width the box turns out
  // to be — a box holding tasks is measured again once its contents are laid out.
  function measureHead(n, width) {
    const labelFont = '500 14px Archivo, sans-serif';
    const textW = width - PAD_X * 2;
    n.lines = wrap(n.description || n.uuid, textW - TICK_ROOM, labelFont);
    n.pnoteLines = n.details ? noteLines(n.details, textW - NOTE_INDENT) : [];
    n.noteLines = n.notes ? noteLines(n.notes, textW - NOTE_INDENT) : [];
    n.head = isCard(n) ? cardHeight(n) : headMetrics(n, LINE_H).head;
  }

  // A task card is an HTML element (renderCard), not part of the drawing:
  // anything that isn't a gate, a temporary group or a box holding tasks.
  function isCard(n) {
    return !n.gate && !n.synthetic && !(n.openKids && n.openKids.length);
  }

  // A card's height, matching renderCard's classes: p-3 above and below,
  // gap-2 between the title row and each note, and a border-t with pt-2 over
  // a per-job note that follows a permanent one.
  const CARD_PAD = 12, CARD_GAP = 8, CARD_RULE = 9;
  function cardHeight(n) {
    let h = CARD_PAD * 2 + n.lines.length * LINE_H;
    if (n.pnoteLines.length) h += CARD_GAP + n.pnoteLines.length * NOTE_LINE_H;
    if (n.noteLines.length) {
      h += CARD_GAP + (n.pnoteLines.length ? CARD_RULE : 0) + n.noteLines.length * NOTE_LINE_H;
    }
    return h;
  }

  function measure(n) {
    if (n.gate) {
      const labelFont = '500 14px Archivo, sans-serif';
      n.lines = wrap(n.description || n.uuid, GATE_TEXT_W, labelFont, 4);
      const th = n.lines.length * LINE_H;
      // the label has to fit the circle, not just its bounding box; the circle
      // is then drawn roomier than that, so a gate reads big on the board
      const d = Math.ceil((Math.sqrt(GATE_TEXT_W * GATE_TEXT_W + th * th) + 20) * GATE_GROW);
      n.w = n.h = Math.max(125, d);
      n.head = n.h;
      return;
    }
    measureHead(n, NODE_W);
    n.h = n.head;
    n.w = NODE_W;
  }

  function layout(g) {
    g.nodes.forEach(measure);

    const open = g.nodes.filter((n) => n.openKids && n.openKids.length);
    const isBox = new Set(open.map((n) => n.uuid));
    const boxOf = new Map();
    open.forEach((n) => n.openKids.forEach((k) => boxOf.set(k, n.uuid)));

    // One grid for everything. A box is not laid out — its members are, each in
    // the column its own prerequisites earn it, and the box is drawn around
    // wherever they land. That is what lets a box begin in the first column and
    // still reach a member waiting on something far to the right.
    const leaves = g.nodes.filter((n) => !isBox.has(n.uuid));
    // a box's own links belong to everything it holds
    const stands = (id) => (isBox.has(id) ? g.byId.get(id).openKids : [id]);
    const links = [];
    const seenLink = new Set();
    g.edges.forEach((e) => {
      stands(e.from).forEach((f) => stands(e.to).forEach((t) => {
        if (f === t) return;
        const k = f + " " + t;
        if (seenLink.has(k)) return;
        seenLink.add(k);
        links.push({ from: f, to: t, src: e });
      }));
    });

    // Parking a task drops what comes before it, which would otherwise land the
    // whole group box in the first column — the column that belongs to the work
    // that genuinely starts the job. Hold it one column in.
    const items = leaves.map((n) => ({ id: n.uuid, w: n.w, h: n.h, node: n,
                                       span: n.gate ? 1 : n.span,
                                       fit: (w) => { measureHead(n, w); return n.head; },
                                       group: boxOf.get(n.uuid) || null,
                                       // group Tunnel Vision keeps each task in its whole-board column
                                       floor: groupTunnelVisionColumns ? groupTunnelVisionColumns.get(n.uuid) || 0
                                            : n.tgroup ? 1 : 0,
                                       // while ranking is shown, ranks spill a crowded column
                                       spill: priorityView && !n.gate && !n.tgroup && !n.synthetic,
                                       ranked: priorityView && !!n.rankedEff,
                                       above: g.rankUp.get(n.uuid) || new Set(),
                                       pick: n.tgroup && !groupTunnelVisionColumns ? g.tgCols.get(n.tgroup) || null : null }));
    let blk = arrange(items, links, { compact: !!groupTunnelVisionFor });
    // A group pinned to a column is measured from the Next Up Band, which is
    // only known once everything has landed — so lay out, find the band, pin
    // the group's tasks there and lay out again until nothing moves. When a
    // group wants the column left of a band that already sits in the first
    // one, everything else is held one column further right to make room.
    if (items.some((it) => it.pick)) {
      const before = items.some((it) => it.pick === "before");
      let lift = 0;
      for (let pass = 0; pass < 4; pass++) {
        let B = bandColumn(items);
        if (B === null) break;
        if (B === 0 && before) { lift += 1; B += 1; }
        const at = { before: B - 1, next: B, after: B + 1 };
        let moved = false;
        items.forEach((it) => {
          const f = it.pick ? at[it.pick] : (it.node.tgroup ? 1 : 0) + lift;
          if (f !== it.floor) { it.floor = f; moved = true; }
        });
        if (!moved) break;
        blk = arrange(items, links, { compact: !!groupTunnelVisionFor });
      }
    }
    g.edges.forEach((e) => { e.loop = false; });
    g.nodes.forEach((n) => { n.loop = false; });
    links.forEach((l) => {
      if (!l.ring) return;
      if (l.src) l.src.loop = true;
      [l.from, l.to].forEach((id) => { const n = g.byId.get(id); if (n) n.loop = true; });
    });
    items.forEach((it) => {
      it.node.x = it.x; it.node.y = it.y; it.node.layer = it.layer;
      it.node.w = it.w; it.node.h = it.h;
    });
    // the columns a card covers: just its own, or several for a wide task
    const colsOf = (n) => {
      const out = [];
      for (let c = n.layer; c < n.layer + (n.gate ? 1 : n.span); c++) out.push(c);
      return out;
    };

    // Chrome a box needs around what it holds: a title bar above, a margin
    // below, and a margin either side.
    open.forEach((n) => { measureHead(n, NODE_W); });

    // Each box reserves a band across every column it reaches, so nothing that
    // isn't its own can come to rest inside it.
    const taken = new Map();     // column -> [{top, bottom}]
    const claim = (cols, top, bottom) => cols.forEach((c) => {
      if (!taken.has(c)) taken.set(c, []);
      taken.get(c).push({ top: top, bottom: bottom });
    });

    // Links run level wherever they can, but each column is pulled into one
    // tight stack first. Each box and each loose task is a unit, and units are
    // placed a column at a time, left to right, in the column they begin in —
    // so a box spanning several columns answers to the left-most of them, and
    // the columns to its right make do around it. A unit wants the spot where
    // its incoming link runs level (the middle one, if several); that wish
    // only orders the column and decides where its stack sits.
    const itemOf = new Map(items.map((it) => [it.id, it]));
    const mid = (n) => n.y + n.h / 2;
    // the middle one, never a blend: with two, lining up with one of them keeps
    // that link level, where splitting the difference would skew both
    const median = (vs) => vs.slice().sort((a, b) => a - b)[(vs.length - 1) >> 1];
    // While ranking is shown, of two cards in one column ranked against each
    // other (directly or through a chain), the higher sits above. The column
    // otherwise keeps the order `cmp` gives it: each step takes the first card
    // in that order that nothing left to place outranks.
    const rankOrder = (L, uuidOf, cmp) => {
      const rest = L.slice().sort(cmp);
      if (!priorityView) return rest;
      const up = (u) => g.rankUp.get(uuidOf(u)) || new Set();
      const out = [];
      while (rest.length) {
        let i = rest.findIndex((q) => !rest.some((p) => p !== q && up(q).has(uuidOf(p))));
        if (i < 0) i = 0;
        out.push(rest.splice(i, 1)[0]);
      }
      return out;
    };

    const units = open.map((n) => {
      const ks = n.openKids.map((k) => g.byId.get(k));
      const mine = new Set(n.openKids);
      // the box is drawn as one rectangle, so it holds every column between its
      // first member and its last, not just the ones it has members in
      const used = [...new Set(ks.map((c) => c.layer))].sort((a, b) => a - b);
      const cols = [];
      const end = Math.max(...ks.map((x) => colsOf(x).pop()));
      for (let c = used[0]; c <= end; c++) cols.push(c);
      n.x = Math.min(...ks.map((x) => x.x)) - GROUP_PAD;
      n.w = Math.max(...ks.map((x) => x.x + x.w)) + GROUP_PAD - n.x;
      measureHead(n, n.w);
      const was = ks.reduce((a, x) => a + itemOf.get(x.uuid).y + x.h / 2, 0) / ks.length;

      // Members, measured from the top of the box's inner area. One fed by
      // another member sits level with it; the rest stack from the top. A wide
      // member placed in a column further left holds its stretch of every
      // column it reaches, and the members there move down clear of it.
      const wideIn = new Map();     // column -> [{top, bottom}]
      used.forEach((c) => {
        const col = ks.filter((x) => x.layer === c).map((x) => {
          const src = g.edges.filter((e) => e.to === x.uuid && mine.has(e.from)
                                            && g.byId.get(e.from).layer < c)
            .map((e) => mid(g.byId.get(e.from)));
          return { x: x, h: x.h, want: src.length ? median(src) : null,
                   at: itemOf.get(x.uuid).y };
        });
        const ordered = rankOrder(col, (r) => r.x.uuid, (p, q) => (p.want === null) !== (q.want === null)
          ? (p.want === null ? -1 : 1)
          : (p.want === null ? p.at - q.at : p.want - q.want));
        col.splice(0, col.length, ...ordered);
        placeRun(col, col.map((r) => (r.want === null ? r.h / 2 : r.want)));
        const held = wideIn.get(c) || [];
        let below = -Infinity;
        col.forEach((r) => {
          let y = Math.max(r.y, below);
          for (let hit = true; hit;) {
            hit = false;
            held.forEach((b) => {
              if (y < b.bottom + V_GAP && y + r.h + V_GAP > b.top) { y = b.bottom + V_GAP; hit = true; }
            });
          }
          r.y = y;
          below = y + r.h + V_GAP;
          r.x.y = r.y;
          colsOf(r.x).slice(1).forEach((k) => {
            if (!wideIn.has(k)) wideIn.set(k, []);
            wideIn.get(k).push({ top: y, bottom: y + r.h });
          });
        });
      });
      const lo = Math.min(...ks.map((x) => x.y));
      const hi = Math.max(...ks.map((x) => x.y + x.h));
      ks.forEach((x) => { x.y += n.head + GROUP_TOP - lo; });
      n.y = 0;
      n.h = n.head + GROUP_TOP + (hi - lo) + GROUP_FOOT;
      return { n: n, ks: ks, cols: cols, first: used[0], wish: was - n.h / 2 };
    });
    items.filter((it) => !it.group).forEach((it) => {
      it.node.y = 0;
      units.push({ n: it.node, ks: [], cols: colsOf(it.node), first: it.layer, wish: it.y });
    });
    const byFirst = new Map();
    units.forEach((u) => {
      if (!byFirst.has(u.first)) byFirst.set(u.first, []);
      byFirst.get(u.first).push(u);
    });

    const settled = new Set();
    const put = (u, top) => {
      claim(u.cols, top, top + u.n.h);
      u.n.y += top;
      u.ks.forEach((x) => { x.y += top; });
      u.self.forEach((id) => settled.add(id));
    };
    [...byFirst.keys()].sort((a, b) => a - b).forEach((c) => {
      const fresh = byFirst.get(c);
      fresh.forEach((u) => {
        u.self = new Set([u.n.uuid, ...u.ks.map((x) => x.uuid)]);
        // each settled link in, as the top this unit would need to meet it level
        const tops = [];
        g.edges.forEach((e) => {
          if (!u.self.has(e.to) || u.self.has(e.from) || !settled.has(e.from)) return;
          const a = g.byId.get(e.from), b = g.byId.get(e.to);
          if (!a || !b || a.x + a.w >= b.x) return;     // a back link has no level
          tops.push(mid(a) - mid(b));                   // b is still measured from 0
        });
        u.want = tops.length ? median(tops) : u.wish;
      });
      const ordered = rankOrder(fresh, (u) => u.n.uuid, (a, b) => (a.want + a.n.h / 2) - (b.want + b.n.h / 2));
      fresh.splice(0, fresh.length, ...ordered);

      // A rigid stack, cards one gap apart, sat where it best meets the wishes.
      const stack = (L) => {
        let acc = 0;
        const off = L.map((u) => { const o = acc; acc += u.n.h + V_GAP; return o; });
        return { off: off, h: acc - V_GAP,
                 best: L.reduce((s, u, i) => s + u.want - off[i], 0) / L.length };
      };
      // what's already held here, and in the further columns a wide task or a
      // box beginning here reaches into
      const reach = new Set([c]);
      fresh.forEach((u) => u.cols.forEach((k) => reach.add(k)));
      const held = [...reach].flatMap((k) => taken.get(k) || []);
      if (!held.length) {
        const s = stack(fresh);
        fresh.forEach((u, i) => put(u, s.best + s.off[i]));
        return;
      }
      // Boxes from columns further left already hold part of this column, and
      // they don't move for it. The rest packs tight against them, above or
      // below by which side of them it would rather sit.
      const lo = Math.min(...held.map((r) => r.top));
      const hi = Math.max(...held.map((r) => r.bottom));
      const centre = (lo + hi) / 2;
      // as many go above as would rather sit there, keeping the column's order
      const nAbove = fresh.filter((u) => u.want + u.n.h / 2 < centre).length;
      const above = fresh.slice(0, nAbove);
      const below = fresh.slice(nAbove);
      if (above.length) {
        const s = stack(above);
        above.forEach((u, i) => put(u, lo - V_GAP - s.h + s.off[i]));
      }
      if (below.length) {
        const s = stack(below);
        below.forEach((u, i) => put(u, hi + V_GAP + s.off[i]));
      }
    });

    // Boxes and loose tasks draw in toward the board's horizontal midline.
    // Each one, nearest the midline first, takes the free spot nearest it, on
    // either side, when that's nearer than where it sits — hopping over
    // whatever is in the way when there's room past it — so the gaps a
    // column-at-a-time placement leaves get filled. While ranking is shown,
    // nothing passes one it is ranked against. Repeated until nothing moves,
    // so one can follow another that moved ahead.
    if (units.length > 1) {
      const boardTop = Math.min(...units.map((u) => u.n.y));
      const boardBottom = Math.max(...units.map((u) => u.n.y + u.n.h));
      const centreLine = (boardTop + boardBottom) / 2;
      const shareColumn = (a, b) => a.cols.some((c) => b.cols.includes(c));
      const rankedAgainst = (a, b) => priorityView && [...a.self].some((p) => [...b.self].some((q) =>
        (g.rankUp.get(p) || new Set()).has(q) || (g.rankUp.get(q) || new Set()).has(p)));
      const slideToCentre = (u) => {
        const h = u.n.h, y = u.n.y;
        const centred = centreLine - h / 2;
        let lowest = -Infinity, highest = Infinity;
        const others = units.filter((v) => v !== u && shareColumn(u, v));
        others.forEach((v) => {
          if (!rankedAgainst(u, v)) return;
          if (v.n.y >= y + h) highest = Math.min(highest, v.n.y - V_GAP - h);
          else if (v.n.y + v.n.h <= y) lowest = Math.max(lowest, v.n.y + v.n.h + V_GAP);
        });
        const free = (t) => others.every((v) => t + h + V_GAP <= v.n.y + 0.5
                                                || t >= v.n.y + v.n.h + V_GAP - 0.5);
        const candidates = [centred];
        others.forEach((v) => candidates.push(v.n.y - V_GAP - h, v.n.y + v.n.h + V_GAP));
        let best = y;
        candidates.forEach((t) => {
          if (t < lowest - 0.5 || t > highest + 0.5 || !free(t)) return;
          if (Math.abs(t - centred) < Math.abs(best - centred) - 0.5) best = t;
        });
        if (best === y) return false;
        u.n.y = best;
        u.ks.forEach((x) => { x.y += best - y; });
        return true;
      };
      for (let pass = 0; pass < 8; pass++) {
        const nearestFirst = units.slice().sort((a, b) =>
          Math.abs(mid(a.n) - centreLine) - Math.abs(mid(b.n) - centreLine));
        let moved = false;
        nearestFirst.forEach((u) => { if (slideToCentre(u)) moved = true; });
        if (!moved) break;
      }
    }

    // normalise to positive coordinates
    const top0 = Math.min(...g.nodes.map((n) => n.y));
    g.nodes.forEach((n) => { n.y += 18 - top0; });
    g.nodes.forEach((n) => { n.fx = n.x; n.fy = n.y; });

    g.cyclic = blk.cyclic;
    g.layers = blk.layers;
    g.depth = blk.depth;
    g.width = Math.max(...g.nodes.map((n) => n.x + n.w));
    g.height = Math.max(...g.nodes.map((n) => n.y + n.h)) + 40;

    // The Next Up Band: the left-most column holding an incomplete task. A
    // task sits one column right of its latest predecessor, so nothing in
    // that column can be waiting on anything still outstanding. Gates aren't
    // work, so they neither anchor the band nor stretch it.
    const tasks = items.filter((it) => !it.node.gate && !it.node.tgroup);
    const first = bandColumn(items);
    if (first !== null) {
      const col1 = tasks.filter((it) => it.layer === first);
      const BAND_PAD = 26;
      const BAND_VPAD = BAND_PAD * 5;
      const x0 = Math.min(...col1.map((it) => it.node.x)) - BAND_PAD;
      const x1 = Math.max(...col1.map((it) => it.node.x + it.node.w)) + BAND_PAD;
      // A member nested in a task group pushes the band's top and bottom past
      // the box's own top and bottom — its header sits above the card and its
      // footer margin below — so the tint isn't cut short partway through it.
      const vSpan = col1.map((it) => {
        if (it.group) { const b = g.byId.get(it.group); return { top: b.y, bottom: b.y + b.h }; }
        return { top: it.node.y, bottom: it.node.y + it.node.h };
      });
      const y0 = Math.min(...vSpan.map((v) => v.top)) - BAND_VPAD;
      const y1 = Math.max(...vSpan.map((v) => v.bottom)) + BAND_VPAD;
      g.band = { x: x0, w: x1 - x0, top: y0, h: y1 - y0 };
    } else g.band = null;
    return g;
  }


  /* ---------- rendering ---------- */

  function el(tag, attrs, parent) {
    const e = document.createElementNS(NS, tag);
    for (const k in attrs) e.setAttribute(k, attrs[k]);
    if (parent) parent.appendChild(e);
    return e;
  }

  function edgePath(a, b) {
    const x1 = a.x + a.w, y1 = a.y + a.h / 2;
    const x2 = b.x, y2 = b.y + b.h / 2;
    if (x2 > x1) {
      const dx = Math.max(36, (x2 - x1) * 0.5);
      return `M ${x1} ${y1} C ${x1 + dx} ${y1}, ${x2 - dx} ${y2}, ${x2} ${y2}`;
    }
    // back edge: loop out and around
    const lift = Math.min(a.y, b.y) - 34;
    return `M ${x1} ${y1} C ${x1 + 70} ${y1}, ${x2 - 70} ${lift}, ${x2} ${y2}`;
  }

  function render(g) {
    if (anim) { cancelAnimationFrame(anim); anim = null; }
    const groupLabels = [];
    gGhosts.style.opacity = "";
    cardGhosts.style.opacity = "";
    gBand.textContent = "";
    if (g.band) {
      el("rect", { x: g.band.x, y: g.band.top, width: g.band.w, height: g.band.h,
                   rx: 12 }, gBand);
      const cap = el("text", { x: g.band.x + 14, y: g.band.top + 22 }, gBand);
      cap.textContent = "Next up";
    }
    gEdges.textContent = "";
    gGroups.textContent = "";
    gGates.textContent = "";
    gEdgesTop.textContent = "";
    gNodes.textContent = "";
    gTitles.textContent = "";
    cardNodes.textContent = "";

    // Three bands, bottom to top: ordinary links, the boxes that hold tasks,
    // then the links that touch what's in those boxes. A link to a nested task
    // has to cross the box wall to reach it, so it rides over the box; every
    // other link passes behind, where it can't be mistaken for one going in.
    const nested = (id) => { const n = g.byId.get(id); return !!(n && n.group); };

    g.edges.forEach((e) => {
      const a = g.byId.get(e.from), b = g.byId.get(e.to);
      const d = edgePath(a, b);
      const over = nested(e.from) || nested(e.to);
      const grp = el("g", { class: "edgeg" + (e.temp ? " temp" : "") + (over ? " over" : "")
                            + (e.loop ? " loop" : "")
                            + (e.tagSrc ? " tagged" : "") },
                     over ? gEdgesTop : gEdges);
      const p = el("path", {
        d: d,
        class: "edge" + (b.x <= a.x ? " back" : ""),
        "marker-end": "url(#arrow)"
      }, grp);
      const hit = el("path", { d: d, class: "hit" }, grp);
      const t = el("title", {}, grp);
      t.textContent = a.description + " → " + b.description
        + (e.temp ? "  (temporary)" : "")
        + (e.tagSrc ? "  (tag: " + e.tagSrc.fromTag + ")" : "")
        + "  (click to select)";
      hit.addEventListener("click", (ev) => {
        ev.stopPropagation();
        if (linking || dragged) return;
        selectEdge(e);
      });
      hit.addEventListener("pointerdown", (ev) => ev.stopPropagation());
      e.node = p;
      e.hit = hit;
      e.g = grp;
    });

    g.nodes.forEach((n) => {
      const kind = n.in.length === 0 ? "root" : (n.out.length === 0 ? "leaf" : "");
      const holds = n.openKids.length > 0;
      const cls = "node " + kind + (n.gate ? " gate" : "") + (holds ? " group" : "")
               + (n.synthetic ? " review" : "") + (n.tgroup ? " flagged" : "")
               + (n.kids.length && !holds ? " closed" : "")
               + (n.pSpec ? " pspec" : "")
               + (n.done ? " done" : "") + (n.passed ? " passed" : "")
               + (n.asleep ? " snoozed" : "")
               + (n.loop ? " loop" : "");
      if (isCard(n)) { renderCard(n, cls); return; }
      const grp = el("g", {
        class: cls,
        transform: `translate(${n.x},${n.y})`,
        tabindex: "0", role: "button"
      }, holds ? gGroups : (n.gate ? gGates : gNodes));
      grp.style.opacity = "";

      // A held box's own title — its name, id line, note and tick —
      // is drawn again in a top-most layer so nothing, not a link and not
      // another box, ever paints over it. The box's background and its
      // ports stay where they were, in their normal place in the stack.
      const hdrGrp = holds ? el("g", { class: cls, transform: `translate(${n.x},${n.y})` }, gTitles) : null;
      if (hdrGrp) hdrGrp.style.opacity = "";
      const hdr = hdrGrp || grp;
      // A temporary group's whole header is one click target for its flyout;
      // laid down first so the header's own controls stay on top of it.
      if (n.synthetic && hdrGrp) {
        el("rect", { class: "hdrhit", x: 0, y: 0, width: n.w, height: n.head }, hdrGrp);
      }

      if (n.gate) {
        el("circle", { class: "box", cx: n.w / 2, cy: n.h / 2, r: n.w / 2 - 1 }, grp);
      } else {
        // A temporary group box is striped like a temporary card.
        const stripes = holds && n.pSpec ? " !fill-[url(#temporaryStripes)]" : "";
        el("rect", { class: "box" + stripes, x: 0, y: 0, width: n.w, height: n.h }, grp);
      }

      if (!n.gate && !n.synthetic) {
      // A box that is only finished because everything inside it is says so, but
      // there is nothing to un-tick here — reopen one of the tasks instead.
      const derived = n.groupDone;
      const tick = el("g", {
        class: "tick" + (derived ? " derived" : ""),
        transform: `translate(${PAD_X},${PAD_TOP})`,
        tabindex: derived ? "-1" : "0",
        role: "checkbox",
        "aria-checked": String(n.done),
        "aria-disabled": String(derived)
      }, hdr);
      el("rect", { class: "tickbox [.pspec_&]:drop-shadow-sm", x: 0, y: 0, width: 15, height: 15, rx: 3.5 }, tick);
      el("path", { class: "tickmark", d: "M 3.5 8 L 6.4 11 L 11.5 4.4" }, tick);
      const tt = el("title", {}, tick);
      tt.textContent = derived
        ? "Everything inside this box is finished"
        : (n.done ? "Completed — click to reopen"
                  : (n.kids.length ? "Mark complete and close the box" : "Mark complete"));
      const flip = (ev) => {
        ev.stopPropagation(); ev.preventDefault();
        if (derived) { note("This box is finished because everything inside it is."); return; }
        setDone(n.uuid, !n.done);
      };
      tick.addEventListener("click", flip);
      tick.addEventListener("pointerdown", (ev) => ev.stopPropagation());
      tick.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") flip(ev);
      });
      }

      // A temporary group is display-only, so it carries no tick — this is
      // its one header control, in the same top-left spot the tick would
      // otherwise sit.
      if (n.synthetic) {
      const addBtn = el("g", {
        class: "addTemp",
        transform: `translate(${PAD_X},${PAD_TOP})`,
        tabindex: "0",
        role: "button",
        "aria-label": "Add a task to " + n.description
      }, hdr);
      el("rect", { class: "addTempBox", x: 0, y: 0, width: 15, height: 15, rx: 3.5 }, addBtn);
      el("path", { class: "addTempMark", d: "M 7.5 3.5 V 11.5 M 3.5 7.5 H 11.5" }, addBtn);
      const at = el("title", {}, addBtn);
      at.textContent = "Add a task to “" + n.description + "”";
      const go = (ev) => { ev.stopPropagation(); ev.preventDefault(); addTaskToTempGroup(n.description); };
      addBtn.addEventListener("click", go);
      addBtn.addEventListener("pointerdown", (ev) => ev.stopPropagation());
      addBtn.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") go(ev);
      });
      }

      if (n.gate) {
        const cx = n.w / 2;
        const top = n.h / 2 - ((n.lines.length - 1) * LINE_H) / 2 + 5;
        const label = el("text", { class: "label", x: cx, y: top, "text-anchor": "middle" }, grp);
        n.lines.forEach((ln, i) => {
          const ts = el("tspan", { x: cx, dy: i ? LINE_H : 0 }, label);
          searchableText(ts, ln);
        });
        // grows on zoom-out like a group's label, kept centred on the circle
        label.dataset.cy = n.h / 2;
        groupLabels.push(label);
      } else {
        const label = el("text", { class: "label", x: PAD_X + TICK_ROOM, y: PAD_TOP + 13 }, hdr);
        n.lines.forEach((ln, i) => {
          const ts = el("tspan", { x: PAD_X + TICK_ROOM, dy: i ? LINE_H : 0 }, label);
          searchableText(ts, ln);
        });
        if (holds) groupLabels.push(label);
        const metrics = headMetrics(n, LINE_H);
        // Only a per-job note under a permanent one gets a separator.
        const drawNote = (lines, field, top, x, cls, rule) => {
          if (rule) el("line", {
            class: "notesep",
            x1: PAD_X, y1: top - 9,
            x2: n.w - PAD_X, y2: top - 9
          }, hdr);
          const txt = el("text", { class: cls, x: x, y: top + 2, "xml:space": "preserve" }, hdr);
          lines.forEach((ln, i) => {
            const ts = el("tspan", { x: x + ln.dx, dy: i ? NOTE_LINE_H : 0,
                                     "xml:space": "preserve" }, txt);
            searchableText(ts, ln.text || " ");
            if (ln.box) drawNoteCheck(hdr, n.uuid, field, ln.box, x + ln.box.dx, top + 2 + i * NOTE_LINE_H);
          });
        };
        if (n.pnoteLines && n.pnoteLines.length) {
          drawNote(n.pnoteLines, "details", metrics.pnoteTop, PAD_X + NOTE_INDENT, "note pnote", false);
        }
        if (n.noteLines && n.noteLines.length) {
          drawNote(n.noteLines, "notes", metrics.noteTop, PAD_X + NOTE_INDENT, "note", n.pnoteLines.length > 0);
        }
      }

      const title = el("title", {}, grp);
      title.textContent = n.description;
      if (hdrGrp) {
        const title2 = el("title", {}, hdrGrp);
        title2.textContent = title.textContent;
      }

      if (!n.synthetic) [["in", 0], ["out", n.w]].forEach(([side, x]) => {
        const port = el("g", {
          class: "port " + side,
          transform: `translate(${x},${n.h / 2})`,
          tabindex: "0",
          role: "button",
          "aria-label": side === "in" ? "Add a prerequisite" : "Add a dependent task"
        }, grp);
        el("circle", { r: 8.5, cx: 0, cy: 0 }, port);
        el("path", { d: "M -4 0 H 4 M 0 -4 V 4" }, port);
        const pt = el("title", {}, port);
        pt.textContent = side === "in"
          ? "Add a prerequisite — click, then pick the task that must come first"
          : "Add a dependent — click, then pick the task that comes after";
        const start = (ev) => { ev.stopPropagation(); ev.preventDefault(); beginLink(n.uuid, side); };
        port.addEventListener("click", start);
        port.addEventListener("pointerdown", (ev) => ev.stopPropagation());
        port.addEventListener("keydown", (ev) => {
          if (ev.key === "Enter" || ev.key === " ") start(ev);
        });
      });

      // The rank buttons straddle the bottom border of a task card, centred,
      // or the top border of a box, just in from its left edge (section 6,
      // "Ranking"); CSS shows them while the card or header is selected or
      // hovered.
      if (!n.gate && !n.synthetic) {
        const RB_W = 24, RB_H = 18, RB_GAP = 4;
        const barX = holds ? PAD_X + (3 * RB_W + 2 * RB_GAP) / 2 : n.w / 2;
        const bar = el("g", { class: "rankbar", transform: `translate(${barX},${holds ? 0 : n.h})` }, hdr);
        const it = holds ? "group" : "task";
        [["after", "←", -1, "Rank the task you click next directly above this " + it],
         ["clear", "×", 0, n.ranked ? "Remove this " + it + "'s ranks" : "This " + it + " has no rank"],
         ["before", "→", 1, "Rank the task you click next directly below this " + it]]
          .forEach(([what, glyph, slot, tip]) => {
            const off = !n.ranked && what === "clear";
            const b = el("g", {
              class: "rankbtn " + what + (off ? " off" : ""),
              transform: `translate(${slot * (RB_W + RB_GAP) - RB_W / 2},${-RB_H / 2})`,
              tabindex: off ? "-1" : "0", role: "button",
              "aria-label": tip, "aria-disabled": String(off)
            }, bar);
            el("rect", { x: 0, y: 0, width: RB_W, height: RB_H, rx: 4 }, b);
            const t = el("text", { x: RB_W / 2, y: RB_H / 2 + 4.5, "text-anchor": "middle" }, b);
            t.textContent = glyph;
            el("title", {}, b).textContent = tip;
            const go = (ev) => {
              ev.stopPropagation(); ev.preventDefault();
              if (off) return;
              if (what === "clear") clearRank(n.uuid);
              else beginRankPick(n.uuid, what);
            };
            b.addEventListener("click", go);
            b.addEventListener("pointerdown", (ev) => ev.stopPropagation());
            b.addEventListener("keydown", (ev) => {
              if (ev.key === "Enter" || ev.key === " ") go(ev);
            });
          });
      }

      // The red × in the card's bottom-left corner deletes the task in one
      // click (section 6, "Card delete button"); shown with the rank buttons.
      if (!n.gate && !n.synthetic && !holds) {
        const DB = 18;
        const del = el("g", {
          class: "cardel",
          transform: `translate(${-DB / 2},${n.h - DB / 2})`,
          tabindex: "0", role: "button", "aria-label": "Delete this task"
        }, grp);
        el("rect", { x: 0, y: 0, width: DB, height: DB, rx: 4 }, del);
        const dt = el("text", { x: DB / 2, y: DB / 2 + 4.5, "text-anchor": "middle" }, del);
        dt.textContent = "×";
        el("title", {}, del).textContent = "Delete this task — Ctrl+Z to undo";
        const go = (ev) => { ev.stopPropagation(); ev.preventDefault(); deleteNode(n.uuid); };
        del.addEventListener("click", go);
        del.addEventListener("pointerdown", (ev) => ev.stopPropagation());
        del.addEventListener("keydown", (ev) => {
          if (ev.key === "Enter" || ev.key === " ") go(ev);
        });
      }


      // Hover only previews a link in progress — it never dims the graph. Wired
      // on the title layer too, when there is one, so hovering the title
      // behaves the same as hovering the rest of the box.
      (hdrGrp ? [grp, hdrGrp] : [grp]).forEach((t) => {
        t.addEventListener("mouseenter", () => {
          if (linking) previewTarget(n.uuid);
          else if (nesting) previewNest(n.uuid);
          else if (cardDrag) previewCardDrop(n.uuid);
        });
        t.addEventListener("mouseleave", () => {
          if (linking) previewTarget(null);
          else if (nesting) previewNest(null);
          else if (cardDrag) previewCardDrop(null);
        });
      });

      if (n.synthetic) {
        grp.removeAttribute("tabindex");
        grp.removeAttribute("role");
        if (hdrGrp) {
          hdrGrp.setAttribute("tabindex", "0");
          hdrGrp.setAttribute("role", "button");
          hdrGrp.setAttribute("aria-label", "Temporary group " + n.description);
          const openTg = (ev) => {
            ev.stopPropagation();
            if (tunnelVisionPick) return;
            if (rankPick) { cancelRankPick(); return; }
            if (dragged || linking || nesting) return;
            toggleTgPanel(n.description);
          };
          hdrGrp.addEventListener("click", openTg);
          hdrGrp.addEventListener("keydown", (ev) => {
            if (ev.target !== hdrGrp) return;
            if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); openTg(ev); }
          });
        }
      } else {
        const onClick = (ev) => {
          ev.stopPropagation();
          if (dragged) return;
          if (tunnelVisionPick) { toggleTvPick(n.uuid); return; }
          if (rankPick) { completeRankPick(n.uuid); return; }
          if (linking) { completeLink(n.uuid); return; }
          if (nesting) { completeNest(n.uuid); return; }
          select(n.uuid);
        };
        grp.addEventListener("click", onClick);
        grp.addEventListener("keydown", (ev) => {
          if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); select(n.uuid); }
        });
        // The title layer is never a separate tab stop — grp already is one
        // for this node — but a direct click on it still selects, same as
        // clicking anywhere else on the box.
        if (hdrGrp) hdrGrp.addEventListener("click", onClick);
        // Dragging this card by click-and-hold regroups it (section 6, "Drag
        // to regroup") rather than panning the board — left-drag only pans
        // when it starts on empty canvas. Only an eligible task — not a
        // gate, not itself holding tasks — can start one; a box-holding
        // task or gate falls through with no listener here, so a left-press
        // on either does nothing (it doesn't pan either, since it isn't on
        // empty canvas).
        if (dragEligible(n)) {
          grp.addEventListener("pointerdown", (ev) => {
            if (ev.button !== 0 || linking || nesting || duping || rankPick || tunnelVisionPick) return;
            ev.stopPropagation();
            beginCardDrag(n.uuid, ev);
          });
        }
      }
      n.node = grp;
      n.hdrNode = hdrGrp;
    });

    groupLabelEls = groupLabels;
    labelZoomK = null;           // force a fresh apply — these are new elements
    updateGroupLabelFonts();
  }

  function html(tag, cls, parent) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (parent) parent.appendChild(e);
    return e;
  }

  // A card's look. State classes land on the card itself (sel, done, …)
  // or on #cardLayer (showloop). The selected card's aura is a shadow divided
  // by --zoom, so it holds its on-screen width as the board zooms out.
  const CARD_CLASSES = "node card absolute left-0 top-0 bg-[var(--node-bg)] shadow-md"
    + " pointer-events-auto cursor-pointer select-none group/card !transition-none"
    + " [&.pspec]:bg-[image:repeating-linear-gradient(-45deg,color-mix(in_srgb,var(--ink)_9%,transparent)_0_8px,transparent_8px_16px)]"
    + " [&.sel]:shadow-[0_0_calc(16px/var(--zoom,1))_calc(4px/var(--zoom,1))_var(--color-info)]"
    + " [.showloop_&:not(.loop)]:opacity-30";

  // A task card, as an HTML element over the drawing (section 5, "Links").
  function renderCard(n, cls) {
    const card = html("div", CARD_CLASSES + " " + cls, cardNodes);
    card.style.width = n.w + "px";
    card.style.height = n.h + "px";
    card.style.transform = `translate(${n.x}px,${n.y}px)`;
    card.tabIndex = 0;
    card.setAttribute("role", "button");
    card.title = n.description;

    const body = html("div", "card-body p-3 gap-2", card);
    const head = html("div", "flex items-start gap-2", body);

    // A box that is only finished because everything inside it is has
    // nothing to un-tick here — reopen one of the tasks instead.
    const derived = n.groupDone;
    // On a temporary card's stripes the box is filled and lifted, so it
    // reads as sitting on top of them.
    const tick = html("input", "checkbox checkbox-xs mt-px not-checked:bg-[var(--node-bg)] [.pspec_&]:shadow-sm", head);
    tick.type = "checkbox";
    tick.checked = !!n.done;
    tick.title = derived ? "Everything inside this box is finished" : "Mark complete";
    tick.addEventListener("click", (ev) => {
      ev.stopPropagation(); ev.preventDefault();
      if (derived) { note("This box is finished because everything inside it is."); return; }
      setDone(n.uuid, !n.done);
    });
    tick.addEventListener("pointerdown", (ev) => ev.stopPropagation());

    const label = html("div", "whitespace-pre-line text-[14px] leading-[18px] font-medium [.done_&]:line-through", head);
    n.lines.forEach((ln, i) => searchableText(html("span", "", label), (i ? "\n" : "") + ln));

    // Only a per-job note under a permanent one gets a separator.
    const drawNote = (lines, field, cls) => {
      const box = html("div", "pl-[9px] font-mono text-[10.5px] leading-[13px] " + cls, body);
      lines.forEach((ln) => {
        const row = html("div", "relative h-[13px] whitespace-pre", box);
        row.style.paddingLeft = ln.dx + "px";
        searchableText(html("span", "", row), ln.text);
        if (ln.box) drawCardNoteCheck(row, n.uuid, field, ln.box);
      });
    };
    if (n.pnoteLines.length) drawNote(n.pnoteLines, "details", "");
    if (n.noteLines.length) {
      drawNote(n.noteLines, "notes", "opacity-70" + (n.pnoteLines.length ? " border-t border-base-300 pt-2" : ""));
    }

    // Hover only previews a link in progress — it never dims the graph.
    card.addEventListener("mouseenter", () => {
      if (linking) previewTarget(n.uuid);
      else if (nesting) previewNest(n.uuid);
      else if (cardDrag) previewCardDrop(n.uuid);
    });
    card.addEventListener("mouseleave", () => {
      if (linking) previewTarget(null);
      else if (nesting) previewNest(null);
      else if (cardDrag) previewCardDrop(null);
    });
    card.addEventListener("click", (ev) => {
      ev.stopPropagation();
      if (dragged) return;
      if (tunnelVisionPick) { toggleTvPick(n.uuid); return; }
      if (rankPick) { completeRankPick(n.uuid); return; }
      if (linking) { completeLink(n.uuid); return; }
      if (nesting) { completeNest(n.uuid); return; }
      select(n.uuid);
    });
    card.addEventListener("keydown", (ev) => {
      if (ev.target !== card) return;
      if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); select(n.uuid); }
    });
    // Dragging the card by click-and-hold regroups it (section 6, "Drag to
    // regroup") rather than panning the board.
    if (dragEligible(n)) {
      card.addEventListener("pointerdown", (ev) => {
        if (ev.button !== 0 || linking || nesting || duping || rankPick || tunnelVisionPick) return;
        ev.stopPropagation();
        beginCardDrag(n.uuid, ev);
      });
    }
    n.node = card;
    n.hdrNode = null;
  }

  // A checklist item's box on an HTML card. Clicking it only flips the
  // item — the task's selection and flyout stay as they are.
  function drawCardNoteCheck(row, uuid, field, box) {
    const c = html("input", "checkbox absolute top-px size-[11px] p-px rounded-sm not-checked:bg-[var(--node-bg)] [.pspec_&]:shadow-sm", row);
    c.type = "checkbox";
    c.checked = box.checked;
    c.style.left = box.dx + "px";
    c.addEventListener("click", (ev) => {
      ev.stopPropagation(); ev.preventDefault();
      toggleNoteCheck(uuid, field, box.line);
    });
    c.addEventListener("pointerdown", (ev) => ev.stopPropagation());
  }

  // Moves a node's drawn element(s) to (x, y): a CSS transform on an HTML
  // card, an SVG transform on anything in the drawing.
  function placeNode(n, x, y) {
    if (n.node instanceof HTMLElement) n.node.style.transform = `translate(${x}px,${y}px)`;
    else n.node.setAttribute("transform", `translate(${x},${y})`);
    if (n.hdrNode) n.hdrNode.setAttribute("transform", `translate(${x},${y})`);
  }

  let hideInactive = true;    // hides finished work; on by default
  let hideSnoozed = true;     // hides snoozed work; on by default
  let priorityView = true;    // crowded columns spill right by rank; on by default
  // The Prereqs view's item: { uuid } for a task, box or gate, or
  // { from, to } / { tag, to } for a link. Null while the whole board shows.
  let prereqFor = null;
  // The group Tunnel Vision narrows the board to; null while the whole board shows.
  let groupTunnelVisionFor = null;
  // Each task's column on the whole board, worked out on every build while group Tunnel Vision is open; null otherwise.
  let groupTunnelVisionColumns = null;
  let query = "";
  let hitList = [];
  let hitAt = -1;

  // One line of a task's description or notes as drawn on the board. It keeps
  // its own text so a search can mark the matching words in it and unmark
  // them again.
  function searchableText(element, text) {
    element.dataset.searchText = text;
    highlightSearchText(element);
  }

  // Marks each occurrence of the search in the line in the warning colour: a
  // <mark> on an HTML card, a marker-pen stroke behind the letters in the
  // drawing (SVG text has no background of its own).
  function highlightSearchText(element) {
    const text = element.dataset.searchText;
    const inDrawing = element instanceof SVGElement;
    element.textContent = "";
    const lower = query ? text.toLowerCase() : "";
    let at = 0;
    for (let i = query ? lower.indexOf(query) : -1; i !== -1; i = lower.indexOf(query, at)) {
      if (i > at) element.append(text.slice(at, i));
      const mark = inDrawing
        ? el("tspan", { class: "[stroke:var(--color-warning)] [stroke-width:5px] [stroke-linejoin:round] [paint-order:stroke]" }, element)
        : html("mark", "rounded-sm bg-warning text-warning-content", element);
      mark.textContent = text.slice(i, i + query.length);
      at = i + query.length;
    }
    if (at < text.length) element.append(text.slice(at));
  }

  // A search marks the matching words in the tasks it found; the selected
  // link is marked.
  function paint() {
    G.nodes.forEach((n) => {
      // The title layer is a separate element from n.node (see render) — its
      // words need marking in step.
      [n.node, n.hdrNode].forEach((holder) => {
        if (holder) holder.querySelectorAll("[data-search-text]").forEach(highlightSearchText);
      });
    });

    G.edges.forEach((e) => {
      e.g.classList.toggle("sel", !!selEdge && selEdge.from === e.from && selEdge.to === e.to);
    });
  }

  function runSearch(text, keepPosition) {
    query = (text || "").trim().toLowerCase();
    hitList = [];
    if (query && G) {
      G.nodes.forEach((n) => {
        const hay = (n.description + " " + n.notes + " " + n.details).toLowerCase();
        if (hay.indexOf(query) !== -1) hitList.push(n.uuid);
      });
      // left to right, then top to bottom, so stepping follows the flow
      hitList.sort((a, b) => {
        const p = G.byId.get(a), q = G.byId.get(b);
        return p.fx - q.fx || p.fy - q.fy;
      });
    }
    if (!keepPosition) hitAt = -1;

    const hits = $("hits");
    hits.textContent = query ? (hitList.length ? hitList.length + " found" : "none") : "";
    hits.classList.toggle("none", !!query && !hitList.length);
    $("search").classList.toggle("on", !!query);
    $("previousSearchHit").disabled = $("nextSearchHit").disabled = !hitList.length;
    paint();
  }

  function stepSearch(dir) {
    if (!hitList.length) return;
    hitAt = (hitAt + dir + hitList.length) % hitList.length;
    centreOn(G.byId.get(hitList[hitAt]));
    $("hits").textContent = (hitAt + 1) + " of " + hitList.length;
  }

  /* ---------- animating between layouts ---------- */

  let anim = null;

  // A rebuild can move every node on the board. Whatever you were working on
  // should stay under your eyes rather than sliding off somewhere you have to
  // go find it, so we note where it sits on screen now and pan the view after
  // the relayout to put it back in the same place. `preferred` is a uuid, or a
  // list of them to try in order — a ticked task first, then its box.
  function anchorNow(preferred) {
    if (!G || !G.nodes.length) return null;
    const r = svg.getBoundingClientRect();
    if (!r.width) return null;
    const mark = (n) => ({ uuid: n.uuid,
                           sx: n.x * tf.k + tf.x, sy: n.y * tf.k + tf.y });
    const picks = [];
    const wants = [].concat(preferred || []).map((id) => G.byId.get(id)).filter(Boolean);
    wants.forEach((n) => picks.push(mark(n)));
    // The task you were on may be about to vanish — completing it, say, hides
    // it, and so might its neighbours. These are the fallbacks, nearest the
    // middle of the view first.
    const cx = r.width / 2, cy = r.height / 2;
    G.nodes.map((n) => {
      const x = (n.x + n.w / 2) * tf.k + tf.x, y = (n.y + n.h / 2) * tf.k + tf.y;
      return { n: n, d: (x - cx) * (x - cx) + (y - cy) * (y - cy) };
    }).sort((a, b) => a.d - b.d).slice(0, 16).forEach((c) => {
      if (!wants.includes(c.n)) picks.push(mark(c.n));
    });
    return picks.length ? picks : null;
  }

  // The pan that holds the anchor rides along with the node animation. Anything
  // that moves the view on purpose — a centre-on, a fit, a zoom, your own drag —
  // calls it off rather than fighting it frame by frame.
  let viewTween = null;
  function stopViewTween() { viewTween = null; }

  // Fit Next Up stays on once clicked: every rebuild, window resize and
  // flyout toggle frames the band again until a pan, a zoom, another fit or
  // a centre-on turns it off.
  let viewMode = null;          // "nextUp" | null
  function setViewMode(mode) {
    viewMode = mode;
    const b = $("fitNextUp");
    b.classList.toggle("on", mode === "nextUp");
    b.setAttribute("aria-pressed", String(mode === "nextUp"));
  }

  // Pan so the anchor lands back where it was: the task you had open, or —
  // if the rebuild took it away — the nearest one to the middle of the view
  // that survived, so you keep looking at the same part of the board.
  function holdAnchor(picks) {
    if (!picks) return false;
    for (const a of picks) {
      const n = G.byId.get(a.uuid);
      if (!n) continue;
      tf.x = a.sx - n.fx * tf.k;
      tf.y = a.sy - n.fy * tf.k;
      return true;
    }
    return false;
  }

  function positionsNow() {
    const m = new Map();
    if (G) G.nodes.forEach((n) => m.set(n.uuid, { x: n.x, y: n.y }));
    return m;
  }

  function redrawEdges() {
    G.edges.forEach((e) => {
      const d = edgePath(G.byId.get(e.from), G.byId.get(e.to));
      e.node.setAttribute("d", d);
      e.hit.setAttribute("d", d);   // keep the click target under the drawn line
    });
  }

  // Nodes glide from where they were to where the new layout puts them, so a
  // structural edit reads as a rearrangement rather than a jump cut.
  // Anything present now but absent from the next graph is cloned into a ghost
  // layer so it can fade while everything else glides to its new place.
  function captureGhosts(next) {
    gGhosts.textContent = "";
    gTitleGhosts.textContent = "";
    cardGhosts.textContent = "";
    if (!G) return false;
    let any = false;
    G.nodes.forEach((n) => {
      if (!n.node || next.byId.has(n.uuid)) return;
      const c = n.node.cloneNode(true);
      c.removeAttribute("tabindex");
      (c instanceof HTMLElement ? cardGhosts : gGhosts).appendChild(c);
      if (n.hdrNode) gTitleGhosts.appendChild(n.hdrNode.cloneNode(true));
      any = true;
    });
    const kept = new Set(next.edges.map((e) => e.from + " " + e.to));
    G.edges.forEach((e) => {
      if (!e.g || kept.has(e.from + " " + e.to)) return;
      const c = e.g.cloneNode(true);
      gGhosts.appendChild(c);
      any = true;
    });
    if (!any) { gGhosts.textContent = ""; gTitleGhosts.textContent = ""; cardGhosts.textContent = ""; }
    return any;
  }

  function clearGhosts() {
    gGhosts.textContent = "";
    gGhosts.style.opacity = "";
    gTitleGhosts.textContent = "";
    gTitleGhosts.style.opacity = "";
    cardGhosts.textContent = "";
    cardGhosts.style.opacity = "";
  }

  function animateFrom(prev, shift) {
    // The pan that holds the anchor still has to run in step with the nodes'
    // glide, or the board would jump first and slide second.
    viewTween = shift || null;
    const settle = () => {
      if (!shift || viewTween !== shift) return;
      tf.x = shift.x1; tf.y = shift.y1;
      if (shift.k1 !== undefined) tf.k = shift.k1;
      applyTf();
      viewTween = null;
    };
    if (anim) {
      cancelAnimationFrame(anim);
      anim = null;
      G.nodes.forEach((n) => {
        if (n.node) n.node.style.opacity = "";
        if (n.hdrNode) n.hdrNode.style.opacity = "";
      });
    }
    const still = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (still || !prev || !prev.size) { clearGhosts(); settle(); return; }
    const hasGhosts = gGhosts.childNodes.length > 0 || cardGhosts.childNodes.length > 0;

    const moves = G.nodes.map((n) => {
      const p = prev.get(n.uuid);
      return { n: n, x0: p ? p.x : n.x, y0: p ? p.y : n.y, x1: n.x, y1: n.y, fresh: !p };
    });
    if (!moves.some((m) => m.fresh || m.x0 !== m.x1 || m.y0 !== m.y1) && !hasGhosts) { settle(); return; }

    const DUR = 480;
    const t0 = performance.now();
    moves.forEach((m) => {
      if (m.fresh) {
        m.n.node.style.opacity = "0";
        if (m.n.hdrNode) m.n.hdrNode.style.opacity = "0";
      }
    });

    function step(now) {
      const t = Math.min(1, (now - t0) / DUR);
      const e = t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;   // ease in-out cubic
      moves.forEach((m) => {
        m.n.x = m.x0 + (m.x1 - m.x0) * e;
        m.n.y = m.y0 + (m.y1 - m.y0) * e;
        placeNode(m.n, m.n.x, m.n.y);
        if (m.fresh) {
          m.n.node.style.opacity = String(e);
          if (m.n.hdrNode) m.n.hdrNode.style.opacity = String(e);
        }
      });
      if (viewTween === shift && shift) {
        tf.x = shift.x0 + (shift.x1 - shift.x0) * e;
        tf.y = shift.y0 + (shift.y1 - shift.y0) * e;
        if (shift.k1 !== undefined) tf.k = shift.k0 + (shift.k1 - shift.k0) * e;
        applyTf();
      }
      redrawEdges();
      // departing nodes fade out over the first half of the move
      if (hasGhosts) {
        const op = String(Math.max(0, 1 - t * 2));
        gGhosts.style.opacity = op;
        gTitleGhosts.style.opacity = op;
        cardGhosts.style.opacity = op;
      }
      if (t < 1) { anim = requestAnimationFrame(step); return; }
      anim = null;
      moves.forEach((m) => {
        m.n.x = m.x1;
        m.n.y = m.y1;
        placeNode(m.n, m.x1, m.y1);
        m.n.node.style.opacity = "";
        if (m.n.hdrNode) m.n.hdrNode.style.opacity = "";
      });
      settle();
      redrawEdges();
      clearGhosts();
    }
    anim = requestAnimationFrame(step);
  }

  /* ---------- undo ---------- */

  const history = [];

  function pushHistory() {
    try { history.push(serialize()); } catch (e) { return; }
    if (history.length > 40) history.shift();
  }

  function undo() {
    if (!history.length) { note("Nothing left to undo."); return; }
    build(history.pop(), { keepView: true, keepFilter: true, animate: true });
    setDirty(true);
    note("Undid the last change.");
  }

  /* ---------- deleting a task ---------- */

  let armedNode = null;   // uuid awaiting a confirming second click

  // The button's label is just "Delete", so what it does lives in its
  // tooltip and accessible name.
  function labelDeleteButton(text) {
    const b = $("delNode");
    b.title = text;
    b.setAttribute("aria-label", text);
  }

  function resetDeleteButton(n) {
    armedNode = null;
    const b = $("delNode");
    b.classList.remove("armed");
    if (n && n.template) {
      b.disabled = false;
      labelDeleteButton("Delete template — copies already injected stay on the board");
      return;
    }
    // Rejoining parents to children needs the links as drawn, so deleting is
    // only offered for a task that's actually on the canvas.
    const off = n && !onCanvas(n.uuid);
    b.disabled = G.nodes.length < 2 || off;
    labelDeleteButton(off ? "Show this task first — deleting rejoins the tasks either side of it"
                          : (b.disabled ? "A graph needs at least one task" : "Delete task"));
  }

  // Removing a task shouldn't sever the chain it sits in: every parent is
  // reconnected to every child, so the prerequisite order either side of it
  // survives. (A shortcut past a node can never create a cycle in a DAG.)
  function bridgesFor(n) {
    const out = [];
    n.in.forEach((p) => {
      n.out.forEach((c) => {
        if (p === c) return;
        if (G.byId.get(p).out.indexOf(c) !== -1) return;   // already linked
        out.push({ from: p, to: c });
      });
    });
    return out;
  }

  function plural(k, word) { return k + " " + word + (k === 1 ? "" : "s"); }

  // The first click always arms the button (it turns red); only a second
  // click on the same task deletes it.
  function deleteNodeClicked() {
    if (!selected) return;
    const t = G.allById.get(selected);
    const n = t && t.template ? t : G.byId.get(selected);
    if (!n || (!n.template && G.nodes.length < 2)) return;   // off-canvas: no drawn links to rejoin

    if (armedNode !== selected) {
      armedNode = selected;
      const links = n.template ? 0 : n.in.length + n.out.length;
      const what = n.template
        ? "Delete template — click again"
        : n.kids.length
        ? "Delete, freeing " + plural(n.kids.length, "nested task") + " — click again"
        : bridgesFor(n).length
        ? "Delete, rejoining " + plural(n.in.length, "parent") + " to "
          + plural(n.out.length, "child").replace("childs", "children") + " — click again"
        : links
        ? "Delete task and " + plural(links, "link") + " — click again"
        : "Delete task — click again";
      $("delNode").classList.add("armed");   // turns red until clicked again
      labelDeleteButton(what);
      note(what);
      return;
    }
    if (n.template) { deleteTemplate(n.uuid); return; }
    deleteNode(selected);
  }

  // Deletes a task straight away, rejoining its parents to its children and
  // freeing anything it held. The Task Card's Delete arms first; the card's red
  // × (section 6, "Card delete button") calls this directly.
  function deleteNode(uuid) {
    const n = G.byId.get(uuid);
    if (!n || G.nodes.length < 2) return;
    const links = n.in.length + n.out.length;
    const bridges = bridgesFor(n);
    const label = short(uuid);
    pushHistory();
    unrank(n);                                  // the chains of ranks through it hold
    const data = JSON.parse(serialize());
    data.nodes = data.nodes.filter((x) => x.uuid !== uuid);
    // whatever it held comes back out to the canvas rather than going with it
    data.nodes.forEach((x) => { if (x.group === uuid) delete x.group; });
    data.edges = data.edges.filter((e) => e.from !== uuid && e.to !== uuid);
    bridges.forEach((b) => data.edges.push({ from: b.from, to: b.to }));
    deselect();
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, animate: true }, "deleting a task")) return;
    setDirty(true);
    note("Deleted " + label
         + (n.kids.length ? ", freed " + plural(n.kids.length, "nested task") : "")
         + (links ? ", removed " + plural(links, "link") : "")
         + (bridges.length ? ", added " + plural(bridges.length, "link") + " to bridge the gap" : "")
         + " — Ctrl+Z to undo.");
  }

  /* ---------- duplicating a task ---------- */

  // A copy of a task, and of everything nested inside it. The copies take the
  // original's links so the duplicate sits in the same place in the flow, and
  // they are all marked temporary — a duplicate is this job's variation on the
  // checklist, so a reset for the next job clears it out again.
  //
  // `groups`, when given, is one or more box uuids: one full copy is made per
  // box, nested there instead of wherever the original sits. Left out (or
  // empty), a single copy is made in place, same as before groups existed.
  function duplicateNode(groups) {
    if (!selected) return;
    const src = nodeOf(selected);
    if (!src || src.synthetic) return;

    const data = JSON.parse(serialize());
    const row = data.nodes.find((x) => x.uuid === src.uuid);
    if (!row) return;

    const kids = data.nodes.filter((x) => x.group === src.uuid).map((x) => x.uuid);
    const targets = (groups && groups.length) ? groups : [undefined];

    const madeAll = [];
    const linksAll = [];
    let firstId = null;

    targets.forEach((targetGroup) => {
      const group = [src.uuid].concat(kids);
      const fresh = new Map();
      group.forEach((id) => fresh.set(id, newUuid()));

      group.forEach((id) => {
        const from = data.nodes.find((x) => x.uuid === id);
        const c = Object.assign({}, from);
        c.uuid = fresh.get(id);
        stampMode(c);
        delete c.done;                                 // a fresh copy is work still to do
        delete c.outrankedBy;                          // a copy starts unranked
        delete c.rank;
        delete c.snoozeUntil;                          // and awake
        if (id === src.uuid && targetGroup !== undefined) c.group = targetGroup;
        else if (c.group) c.group = fresh.get(c.group) || c.group;
        if (id === src.uuid) c.description = (from.description || "") + " (copy)";
        madeAll.push(c);
      });

      // links either end of the group come along; links inside it point at the copies
      const inGroup = new Set(group);
      data.edges.forEach((e) => {
        const f = inGroup.has(e.from), t = inGroup.has(e.to);
        if (!f && !t) return;
        const c = Object.assign({}, e);
        if (f) c.from = fresh.get(e.from);
        if (t) c.to = fresh.get(e.to);
        linksAll.push(c);
      });

      if (firstId === null) firstId = fresh.get(src.uuid);
    });

    const label = short(src.uuid);      // before the rebuild moves the selection
    pushHistory();
    data.nodes = data.nodes.concat(madeAll);
    data.edges = data.edges.concat(linksAll);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: firstId, animate: true },
                   "duplicating a task")) return;
    setDirty(true);
    if (G.byId.has(firstId)) centreOn(G.byId.get(firstId));

    if (targets.length > 1) {
      note("Copied " + label + " into " + plural(targets.length, "group") + " — marked temporary.");
    } else if (targets[0] !== undefined) {
      note("Copied " + label + " into " + short(targets[0]) + " — marked temporary.");
    } else {
      note("Copied " + label
           + (kids.length ? " with " + plural(kids.length, "nested task") : "")
           + (linksAll.length ? " and " + plural(linksAll.length, "link") : "")
           + " — marked temporary.");
    }
  }

  /* ---------- selecting and deleting a link ---------- */

  let selEdge = null;

  function selectEdge(e) {
    if (selected) deselect();
    selEdge = { from: e.from, to: e.to, tagLink: !!e.tagSrc, tag: e.tagSrc ? e.tagSrc.fromTag : undefined };
    $("edgeFrom").textContent = G.byId.get(e.from).description;
    $("edgeTo").textContent = G.byId.get(e.to).description;

    const kind = $("edgeKind");
    kind.textContent = "";
    if (e.tagSrc) {
      $("delEdge").disabled = true;
      $("edgeNote").textContent = "Stands for the tag-link “" + e.tagSrc.fromTag
        + "” — every task carrying that tag feeds " + short(e.to) + ". Edit the tag on "
        + short(e.from) + ", or remove the tag prerequisite from " + short(e.to) + "'s In list.";
    } else {
      $("delEdge").disabled = false;
      $("edgeNote").textContent = "";
      const seg = document.createElement("span");
      seg.className = "join";
      [["permanent", false], ["temporary", true]].forEach(([label, isTemp]) => {
        const b = document.createElement("button");
        b.type = "button";
        b.className = "btn btn-xs join-item";
        b.dataset.temp = String(isTemp);
        b.textContent = label;
        b.setAttribute("aria-pressed", String(!!e.temp === isTemp));
        b.title = isTemp ? "A stand-in link, drawn dotted" : "A real prerequisite";
        b.addEventListener("click", () => setEdgeTemp(e.from, e.to, isTemp));
        seg.appendChild(b);
      });
      kind.appendChild(seg);
    }
    const why = edgeRankBlock(e);
    $("rankEdge").disabled = !!why;
    $("rankEdge").title = why || "Remove this link and rank " + short(e.from)
      + " directly above " + short(e.to);
    $("edgeCard").classList.add("show");
    refreshPrereqs();
    paint();
  }

  function setEdgeTemp(from, to, value) {
    const e = G.allEdges.filter((x) => x.from === from && x.to === to)[0];
    if (!e || e.temp === value) return;
    pushHistory();
    e.temp = value;
    safeBuild(serialize(), { keepView: true, keepFilter: true }, "changing a link");
    setDirty(true);
    const again = G.edges.filter((x) => x.from === from && x.to === to)[0];
    if (again) selectEdge(again);
    note(value ? "Link marked temporary." : "Link marked permanent.");
  }

  function clearEdge() {
    selEdge = null;
    $("edgeCard").classList.remove("show");
    if (G) { paint(); refreshPrereqs(); }
  }

  function removeEdge(from, to, keepSelected) {
    const gone = short(from) + " → " + short(to);
    pushHistory();
    const data = JSON.parse(serialize());
    data.edges = data.edges.filter((x) => !(x.from === from && x.to === to));
    safeBuild(JSON.stringify(data, null, 2),
              { keepView: true, keepFilter: true, animate: true, select: keepSelected || null },
              "deleting a link");
    setDirty(true);
    note("Deleted " + gone + " — Ctrl+Z to undo.");
  }

  // Why a link can't become a rank, or "" when it can.
  function edgeRankBlock(e) {
    if (e.tagSrc) return "A tag-link can't become a rank";
    const hi = nodeOf(e.from), lo = nodeOf(e.to);
    if (!hi || !lo || hi.gate || lo.gate || hi.synthetic || lo.synthetic)
      return "Only a link between two tasks can become a rank — gates are never ranked";
    if (closesRankLoop(hi, lo))
      return short(e.to) + " is already ranked above " + short(e.from) + " through a chain";
    return "";
  }

  // Swaps the selected link for a rank: its from-task directly above its
  // to-task. A pair standing the other way round flips. One Ctrl+Z step.
  function rankEdge() {
    if (!selEdge || selEdge.tagLink) return;
    const e = G.allEdges.filter((x) => x.from === selEdge.from && x.to === selEdge.to)[0];
    if (!e || edgeRankBlock(e)) return;
    const hi = nodeOf(e.from), lo = nodeOf(e.to);
    selEdge = null;
    $("edgeCard").classList.remove("show");
    pushHistory();
    G.allEdges.splice(G.allEdges.indexOf(e), 1);
    const flip = hi.above.indexOf(lo.uuid);
    if (flip !== -1) hi.above.splice(flip, 1);
    if (lo.above.indexOf(hi.uuid) === -1) lo.above.push(hi.uuid);
    safeBuild(serialize(), { keepView: true, keepFilter: true, animate: true },
              "turning a link into a rank");
    setDirty(true);
    note("Ranked " + short(hi.uuid) + " above " + short(lo.uuid) + " — Ctrl+Z to undo.");
  }

  function deleteEdge() {
    if (!selEdge || selEdge.tagLink) return;
    const from = selEdge.from, to = selEdge.to;
    selEdge = null;
    $("edgeCard").classList.remove("show");
    removeEdge(from, to);
  }

  /* ---------- completing tasks ---------- */

  function setDone(uuid, value, stay) {
    const n = nodeOf(uuid);
    if (!n || n.doneSelf === value) return;
    pushHistory();
    n.doneSelf = value;
    n.done = value;
    if (value) n.snoozeUntil = null;
    // Ticking a node on the canvas lets it go; doing it from the details box
    // keeps the box open on that task, off-canvas or not.
    const keep = (hideInactive && value && !stay) ? null : uuid;
    // Hold the ticked task where it sits on screen; if ticking it hides it,
    // hold its box instead, so the box stays put while the board rearranges.
    safeBuild(serialize(),
      { keepView: true, keepFilter: true, select: keep, animate: true,
        hold: [uuid, n.group] },
      value ? "completing a task" : "reopening a task");
    setDirty(true);
  }

  // Reactivate: reopen the seeds and everything downstream of them. Links
  // into a box feed every task inside it, so a reached box brings its
  // members along; a reached member reopens its box and carries on through
  // the box's own links out. Gates are walked through, never ticked.
  // `seeds` is a task uuid, or { tag } for every task carrying that tag.
  function reactivate(seeds, label) {
    const data = JSON.parse(serialize());
    const byId = new Map();
    data.nodes.forEach((x) => { if (!x.template) byId.set(x.uuid, x); });
    const kidsOf = new Map();
    data.nodes.forEach((x) => {
      if (x.template || !x.group) return;
      if (!kidsOf.has(x.group)) kidsOf.set(x.group, []);
      kidsOf.get(x.group).push(x.uuid);
    });
    const succ = (x) => {
      const out = [];
      data.edges.forEach((e) => {
        if (e.from === x.uuid || (e.fromTag !== undefined && (x.tags || []).includes(e.fromTag))) out.push(e.to);
      });
      return out;
    };

    const start = seeds.tag !== undefined
      ? data.nodes.filter((x) => !x.template && (x.tags || []).includes(seeds.tag)).map((x) => x.uuid)
      : [seeds];
    const seen = new Set(), passed = new Set();
    let reopened = 0;
    const open = (x) => { if (x.done) { delete x.done; reopened++; } };
    // `whole` walks a node with its members; a member's box is only passed through
    const queue = start.map((id) => [id, true]);
    while (queue.length) {
      const [id, whole] = queue.shift();
      const x = byId.get(id);
      if (!x) continue;
      if (whole) {
        if (seen.has(id)) continue;
        seen.add(id);
        (kidsOf.get(id) || []).forEach((k) => queue.push([k, true]));
      } else {
        if (seen.has(id) || passed.has(id)) continue;
        passed.add(id);
      }
      open(x);
      succ(x).forEach((t) => queue.push([t, true]));
      if (x.group) queue.push([x.group, false]);
    }

    if (!reopened) { note("Nothing after " + label + " is complete — nothing to reactivate."); return; }
    pushHistory();
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: selected, animate: true },
                   "reactivating")) return;
    setDirty(true);
    note("Reactivated " + label + " — reopened " + plural(reopened, "task") + ". Ctrl+Z to undo.");
  }

  // A checklist item's box on a card, its baseline at y. Clicking it only
  // flips the item — the task's selection and flyout stay as they are.
  function drawNoteCheck(parent, uuid, field, box, x, y) {
    const g = el("g", {
      class: "ncheck" + (box.checked ? " on" : ""),
      transform: `translate(${x},${y - 9})`,
      tabindex: "0",
      role: "checkbox",
      "aria-checked": String(box.checked),
      "aria-label": "Checklist item"
    }, parent);
    el("rect", { class: "ncheckbox", x: 0, y: 0, width: 10, height: 10, rx: 2 }, g);
    el("path", { class: "ncheckmark", d: "M 2.2 5.2 L 4.3 7.4 L 7.9 2.8" }, g);
    const flip = (ev) => {
      ev.stopPropagation(); ev.preventDefault();
      toggleNoteCheck(uuid, field, box.line);
    };
    g.addEventListener("click", flip);
    g.addEventListener("pointerdown", (ev) => ev.stopPropagation());
    g.addEventListener("dblclick", (ev) => ev.stopPropagation());
    g.addEventListener("keydown", (ev) => {
      if (ev.key === "Enter" || ev.key === " ") flip(ev);
    });
  }

  // Rewrites the item's marker in the note's text: "[ ]" <-> "[x]".
  function toggleNoteCheck(uuid, field, line) {
    const n = nodeOf(uuid);
    if (!n || typeof n[field] !== "string") return;
    const src = n[field].split("\n");
    const m = CHECK_RE.exec((src[line] || "").replace(/\t/g, "    "));
    if (!m) return;
    src[line] = src[line].replace(/^(\s*- \[)[ xX]\]/, "$1" + (m[2] === " " ? "x" : " ") + "]");
    const next = src.join("\n");
    pushHistory();
    n[field] = next;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: selected },
      "ticking a checklist item");
    setDirty(true);
    // The flyout's note box, if it's showing this task, picks up the change.
    if (field === "notes" && notesFor === uuid) { $("insNotes").value = next; sizeNotes(); }
    if (field === "details" && detailsFor === uuid) { $("insDetails").value = next; sizeDetails(); }
  }

  function refreshFilter() {
    const b = $("hideFilter");
    const n = G ? G.inactiveCount : 0;
    b.hidden = n === 0;
    b.querySelector("span").textContent = hideInactive ? "Completed tasks hidden" : "Completed tasks shown";
    b.classList.toggle("on", !hideInactive);
    b.setAttribute("aria-pressed", String(!hideInactive));
  }

  function toggleFilter() {
    hideInactive = !hideInactive;
    safeBuild(serialize(), { keepView: true, keepFilter: true, animate: true },
              "filtering finished and out-of-scope tasks");
    if (G && G.filterOverridden) {
      note("Everything is complete or out of scope — showing all of it.");
    }
  }

  function refreshSnoozeFilter() {
    const b = $("snoozeFilter");
    b.hidden = !(G && G.snoozedCount);
    b.textContent = hideSnoozed ? "Snoozed tasks hidden" : "Snoozed tasks shown";
    b.classList.toggle("on", !hideSnoozed);
    b.setAttribute("aria-pressed", String(!hideSnoozed));
  }

  function toggleSnoozeFilter() {
    hideSnoozed = !hideSnoozed;
    safeBuild(serialize(), { keepView: true, keepFilter: true, animate: true }, "filtering snoozed tasks");
  }

  /* ---------- snoozing ---------- */

  // Snoozed for `days` (null wakes it): it shows up again at that many
  // midnights from now.
  function setSnooze(uuid, days) {
    const n = nodeOf(uuid);
    if (!n || n.gate || n.template || n.synthetic) return;
    const until = days === null ? null : daysFromToday(days);
    if (n.snoozeUntil === until) return;
    pushHistory();
    n.snoozeUntil = until;
    // Snoozed out of sight, it lets the flyout go with it.
    const keep = until && hideSnoozed ? null : uuid;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: keep, animate: true,
                             hold: [uuid, n.groupSelf] },
              until ? "snoozing a task" : "waking a task");
    setDirty(true);
    note(until ? "Snoozed " + short(uuid) + " until " + showDay(until) + " — Ctrl+Z to undo."
               : "Woke " + short(uuid) + ".");
  }

  function drawSnooze(n) {
    const b = $("taskCardSnooze");
    b.hidden = n.gate || !!n.template || !!n.synthetic;
    const on = !!n.snoozeUntil;
    b.setAttribute("aria-pressed", String(on));
    b.querySelectorAll("[data-on]").forEach((s) => {
      s.classList.toggle("on", s.dataset.on === String(on));
    });
    b.title = on ? "Snoozed until " + showDay(n.snoozeUntil) + " — click to change"
                 : "Set this aside for a number of days";
    $("snoozeAsleep").hidden = !on;
    $("snoozeUntil").textContent = on ? "Snoozed until " + showDay(n.snoozeUntil) : "";
    setSnoozeDays(1);
    setSnoozeRow(false);
  }

  // The Task Card's buttons give way to the snooze row, and come back.
  function setSnoozeRow(open) {
    $("taskCardSnoozeRow").hidden = !open;
    $("taskCardMainRow").hidden = !!open;
    $("taskCardSnooze").setAttribute("aria-expanded", String(!!open));
  }

  function setSnoozeDays(days) {
    $("snoozeDays").value = String(days);
    $("snoozeDaysUnit").textContent = days === 1 ? "day" : "days";
  }

  // The typed count, or null when it isn't a whole number of days.
  function snoozeDays() {
    const raw = $("snoozeDays").value.trim();
    const days = Number(raw);
    return /^\d+$/.test(raw) && days >= 1 ? days : null;
  }

  function snoozeGo() {
    const days = snoozeDays();
    if (!selected || days === null) { setSnoozeDays(1); return; }
    setSnoozeRow(false);
    setSnooze(selected, days);
  }

  function closeSnoozeRow() {
    setSnoozeRow(false);
    $("taskCardSnooze").focus();
  }

  $("taskCardSnooze").addEventListener("click", (e) => {
    e.stopPropagation();
    setMoreMenu(false);
    setSnoozeRow(true);
    $("snoozeDays").focus();
    $("snoozeDays").select();
  });
  $("taskCardSnoozeRow").addEventListener("click", (e) => e.stopPropagation());
  $("snoozeBack").addEventListener("click", closeSnoozeRow);
  $("snoozeFewer").addEventListener("click", () => setSnoozeDays(Math.max(1, (snoozeDays() || 1) - 1)));
  $("snoozeMore").addEventListener("click", () => setSnoozeDays((snoozeDays() || 0) + 1));
  $("snoozeDays").addEventListener("input", () => {
    $("snoozeDaysUnit").textContent = snoozeDays() === 1 ? "day" : "days";
  });
  $("snoozeGo").addEventListener("click", snoozeGo);
  $("snoozeDays").addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); snoozeGo(); }
    else if (e.key === "ArrowUp") { e.preventDefault(); $("snoozeMore").click(); }
    else if (e.key === "ArrowDown") { e.preventDefault(); $("snoozeFewer").click(); }
    else if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); closeSnoozeRow(); }
  });
  $("snoozeWake").addEventListener("click", () => {
    setSnoozeRow(false);
    if (selected) setSnooze(selected, null);
  });
  document.addEventListener("click", () => setSnoozeRow(false));

  // Midnight wakes whatever was due: checked often enough to catch it
  // shortly after, and after the computer sleeps through it too.
  let wakeDay = dayKey(new Date());
  setInterval(() => {
    const now = dayKey(new Date());
    if (now === wakeDay) return;
    wakeDay = now;
    if (!G) return;
    const due = G.allNodes.filter((n) => n.snoozeUntil && n.snoozeUntil <= now).length;
    if (!due) return;
    if (safeBuild(serialize(), { keepView: true, keepFilter: true, select: selected, animate: true },
                  "waking snoozed tasks")) {
      toast(plural(due, "snoozed task") + " woke up.");
    }
  }, 30000);

  /* ---------- the Prereqs view ---------- */

  // What the selection would build a chain for, or null when nothing on the
  // board is selected.
  function prereqPick() {
    if (selEdge) {
      return selEdge.tag !== undefined ? { tag: selEdge.tag, to: selEdge.to }
                                       : { from: selEdge.from, to: selEdge.to };
    }
    if (selected && G.allNodes.some((n) => n.uuid === selected && !n.synthetic)) return { uuid: selected };
    return null;
  }

  function samePrereq(a, b) { return !!a && !!b && JSON.stringify(a) === JSON.stringify(b); }

  // The Prereqs buttons live on the Task Card and the link card, so each acts
  // on its own selection: lit while the view is built for it.
  function refreshPrereqs() {
    boardClasses.toggle("prereqsView", !!prereqFor);   // darkens the board and shows its ×
    const pick = G ? prereqPick() : null;
    const mine = samePrereq(pick, prereqFor);
    ["taskCardPrereqs", "edgeCardPrereqs"].forEach((id) => {
      const b = $(id);
      b.classList.toggle("on", mine);
      b.setAttribute("aria-pressed", String(mine));
      b.title = mine ? "Show the whole board again" : "Show only this and everything it waits on";
    });
    const n = selected && G ? G.allById.get(selected) : null;
    $("taskCardPrereqs").hidden = !pick || !!selEdge || !n || !!n.template || !!n.synthetic;
  }

  // From a card: show the selection's chain, or the whole board again when
  // the chain on show is already the selection's.
  function togglePrereqs() {
    const pick = prereqPick();
    setPrereqs(samePrereq(pick, prereqFor) ? null : pick);
  }

  function setPrereqs(next) {
    const keep = selected, keepEdge = selEdge;
    if (!prereqFor && !next) return;
    prereqFor = next;
    if (next) groupTunnelVisionFor = null;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: keep, animate: true },
              "showing prerequisites");
    if (keepEdge) {
      const again = G.edges.find((x) => x.from === keepEdge.from && x.to === keepEdge.to);
      if (again) selectEdge(again);
    }
    fit();
  }

  /* ---------- adding a task ---------- */

  function newUuid() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    const b = new Uint8Array(16);
    if (window.crypto && crypto.getRandomValues) crypto.getRandomValues(b);
    else for (let i = 0; i < 16; i++) b[i] = Math.floor(Math.random() * 256);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    const h = [].map.call(b, (x) => x.toString(16).padStart(2, "0")).join("");
    return h.slice(0, 8) + "-" + h.slice(8, 12) + "-" + h.slice(12, 16) + "-"
         + h.slice(16, 20) + "-" + h.slice(20);
  }

  function centreOn(n) {
    const r = svg.getBoundingClientRect();
    if (!r.width || !n) return;
    stopViewTween();
    setViewMode(null);
    if (tf.k < 0.6) tf.k = 0.75;
    tf.x = r.width / 2 - (n.fx + n.w / 2) * tf.k;
    tf.y = r.height / 2 - (n.fy + n.h / 2) * tf.k;
    applyTf();
  }

  /* ---------- temporary and permanent mode ---------- */

  // Temporary mode is the default: anything made belongs to this job alone.
  // Permanent mode, opted into from the nav, makes checklist-wide tasks and
  // links instead. A view state, never an edit — every load starts temporary.
  let permanentMode = false;

  function setPermanentMode(on) {
    permanentMode = !!on;
    document.body.classList.toggle("permanentMode", permanentMode);
    $("permanentModeToggle").setAttribute("aria-pressed", String(permanentMode));
    $("ghost").classList.toggle("temp", !permanentMode);
    note(permanentMode
      ? "Permanent mode — new tasks and links join the checklist for every bid."
      : "Temporary mode — new tasks and links belong to this job only.");
  }

  // Marks a freshly made task by the edit mode.
  function stampMode(fresh) {
    if (permanentMode) delete fresh.projectSpecific;
    else fresh.projectSpecific = true;
    return fresh;
  }

  function addNode() {
    if (linking) cancelLink();
    pushHistory();
    const id = newUuid();
    const fresh = stampMode({ uuid: id, description: "New task" });
    const data = JSON.parse(serialize());
    data.nodes.push(fresh);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id, animate: true },
                   "adding a task")) return;
    setDirty(true);
    centreOn(G.byId.get(id));
    const box = $("insTitle");
    // preventScroll: focusing mid-flyout-transition would otherwise make the
    // browser scroll the panel edge into view and drag a just-closed flyout
    // back into a partial view along with it.
    box.focus({ preventScroll: true });
    box.select();
    note("Task added — type its name, Enter to save. Use the + handles to link it.");
  }

  // Same as addNode(), but parked straight into a temporary group instead of
  // landing standalone — the box's own + control, not the nav's.
  function addTaskToTempGroup(name) {
    if (linking) cancelLink();
    pushHistory();
    const id = newUuid();
    const fresh = { uuid: id, description: "New task", tempGroup: name, projectSpecific: true };
    const data = JSON.parse(serialize());
    data.nodes.push(fresh);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id, animate: true },
                   "adding a task")) return;
    setDirty(true);
    centreOn(G.byId.get(id));
    const box = $("insTitle");
    box.focus({ preventScroll: true });
    box.select();
    note("Task added to “" + name + "” — type its name, Enter to save.");
  }

  /* ---------- template tasks ---------- */

  // A template never touches the board: it has no links and holds nothing, so
  // adding or removing one is just a row in the file.
  function addTemplate() {
    if (linking) cancelLink();
    pushHistory();
    const id = newUuid();
    const data = JSON.parse(serialize());
    data.nodes.push({ uuid: id, description: "New template", template: true });
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id },
                   "adding a template")) return;
    setDirty(true);
    const box = $("insTitle");
    box.focus({ preventScroll: true });
    box.select();
    note("Template added — type its name, Enter to save.");
  }

  // The reverse of an inject: a board task's reusable parts, kept as a new template.
  function makeTemplateFrom(uuid) {
    const src = nodeOf(uuid);
    if (!src || src.synthetic || src.template || src.gate || src.kids.length) return;
    if (linking) cancelLink();
    const id = newUuid();
    const t = { uuid: id, description: src.description, template: true };
    if (src.tags.length) t.tags = src.tags.slice();
    if (src.details) t.details = src.details;
    if (src.span > 1) t.width = src.span;
    pushHistory();
    const data = JSON.parse(serialize());
    data.nodes.push(t);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id },
                   "making a template")) return;
    setDirty(true);
    setTemplatesCard(true);
    note("Template made from " + short(uuid) + " — Ctrl+Z to undo.");
  }

  function deleteTemplate(uuid) {
    const label = short(uuid);
    pushHistory();
    const data = JSON.parse(serialize());
    data.nodes = data.nodes.filter((x) => x.uuid !== uuid);
    deselect();
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true }, "deleting a template")) return;
    setDirty(true);
    note("Deleted template " + label + " — Ctrl+Z to undo.");
  }

  // A copy of the template on the board: an ordinary temporary task from
  // here on, free to be linked, nested or parked like any other.
  function injectTemplate(uuid) {
    const src = G.allById.get(uuid);
    if (!src || !src.template) return;
    if (linking) cancelLink();
    const data = JSON.parse(serialize());
    const row = data.nodes.find((x) => x.uuid === uuid);
    if (!row) return;
    const id = newUuid();
    const c = stampMode(Object.assign({}, row, { uuid: id }));
    delete c.template;
    delete c.notes;
    delete c.pinned;
    pushHistory();
    data.nodes.push(c);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id, animate: true },
                   "injecting a template")) return;
    setDirty(true);
    if (G.byId.has(id)) centreOn(G.byId.get(id));
    note("Injected " + short(id) + " — marked temporary. Use the + handles to link it.");
  }

  function buildTmplList() {
    const list = $("tmplList");
    const empty = $("tmplEmpty");
    list.textContent = "";
    empty.hidden = G.templates.length > 0;
    if (!G.templates.length) {
      empty.textContent = "No templates yet. Use + to add one.";
      return;
    }
    G.templates.forEach((t) => {
      const li = document.createElement("li");
      li.dataset.uuid = t.uuid;
      li.className = "flex items-center gap-2.5 px-2.5 py-1.5 rounded-field [&+&]:border-t [&+&]:border-white/25 [&.sel]:bg-white/20";
      li.classList.toggle("sel", selected === t.uuid);
      const desc = document.createElement("span");
      desc.className = "flex-1 cursor-pointer leading-snug hover:underline [.sel>&]:font-semibold";
      desc.textContent = t.description || t.uuid;
      desc.title = "Open this template";
      desc.addEventListener("click", () => select(t.uuid));
      const buttonClass = "btn btn-xs btn-info [--btn-color:color-mix(in_oklch,var(--color-info),white_25%)] border-0 text-white shadow-md"
        + " transition duration-150 ease-out hover:scale-105 hover:shadow-lg hover:brightness-110 active:scale-100";
      // Opens the template with its description ready to type over, the
      // way + leaves a new one.
      const edit = document.createElement("button");
      edit.type = "button";
      edit.className = buttonClass + " btn-circle";
      edit.innerHTML = '<svg width="12" height="12" viewBox="0 0 20 20" aria-hidden="true"><path d="M13.5 3.5 L16.5 6.5 L7 16 L3.5 16.5 L4 13 Z M11.5 5.5 L14.5 8.5" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/></svg>';
      edit.title = "Edit — open this template with its description ready to type over";
      edit.setAttribute("aria-label", "Edit this template");
      edit.addEventListener("click", () => {
        openDetails(t.uuid);
        const box = $("insTitle");
        box.focus({ preventScroll: true });
        box.select();
      });
      const inj = document.createElement("button");
      inj.type = "button";
      inj.className = buttonClass + " btn-circle";
      inj.innerHTML = '<svg width="12" height="12" viewBox="0 0 20 20" aria-hidden="true"><path d="M10 3 V17 M3 10 H17" stroke="currentColor" stroke-width="2.5" stroke-linecap="round"/></svg>';
      inj.title = "Inject — put a temporary copy of this task on the board";
      inj.setAttribute("aria-label", "Inject a copy of this template");
      inj.addEventListener("click", () => injectTemplate(t.uuid));
      li.appendChild(desc);
      li.appendChild(edit);
      li.appendChild(inj);
      list.appendChild(li);
    });
  }

  function markTmplSel() {
    $("tmplList").querySelectorAll("li").forEach((li) => {
      li.classList.toggle("sel", li.dataset.uuid === selected);
    });
  }

  /* ---------- linking ---------- */

  let linking = null;   // { uuid, side: "in" | "out" }

  // Returns null when the link is allowed, or the reason it isn't.
  function linkProblem(other) {
    if (!linking) return "not linking";
    const anchor = linking.uuid;
    if (other === anchor) return "a task can't depend on itself.";
    const from = linking.side === "in" ? other : anchor;
    const to   = linking.side === "in" ? anchor : other;
    if (!G.allById.has(other)) return "that task isn't here any more.";
    const a = G.allById.get(from), z = G.allById.get(to);
    if (a.groupSelf === to || z.groupSelf === from) {
      return "a box and the task inside it don't need a link between them.";
    }
    if (G.allEdges.some((e) => e.from === from && e.to === to)) return "that link already exists.";
    if (docChain(from, "in").has(to)) {
      return "that would make a loop: " + short(to) + " already comes before " + short(from) + ".";
    }
    return null;
  }

  // The node as drawn, or — for work the filter has taken off the canvas — the
  // one in the document. The notes panel is a way into finished tasks, so every
  // inspector action has to reach them.
  function nodeOf(uuid) { return G.byId.get(uuid) || G.allById.get(uuid); }
  function onCanvas(uuid) { return G.byId.has(uuid); }

  function short(uuid) {
    const n = nodeOf(uuid);
    const d = n ? n.description : uuid;
    return '"' + (d.length > 34 ? d.slice(0, 33) + "…" : d) + '"';
  }

  function linkPrompt(extra) {
    const n = G.byId.get(linking.uuid);
    const verb = linking.side === "in"
      ? "Pick or name the task that comes <b>before</b> "
      : "Pick or name the task that comes <b>after</b> ";
    $("linkMsg").innerHTML = verb + esc(n.description)
      + (extra ? ' <span class="why">— ' + esc(extra) + "</span>" : "");
  }

  function beginLink(uuid, side) {
    if (selected) deselect();
    if (duping) cancelDupe();
    linking = { uuid: uuid, side: side };
    boardClasses.add("linking");
    $("linkbar").classList.add("show");
    const n = G.byId.get(uuid);
    n.node.classList.add("armed");
    [...n.node.querySelectorAll(".port")].forEach((p) => {
      p.classList.toggle("armed", p.classList.contains(side));
    });
    linkPrompt("");
    paint();
    $("ghost").classList.toggle("temp", !permanentMode);
    const box = $("linkNew");
    box.placeholder = side === "in"
      ? "Search for a task or tag that comes before, or name a new task"
      : "Search for the task that comes after, or name a new one";
    box.value = "";
    clearNestHits();
    box.focus();
  }

  function previewTarget(uuid) {
    if (!linking) return;
    G.nodes.forEach((n) => n.node.classList.remove("target", "blocked"));
    if (!uuid || uuid === linking.uuid) { linkPrompt(""); return; }
    const why = linkProblem(uuid);
    const on = G.byId.get(uuid);          // a search hit may be off the canvas
    if (on) on.node.classList.add(why ? "blocked" : "target");
    linkPrompt(why || "");
  }

  function cancelLink() {
    if (!linking) return;
    const n = G.byId.get(linking.uuid);
    linking = null;
    boardClasses.remove("linking");
    $("linkbar").classList.remove("show");
    $("ghost").removeAttribute("d");
    if (n && n.node) n.node.classList.remove("armed");
    G.nodes.forEach((x) => x.node.classList.remove("target", "blocked", "armed"));
    [...document.querySelectorAll(".port.armed")].forEach((p) => p.classList.remove("armed"));
    clearNestHits();
  }

  // Create a task from the port you are dragging out of, so a new step can be
  // added without breaking the flow to make the node first and link it after.
  function createLinked() {
    if (!linking) return;
    const text = $("linkNew").value.replace(/\s+/g, " ").trim();
    if (!text) return;
    const anchor = linking.uuid;
    const side = linking.side;
    const from = G.byId.get(anchor);
    cancelLink();

    pushHistory();
    const id = newUuid();
    const fresh = stampMode({ uuid: id, description: text });
    if (from.groupSelf) fresh.group = from.groupSelf;
    if (from.tgroup) fresh.tempGroup = from.tgroup;

    const data = JSON.parse(serialize());
    data.nodes.push(fresh);
    const edge = side === "in" ? { from: id, to: anchor } : { from: anchor, to: id };
    if (!permanentMode) edge.temp = true;
    data.edges.push(edge);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id, animate: true },
                   "creating a linked task")) return;
    setDirty(true);
    centreOn(G.byId.get(id));
    note("Added " + short(id) + (side === "in" ? " before " : " after ") + short(anchor)
         + (permanentMode ? " (permanent link)." : "."));
  }

  function completeLink(other) {
    const why = linkProblem(other);
    if (why) { linkPrompt(why); return; }
    const anchor = linking.uuid;
    const from = linking.side === "in" ? other : anchor;
    const to   = linking.side === "in" ? anchor : other;
    cancelLink();
    pushHistory();
    const data = JSON.parse(serialize());
    const edge = { from: from, to: to };
    if (!permanentMode) edge.temp = true;
    data.edges.push(edge);
    build(JSON.stringify(data, null, 2), { keepView: true, keepFilter: true, select: anchor, animate: true });
    setDirty(true);
    note("Linked " + short(from) + " → " + short(to) + (permanentMode ? " (permanent)." : "."));
  }

  // rubber band from the port to the cursor
  const onLinkMove = (e) => {
    if (!linking) return;
    const n = G.byId.get(linking.uuid);
    const r = svg.getBoundingClientRect();
    const gx = (e.clientX - r.left - tf.x) / tf.k;
    const gy = (e.clientY - r.top - tf.y) / tf.k;
    const ax = linking.side === "in" ? n.x : n.x + n.w;
    const ay = n.y + n.h / 2;
    const bend = Math.max(30, Math.abs(gx - ax) * 0.4) * (linking.side === "in" ? -1 : 1);
    $("ghost").setAttribute("d",
      `M ${ax} ${ay} C ${ax + bend} ${ay}, ${gx - bend} ${gy}, ${gx} ${gy}`);
  };
  // The card layer sits over the drawing, so it hears the pointer over a card.
  svg.addEventListener("pointermove", onLinkMove);
  cardLayer.addEventListener("pointermove", onLinkMove);

  /* ---------- editing ---------- */

  let editing = null;      // uuid whose description is in the inspector
  let dirty = false;       // the bid file's part of the board isn't written yet
  let fileHandle = null;   // the bid file
  const CAN_SAVE_FILES = typeof window.showSaveFilePicker === "function";

  /* --- the checklist file and the bid file ----------------------------- */

  // The board is one document drawn from two files: the checklist file holds
  // the permanent checklist, the bid file holds one job's progress and its
  // temporary tasks and links. They're joined on reading and split on saving;
  // everything in between works on the joined document.
  let checklistHandle = null;    // the checklist file
  let checklistWritten = null;   // its text as last read or written
  let bidWritten = null;         // the bid file's text as last read or written
  let checklistExtras = {};      // the checklist file's unknown top-level keys
  let bidOrphans = 0;            // bid-file entries naming no checklist task, dropped on reading

  // A from-scratch bid file stands alone: it holds the whole board, and the
  // checklist file plays no part while it is linked.
  let fromScratch = false;
  const FROM_SCRATCH_KEY = "fromScratch";
  const FROM_SCRATCH_EMPTY = JSON.stringify({ [FROM_SCRATCH_KEY]: true, nodes: [], edges: [] }, null, 2);
  function isFromScratch(text) {
    try { const d = JSON.parse(text); return !!d && d[FROM_SCRATCH_KEY] === true; } catch (e) { return false; }
  }
  // The checklist's text, whichever kind of bid is on the board.
  const checklistText = () => fromScratch ? checklistWritten : checklistPart();

  // The fields of a checklist task that belong to one job.
  const JOB_FIELDS = ["done", "notes", "tempGroup", "review", "snoozeUntil"];
  const TICKED_RE = /^( *- \[)[xX]\]/gm;

  const untickAll = (text) => text.replace(TICKED_RE, "$1 ]");

  // The text of every ticked checklist item in a note.
  function tickedItems(text) {
    const out = [];
    text.split("\n").forEach((line) => {
      const m = CHECK_RE.exec(line);
      if (m && m[2] !== " ") out.push(m[3].trim());
    });
    return out;
  }

  // Ticks the first unticked item matching each text.
  function tickItems(text, items) {
    const lines = text.split("\n");
    items.forEach((want) => {
      if (typeof want !== "string") return;
      const i = lines.findIndex((line) => {
        const m = CHECK_RE.exec(line);
        return m && m[2] === " " && m[3].trim() === want.trim();
      });
      if (i !== -1) lines[i] = lines[i].replace(/^( *- \[) \]/, "$1x]");
    });
    return lines.join("\n");
  }

  function readFileJson(text, what) {
    let data;
    try { data = JSON.parse(text); } catch (e) { throw new Error(what + " is not valid JSON: " + e.message); }
    if (!data || typeof data !== "object" || Array.isArray(data)) throw new Error(what + " is not an object with nodes and edges.");
    if (!Array.isArray(data.nodes)) throw new Error(what + " is missing a nodes array.");
    if (!Array.isArray(data.edges)) throw new Error(what + " is missing an edges array.");
    return data;
  }

  // The checklist file and the bid file joined into one document.
  function combineFiles(checklistText, bidText) {
    const list = readFileJson(checklistText, "The checklist file");
    const bid = readFileJson(bidText, "The bid file");
    const extras = Object.assign({}, list);
    delete extras.nodes; delete extras.edges; delete extras.tempGroupColumns;
    const byId = new Map();
    const nodes = list.nodes.map((n) => {
      if (!n || typeof n !== "object") return n;          // parse says what's wrong with it
      const c = Object.assign({}, n);
      JOB_FIELDS.concat(["projectSpecific", "detailsChecked"]).forEach((k) => { delete c[k]; });
      if (typeof c.details === "string") c.details = untickAll(c.details);
      if (typeof c.uuid === "string") byId.set(c.uuid, c);
      return c;
    });
    const inChecklist = (id) => byId.has(id);
    let orphans = 0;
    bid.nodes.forEach((n) => {
      if (!n || typeof n !== "object") { nodes.push(n); return; }
      const base = byId.get(n.uuid);
      if (base) {
        if (base.template === true) return;
        JOB_FIELDS.forEach((k) => { if (n[k] !== undefined) base[k] = n[k]; });
        const box = groupOf(n);
        if (box && !inChecklist(box)) { base.group = box; delete base.parent; }
        if (Array.isArray(n.outrankedBy)) {
          const temp = n.outrankedBy.filter((p) => !inChecklist(p));
          if (temp.length) base.outrankedBy = (Array.isArray(base.outrankedBy) ? base.outrankedBy : []).concat(temp);
        }
        // a bid file holding the whole checklist keeps its ticks in its own copy of the note
        const ticked = Array.isArray(n.detailsChecked) ? n.detailsChecked
          : typeof n.details === "string" ? tickedItems(n.details) : [];
        if (ticked.length && typeof base.details === "string") base.details = tickItems(base.details, ticked);
        return;
      }
      if (n.projectSpecific === true) nodes.push(n);
      else orphans++;
    });
    const edges = list.edges.map((e) => {
      if (!e || typeof e !== "object") return e;
      const c = Object.assign({}, e);
      delete c.temp;
      return c;
    });
    bid.edges.forEach((e) => {
      if (e && typeof e === "object" && e.temp !== true && inChecklist(e.to)
          && (typeof e.from !== "string" || !e.from || inChecklist(e.from))) return;   // the checklist's links stand
      edges.push(e);
    });
    const doc = Object.assign({}, bid, { nodes: nodes, edges: edges });
    return { text: JSON.stringify(doc), extras: extras, orphans: orphans };
  }

  // The joined document split back into the checklist file and the bid file.
  function splitDocument(text) {
    const doc = JSON.parse(text);
    const temp = new Set(doc.nodes.filter((n) => n.projectSpecific === true).map((n) => n.uuid));
    const listNodes = [], bidNodes = [];
    doc.nodes.forEach((n) => {
      if (temp.has(n.uuid)) { bidNodes.push(n); return; }
      const c = Object.assign({}, n);
      const job = { uuid: n.uuid };
      JOB_FIELDS.forEach((k) => {
        if (c[k] !== undefined && k !== "review") job[k] = c[k];
        delete c[k];
      });
      delete c.projectSpecific;
      delete c.detailsChecked;
      if (c.group && temp.has(c.group)) { job.group = c.group; delete c.group; }
      if (Array.isArray(c.outrankedBy)) {
        const tempAbove = c.outrankedBy.filter((p) => temp.has(p));
        const rest = c.outrankedBy.filter((p) => !temp.has(p));
        if (tempAbove.length) job.outrankedBy = tempAbove;
        if (rest.length) c.outrankedBy = rest;
        else delete c.outrankedBy;
      }
      if (typeof c.details === "string") {
        const ticked = tickedItems(c.details);
        if (ticked.length) job.detailsChecked = ticked;
        c.details = untickAll(c.details);
      }
      listNodes.push(c);
      if (Object.keys(job).length > 1) bidNodes.push(job);
    });
    const listEdges = [], bidEdges = [];
    doc.edges.forEach((e) => {
      if (e.temp || temp.has(e.from) || temp.has(e.to)) { bidEdges.push(e); return; }
      const c = Object.assign({}, e);
      delete c.temp;
      listEdges.push(c);
    });
    const bid = Object.assign({}, doc, { nodes: bidNodes, edges: bidEdges });
    const list = Object.assign({}, checklistExtras, { nodes: listNodes, edges: listEdges });
    return { checklist: JSON.stringify(list, null, 2), bid: JSON.stringify(bid, null, 2) };
  }

  // The bid file's part of the board, and the checklist's.
  const bidPart = () => splitDocument(serialize()).bid;
  const checklistPart = () => splitDocument(serialize()).checklist;

  function serialize() {
    const doc = Object.assign({}, G.source);   // keep any keys we don't model
    delete doc.outOfScope;                    // out-of-scope styling is gone; don't carry it
    delete doc.tempGroupColumns;
    const parked = new Set(G.allNodes.map((n) => n.tgroup).filter(Boolean));
    const cols = {};
    G.tgCols.forEach((v, name) => { if (parked.has(name)) cols[name] = v; });
    if (Object.keys(cols).length) doc.tempGroupColumns = cols;
    return JSON.stringify(Object.assign(doc, {
      nodes: G.allNodes.filter((n) => !n.synthetic).concat(G.templates).map((n) => {
        const out = Object.assign({}, n.raw, { uuid: n.uuid, description: n.description });
        delete out.category;
        if (n.template) out.template = true;
        else delete out.template;
        if (n.tags && n.tags.length) out.tags = n.tags.slice();
        else delete out.tags;
        delete out.difficulty;
        if (n.doneSelf) out.done = true;
        else delete out.done;
        if (n.gate) { out.gate = true; delete out.done; }
        else delete out.gate;
        if (n.groupSelf) out.group = n.groupSelf;
        else delete out.group;
        delete out.parent;              // the old spelling of the group field
        delete out.review;             // the old spelling of a temporary group
        if (n.tgroup) out.tempGroup = n.tgroup;
        else delete out.tempGroup;
        if (n.pSpec) out.projectSpecific = true;
        else delete out.projectSpecific;
        delete out.outOfScope;
        if (n.notes) out.notes = n.notes;
        else delete out.notes;
        if (n.details) out.details = n.details;
        else delete out.details;
        if (n.pinned) out.pinned = true;
        else delete out.pinned;
        delete out.focus;
        delete out.landmark;
        if (n.hideCleared && n.gate) out.hideWhenCleared = true;
        else delete out.hideWhenCleared;
        if (n.span > 1 && !n.gate) out.width = n.span;
        else delete out.width;
        if (n.snoozeUntil && !n.gate && !n.template) out.snoozeUntil = n.snoozeUntil;
        else delete out.snoozeUntil;
        delete out.rank;                // the old spelling of outrankedBy
        if (n.above && n.above.length && !n.gate && !n.template) out.outrankedBy = n.above.slice();
        else delete out.outrankedBy;
        return out;
      }),
      edges: G.allEdges.map((e) => {
        const out = Object.assign({}, e.raw);
        if (e.fromTag !== undefined) { out.fromTag = e.fromTag; delete out.from; }
        else { out.from = e.from; delete out.fromTag; }
        out.to = e.to;
        if (e.temp) out.temp = true;
        else delete out.temp;
        return out;
      })
    }), null, 2);
  }

  /* --- remembering the linked file across reloads --------------------- */

  const DB = "flowline", STORE = "handles", KEY = "graph", CHECKLIST_KEY = "checklist";

  function idb() {
    return new Promise((res, rej) => {
      const r = indexedDB.open(DB, 1);
      r.onupgradeneeded = () => r.result.createObjectStore(STORE);
      r.onsuccess = () => res(r.result);
      r.onerror = () => rej(r.error);
    });
  }

  async function remember(handle, key = KEY) {
    try {
      const db = await idb();
      await new Promise((res, rej) => {
        const t = db.transaction(STORE, "readwrite");
        t.objectStore(STORE).put(handle, key);
        t.oncomplete = res;
        t.onerror = () => rej(t.error);
      });
    } catch (e) { /* private mode or no IndexedDB — link lasts this session only */ }
  }

  async function recall(key = KEY) {
    try {
      const db = await idb();
      return await new Promise((res, rej) => {
        const t = db.transaction(STORE, "readonly");
        const q = t.objectStore(STORE).get(key);
        q.onsuccess = () => res(q.result || null);
        q.onerror = () => rej(q.error);
      });
    } catch (e) { return null; }
  }

  /* --- recent files ---------------------------------------------------- */

  const RECENT_FILES_KEY = "recent", RECENT_FILES_MAX = 5;

  async function loadRecentFiles() {
    try {
      const db = await idb();
      return await new Promise((res, rej) => {
        const t = db.transaction(STORE, "readonly");
        const q = t.objectStore(STORE).get(RECENT_FILES_KEY);
        q.onsuccess = () => res(Array.isArray(q.result) ? q.result : []);
        q.onerror = () => rej(q.error);
      });
    } catch (e) { return []; }
  }

  async function storeRecentFiles(list) {
    try {
      const db = await idb();
      await new Promise((res, rej) => {
        const t = db.transaction(STORE, "readwrite");
        t.objectStore(STORE).put(list, RECENT_FILES_KEY);
        t.oncomplete = res;
        t.onerror = () => rej(t.error);
      });
    } catch (e) { /* private mode or no IndexedDB — nothing kept */ }
  }

  async function sameFile(a, b) {
    try { return !!a && !!b && await a.isSameEntry(b); } catch (e) { return false; }
  }

  async function withoutFile(list, handle) {
    const kept = [];
    for (const h of list) if (!(await sameFile(h, handle))) kept.push(h);
    return kept;
  }

  // The file just linked goes to the top of the list.
  async function addRecentFile(handle) {
    const list = await withoutFile(await loadRecentFiles(), handle);
    list.unshift(handle);
    await storeRecentFiles(list.slice(0, RECENT_FILES_MAX));
    drawRecentFiles();
  }

  async function dropRecentFile(handle) {
    await storeRecentFiles(await withoutFile(await loadRecentFiles(), handle));
    drawRecentFiles();
  }

  // One row per remembered file, newest first, leaving out the one the file
  // name already shows.
  async function drawRecentFiles() {
    if (!CAN_SAVE_FILES) return;
    const list = await withoutFile(await loadRecentFiles(), fileHandle);
    const ul = $("recentFilesList");
    ul.textContent = "";
    list.forEach((h) => {
      const li = document.createElement("li");
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "btn btn-sm h-7 justify-start btn-ghost w-full border-0 text-white font-normal shadow-none hover:bg-white/15"
        + " transition-colors duration-150 ease-out";
      btn.title = "Open " + h.name;
      const label = document.createElement("span");
      label.className = "truncate max-w-52";
      label.textContent = h.name;
      btn.appendChild(label);
      btn.addEventListener("click", () => openRecentFile(h));
      li.appendChild(btn);
      ul.appendChild(li);
    });
    $("recentFiles").hidden = !list.length;
  }

  const NEEDS_CHECKLIST = "Link the checklist first — click the logo, then click Link checklist.";

  async function openRecentFile(handle) {
    if (!(await canWrite(handle, true))) {
      toast("Write access denied — edits can't be saved to " + handle.name + ".", true);
      return;
    }
    if (!(await flushPending())) return;
    try {
      if (!(await adopt(handle, true))) return;
      setNavCard(false);
      toast("Linked to " + handle.name + ". Edits now save automatically.");
    } catch (err) {
      toast("Could not reopen " + handle.name + " — it may have moved.", true);
      dropRecentFile(handle);
    }
  }

  // Anything pending goes to the linked bid file before switching away from
  // it. False when that save failed.
  async function flushPending() {
    clearTimeout(saveTimer);
    while (saving) await new Promise((r) => setTimeout(r, 50));
    if (fileHandle && dirty) await runSave();
    return !(fileHandle && dirty);
  }

  async function canWrite(handle, ask) {
    const opts = { mode: "readwrite" };
    try {
      if ((await handle.queryPermission(opts)) === "granted") return true;
      return ask && (await handle.requestPermission(opts)) === "granted";
    } catch (e) { return false; }
  }

  /* --- save state ------------------------------------------------------ */

  let saveTimer = null, saving = false, queued = false;

  // A brief "Saved" in the top-right corner after each write to the file;
  // another save while it shows keeps it up.
  let savedTimer = null;
  function flashSaved() {
    $("savedNotice").classList.add("show");
    clearTimeout(savedTimer);
    savedTimer = setTimeout(() => $("savedNotice").classList.remove("show"), 1500);
  }

  function setDirty(v) {
    dirty = v;
    $("save").disabled = !(v && CAN_SAVE_FILES);
    if (v && (fileHandle || checklistHandle)) scheduleSave();
  }

  function scheduleSave() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(runSave, 350);
  }

  async function writeText(handle, text) {
    const w = await handle.createWritable();
    await w.write(text);
    await w.close();
  }

  // Each file gets its own part of the board, written only when it changed.
  // With no bid file linked, the job's part waits for Save as.
  async function runSave() {
    if (!(fileHandle || checklistHandle) || !dirty) return;
    if (saving) { queued = true; return; }
    saving = true;
    let wrote = false;
    let target = checklistHandle;
    try {
      const parts = fromScratch ? { checklist: checklistWritten, bid: serialize() } : splitDocument(serialize());
      if (checklistHandle && parts.checklist !== checklistWritten) {
        await writeText(checklistHandle, parts.checklist);
        checklistWritten = parts.checklist;
        wrote = true;
      }
      target = fileHandle;
      if (fileHandle && parts.bid !== bidWritten) {
        await writeText(fileHandle, parts.bid);
        bidWritten = parts.bid;
        wrote = true;
      }
      dirty = !fileHandle && parts.bid !== EMPTY;
      saving = false;
      $("save").disabled = !(dirty && CAN_SAVE_FILES);
      if (wrote) flashSaved();
    } catch (err) {
      saving = false;
      toast("Could not write " + (target ? target.name : "the file") + ": " + err.message
            + (target === fileHandle ? " — use Save as instead." : ""), true);
      return;
    }
    if (queued) { queued = false; scheduleSave(); }
  }

  // Running commentary on an edit, for a screen reader only.
  function note(text) { $("msg").textContent = text; }

  // The outcome of a file-menu action, shown at the bottom of the board. It
  // fades on its own after a few seconds; an error stays until clicked.
  let toastTimer = null;
  function toast(text, error) {
    const box = $("toast");
    clearTimeout(toastTimer);
    box.textContent = text;
    box.classList.toggle("error", !!error);
    box.classList.toggle("alert-error", !!error);
    box.classList.remove("fade");
    box.hidden = false;
    note(text);
    if (error) return;
    toastTimer = setTimeout(() => {
      box.classList.add("fade");
      toastTimer = setTimeout(() => { box.hidden = true; }, 300);
    }, 4000);
  }
  $("toast").addEventListener("click", () => {
    if (!$("toast").classList.contains("error")) return;
    clearTimeout(toastTimer);
    $("toast").hidden = true;
  });

  function sizeBox(box) {
    box.style.height = "auto";
    box.style.height = Math.max(28, box.scrollHeight) + "px";
  }

  function setTempGroup(uuid, name) {
    const n = nodeOf(uuid);
    const want = name ? String(name).replace(/\s+/g, " ").trim() : null;
    if (!n || (n.tgroup || null) === (want || null)) return;
    pushHistory();
    n.tgroup = want;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: true },
              "changing a temporary assignment");
    setDirty(true);
    note(want ? short(uuid) + " is in " + want + " — what comes before it is set aside."
              : short(uuid) + " is back in the flow, with all its links.");
  }

  /* --- Temporary Group Flyout ---------------------------------------- */

  let tgOpen = null;      // name of the temporary group in the flyout

  function tgMembers(name) {
    return G ? G.allNodes.filter((n) => n.tgroup === name) : [];
  }

  function markTgSel() {
    G.nodes.forEach((x) => {
      if (!x.synthetic) return;
      const on = x.description === tgOpen;
      x.node.classList.toggle("sel", on);
      if (x.hdrNode) x.hdrNode.classList.toggle("sel", on);
    });
  }

  function openTgPanel(name) {
    if (selEdge) clearEdge();
    deselect();                // shares the right edge with node details
    tgOpen = name;
    drawTgPanel();
    $("tgPanel").classList.add("show");
    markTgSel();
  }

  function closeTgPanel() {
    if (!tgOpen) return;
    tgOpen = null;
    $("tgPanel").classList.remove("show");
    if (G) markTgSel();
  }

  function toggleTgPanel(name) {
    if (tgOpen === name) closeTgPanel();
    else openTgPanel(name);
  }

  function drawTgPanel() {
    $("tgName").value = tgOpen;
    $("tgHint").textContent = "";
    const cur = G.tgCols.get(tgOpen) || "auto";
    $("tgCol").querySelectorAll("button").forEach((b) => {
      b.setAttribute("aria-pressed", String(b.dataset.col === cur));
    });
    const box = $("tgTasks");
    box.textContent = "";
    const ul = document.createElement("ul");
    tgMembers(tgOpen).forEach((n) => {
      const li = document.createElement("li");
      if (n.done) li.className = "done";
      const b = document.createElement("button");
      b.type = "button";
      b.className = "link link-hover text-left";
      b.textContent = n.description || "(untitled)";
      b.title = "Open this task's details";
      b.addEventListener("click", () => openDetailsAndCentre(n.uuid));
      li.appendChild(b);
      ul.appendChild(li);
    });
    box.appendChild(ul);
  }

  function setTgColumn(name, col) {
    const cur = G.tgCols.get(name) || "auto";
    if (cur === col) return;
    pushHistory();
    if (col === "auto") G.tgCols.delete(name);
    else G.tgCols.set(name, col);
    safeBuild(serialize(), { keepView: true, keepFilter: true, animate: true },
              "moving a temporary group");
    setDirty(true);
    const label = { auto: "its own column", before: "the column before Next up",
                    next: "the Next up column", after: "the column after Next up" }[col];
    note(name + " sits in " + label + ".");
  }

  function renameTg(from, to) {
    const want = String(to).replace(/\s+/g, " ").trim();
    if (!want) {
      $("tgName").value = from;
      $("tgHint").textContent = "A group needs a name.";
      return;
    }
    if (want === from) { $("tgName").value = from; return; }
    const merging = tgMembers(want).length > 0;
    pushHistory();
    tgMembers(from).forEach((n) => { n.tgroup = want; });
    const col = G.tgCols.get(from);
    G.tgCols.delete(from);
    if (!merging && col) G.tgCols.set(want, col);
    tgOpen = want;
    safeBuild(serialize(), { keepView: true, keepFilter: true, animate: true },
              "renaming a temporary group");
    setDirty(true);
    note(merging ? from + " merged into " + want + "." : from + " is now " + want + ".");
  }

  const tgName = $("tgName");
  tgName.addEventListener("blur", () => { if (tgOpen) renameTg(tgOpen, tgName.value); });
  tgName.addEventListener("input", () => { $("tgHint").textContent = ""; });
  tgName.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); tgName.blur(); }
    else if (e.key === "Escape") {
      e.stopPropagation();
      tgName.value = tgOpen || "";
      $("tgHint").textContent = "";
      tgName.blur();
    }
  });
  $("tgCol").querySelectorAll("button").forEach((b) => {
    b.addEventListener("click", () => { if (tgOpen) setTgColumn(tgOpen, b.dataset.col); });
  });

  // Every group the file is currently using, so you can put a task with others
  // without retyping the name. "Review" is always offered.
  function tempGroups() {
    const seen = new Set(["Review"]);
    if (G) G.allNodes.forEach((n) => { if (n.tgroup) seen.add(n.tgroup); });
    return [...seen].sort((a, b) => (a === "Review" ? -1 : b === "Review" ? 1 : a.localeCompare(b)));
  }

  /* --- Temp Group List (beside the Task Card) ------------------------ */

  // Closed, then "list" (the button turns red), then "new" (the name field
  // shows); a third click closes it again.
  let tempGroupListStage = null;

  function setTempGroupList(stage) {
    tempGroupListStage = stage;
    const b = $("taskCardTempGroup");
    const n = selected && nodeOf(selected);
    const parkedIn = n && n.tgroup;   // pressed while the task is parked
    b.classList.toggle("armed", !!stage);
    b.setAttribute("aria-expanded", String(!!stage));
    b.setAttribute("aria-pressed", String(!!parkedIn));
    b.title = stage === "list" ? "New temporary group — click again"
            : stage === "new" ? "Close the temporary groups"
            : parkedIn ? "In " + parkedIn + " — click to change"
            : "Park this task in a temporary group";
    $("tempGroupList").hidden = !stage;
    const inp = $("tempGroupListNew");
    inp.hidden = stage !== "new";
    if (!stage) { inp.value = ""; return; }
    drawTempGroupList();
    if (stage === "new") inp.focus();
  }

  function drawTempGroupList() {
    const n = selected && nodeOf(selected);
    const box = $("tempGroupListGroups");
    box.textContent = "";
    if (!n) return;
    tempGroups().forEach((name) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "btn btn-sm h-7 justify-start btn-ghost border-0 text-white shadow-none hover:bg-white/15"
        + " aria-pressed:bg-black/20 aria-pressed:shadow-[inset_0_2px_4px_rgba(0,0,0,0.4)] aria-pressed:hover:bg-black/25"
        + " transition-colors duration-150 ease-out";
      b.textContent = name;
      b.setAttribute("aria-pressed", String(n.tgroup === name));
      b.title = n.tgroup === name ? "Take it out of " + name + " and put every link back" : "Put it in " + name;
      b.addEventListener("click", () => {
        const uuid = n.uuid;
        setTempGroupList(null);
        setTempGroup(uuid, n.tgroup === name ? null : name);
      });
      box.appendChild(b);
    });
  }

  $("taskCardTempGroup").addEventListener("click", () => {
    setTempGroupList(tempGroupListStage === null ? "list" : tempGroupListStage === "list" ? "new" : null);
  });
  $("tempGroupListNew").addEventListener("keydown", (e) => {
    e.stopPropagation();
    if (e.key === "Enter") {
      e.preventDefault();
      const t = e.target.value.replace(/\s+/g, " ").trim();
      if (!t || !selected) return;
      const uuid = selected;
      setTempGroupList(null);
      setTempGroup(uuid, t);
    } else if (e.key === "Escape") {
      setTempGroupList(null);
      $("taskCardTempGroup").focus();
    }
  });

  // Gates only: the row isn't shown for a task at all.
  function drawHideCleared(n) {
    const box = $("insHideCleared");
    box.textContent = "";
    box.hidden = $("insHideClearedLabel").hidden = !n.gate;
    if (!n.gate) return;
    const lab = document.createElement("label");
    lab.className = "pinbox";
    const cb = document.createElement("input");
    cb.type = "checkbox";
    cb.className = "checkbox checkbox-xs";
    cb.checked = n.hideCleared;
    cb.addEventListener("change", () => setHideCleared(n.uuid, cb.checked));
    const txt = document.createElement("span");
    txt.textContent = "hide when cleared";
    lab.appendChild(cb);
    lab.appendChild(txt);
    box.appendChild(lab);

    const say = document.createElement("div");
    say.className = "hint";
    say.style.marginTop = "4px";
    say.textContent = "hidden once none of its prerequisites is left on the board, even with work still waiting behind it";
    box.appendChild(say);
  }

  function setHideCleared(uuid, value) {
    const n = nodeOf(uuid);
    if (!n || !n.gate || n.hideCleared === value) return;
    pushHistory();
    n.hideCleared = value;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: true },
              "changing when a gate hides");
    setDirty(true);
  }

  // Tasks only: how many columns the card stretches across. Anything but a
  // positive integer puts the current width back.
  function drawWidth(n) {
    const box = $("insWidth");
    box.textContent = "";
    box.hidden = $("insWidthLabel").hidden = n.gate || !!n.synthetic;
    if (box.hidden) return;
    const inp = document.createElement("input");
    inp.type = "number";
    inp.className = "input input-xs";
    inp.min = "1";
    inp.step = "1";
    inp.value = String(n.span);
    inp.setAttribute("aria-label", "Columns this task spans");
    inp.title = "How many columns this task's card spans on the board";
    const commit = () => {
      const t = inp.value.trim();
      const v = /^\d+$/.test(t) ? Number(t) : 0;
      if (v < 1) { inp.value = String(n.span); return; }
      setWidth(n.uuid, v);
    };
    inp.addEventListener("keydown", (e) => {
      e.stopPropagation();
      if (e.key === "Enter") { e.preventDefault(); commit(); }
      else if (e.key === "Escape") { inp.value = String(n.span); inp.blur(); }
    });
    inp.addEventListener("change", commit);
    box.appendChild(inp);
  }

  function setWidth(uuid, value) {
    const n = nodeOf(uuid);
    if (!n || n.gate || n.synthetic || n.span === value) return;
    pushHistory();
    n.span = value;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: true },
              "changing a task's width");
    setDirty(true);
  }

  /* ---------- ranking ---------- */

  let rankPick = null;   // { uuid, side: "after" | "before" } while waiting for the task to rank against

  // Drops every pair n is in, ranking each task it was directly above
  // directly below each task it was directly below, so chains through it hold.
  function unrank(n) {
    G.allNodes.forEach((x) => {
      const i = x.above.indexOf(n.uuid);
      if (i === -1) return;
      x.above.splice(i, 1);
      n.above.forEach((p) => { if (p !== x.uuid && x.above.indexOf(p) === -1) x.above.push(p); });
    });
    n.above = [];
  }

  function clearRank(uuid) {
    const n = nodeOf(uuid);
    if (!n || !n.ranked) return;
    pushHistory();
    unrank(n);
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: true },
              "removing a rank");
    setDirty(true);
  }

  // The pair the pick would add: ← ranks the clicked task above this one,
  // → ranks it below.
  const rankPair = (pick, me, o) => pick.side === "after" ? [o, me] : [me, o];

  // Ranking hi directly above lo would close a loop longer than the direct
  // pair the other way round (which simply flips) — counting the ranks a
  // group passes to the tasks it holds. Tried out on the live ranks and put
  // straight back.
  function closesRankLoop(hi, lo) {
    const hiWas = hi.above, loWas = lo.above;
    hi.above = hiWas.filter((p) => p !== lo.uuid);
    lo.above = loWas.concat([hi.uuid]);
    const up = ranksAbove(G.allNodes);
    hi.above = hiWas;
    lo.above = loWas;
    for (const [u, s] of up) if (s.has(u)) return true;
    return false;
  }

  // A group is never ranked against a task it holds.
  const rankable = (a, b) => a.group !== b.uuid && b.group !== a.uuid;

  function beginRankPick(uuid, side) {
    if (linking) cancelLink();
    if (nesting) cancelNest();
    if (duping) cancelDupe();
    cancelRankPick();
    rankPick = { uuid: uuid, side: side };
    boardClasses.add("linking");
    $("linkbar").classList.add("show", "rankpick");
    $("linkMsg").innerHTML = "Click the task that should rank directly <b>"
      + (side === "after" ? "above" : "below") + "</b> " + esc(short(uuid));
    const n = G.byId.get(uuid);
    if (n && n.node) n.node.classList.add("armed");
    // tasks that would close a longer loop of ranks are dimmed; clicking one cancels
    const me = nodeOf(uuid);
    G.nodes.forEach((x) => {
      if (x === me || x.gate || x.synthetic || !x.node || !rankable(me, x)) return;
      const [hi, lo] = rankPair(rankPick, me, x);
      const blocked = closesRankLoop(hi, lo);
      x.node.classList.toggle("rankblocked", blocked);
      if (x.hdrNode) x.hdrNode.classList.toggle("rankblocked", blocked);
    });
  }

  function cancelRankPick() {
    if (!rankPick) return;
    const n = G.byId.get(rankPick.uuid);
    rankPick = null;
    boardClasses.remove("linking");
    $("linkbar").classList.remove("show", "rankpick");
    if (n && n.node) n.node.classList.remove("armed");
    G.nodes.forEach((x) => {
      if (x.node) x.node.classList.remove("rankblocked");
      if (x.hdrNode) x.hdrNode.classList.remove("rankblocked");
    });
  }

  // Adds the one pair the pick asked for. A pair already standing the other
  // way round flips; one that would close a longer loop cancels instead.
  function completeRankPick(other) {
    const pick = rankPick;
    cancelRankPick();
    const me = nodeOf(pick.uuid), o = nodeOf(other);
    if (!me || !o || o === me || o.gate || o.synthetic || o.template || !rankable(me, o)) return;
    const [hi, lo] = rankPair(pick, me, o);
    if (closesRankLoop(hi, lo) || lo.above.indexOf(hi.uuid) !== -1) return;
    pushHistory();
    const flip = hi.above.indexOf(lo.uuid);
    if (flip !== -1) hi.above.splice(flip, 1);
    lo.above.push(hi.uuid);
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: me.uuid, animate: true },
              "ranking a task");
    setDirty(true);
  }

  function togglePriority() {
    priorityView = !priorityView;
    refreshPriority();
    const keep = selected;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: keep, animate: true },
              "toggling the Ranking view");
  }

  function refreshPriority() {
    const b = $("priority");
    // highlighted while ranking is hidden
    b.querySelector("span").textContent = priorityView ? "Ranking shown" : "Ranking hidden";
    b.classList.toggle("on", !priorityView);
    b.setAttribute("aria-pressed", String(!priorityView));
    b.title = priorityView
      ? "Crowded columns spill right by rank — click to lay out by links alone"
      : "Laid out by links alone — click to let ranks spill crowded columns right";
  }

  /* ---------- Tunnel Vision ---------- */

  // The uuids picked so far, in pick order, while picking; null otherwise.
  let tunnelVisionPick = null;
  // The uuids shown on the Tunnel Vision screen while it is open; null otherwise.
  let tunnelVisionShown = null;
  const TUNNEL_VISION_MAX = 3;

  const tunnelVisionPickable = (n) => !!n && !n.gate && !n.synthetic && !n.template && !n.kids.length;

  // The last pick opened on the screen, whether the screen was open, and the
  // group when group Tunnel Vision was the last one opened — kept in this
  // browser apart from the bid file so it outlives closing and reloads.
  const TUNNEL_VISION_KEY = "flowline.tunnelVision";
  function tunnelVisionMemory() {
    try {
      const m = JSON.parse(localStorage.getItem(TUNNEL_VISION_KEY) || "null");
      if (m && Array.isArray(m.pick)) {
        return { pick: m.pick.slice(0, TUNNEL_VISION_MAX), open: !!m.open,
                 group: typeof m.group === "string" ? m.group : null };
      }
    } catch (e) { /* storage unavailable or garbled: nothing remembered */ }
    return { pick: [], open: false, group: null };
  }
  function tunnelVisionRemember(pick, open, group) {
    try { localStorage.setItem(TUNNEL_VISION_KEY, JSON.stringify({ pick: pick, open: open, group: group || null })); }
    catch (e) { /* storage unavailable: the pick lasts this session only */ }
  }
  // The remembered pick, minus any task no longer on the board.
  const tunnelVisionRemembered = () => tunnelVisionMemory().pick.filter((u) => tunnelVisionPickable(nodeOf(u)));
  // Set on load when the screen was open; cleared once it reopens on the loaded bid.
  let tunnelVisionReopen = tunnelVisionMemory().open;

  function beginTvPick() {
    if (cardDrag) cancelCardDrag();
    if (rankPick) cancelRankPick();
    if (linking) cancelLink();
    if (nesting) cancelNest();
    if (duping) cancelDupe();
    if (selEdge) clearEdge();
    deselect();
    closeTgPanel();
    setNotesPanel(false);
    setTemplatesCard(false);
    tunnelVisionPick = tunnelVisionRemembered();
    boardClasses.add("tunnelVisionPicking");
    refreshTvPick();
  }

  function cancelTvPick() {
    if (!tunnelVisionPick) return;
    tunnelVisionPick = null;
    boardClasses.remove("tunnelVisionPicking");
    refreshTvPick();
  }

  function toggleTvPick(uuid) {
    const n = nodeOf(uuid);
    if (!tunnelVisionPickable(n)) return;
    const i = tunnelVisionPick.indexOf(uuid);
    if (i !== -1) tunnelVisionPick.splice(i, 1);
    else tunnelVisionPick.push(uuid);
    if (tunnelVisionPick.length >= TUNNEL_VISION_MAX) { startTunnel(); return; }
    refreshTvPick();
  }

  // The nav buttons and the picked cards' outline and order badge.
  function refreshTvPick() {
    const b = $("tunnel"), go = $("tunnelStart");
    b.classList.toggle("on", !!tunnelVisionPick);
    b.setAttribute("aria-pressed", String(!!tunnelVisionPick));
    go.hidden = !tunnelVisionPick;
    go.disabled = !tunnelVisionPick || !tunnelVisionPick.length;
    go.title = go.disabled ? "Pick at least one task first" : "Open these tasks in Tunnel Vision";
    G.nodes.forEach((n) => {
      if (!n.node) return;
      const old = n.node.querySelector(":scope > .tunnelVisionBadge");
      if (old) old.remove();
      const at = tunnelVisionPick ? tunnelVisionPick.indexOf(n.uuid) : -1;
      n.node.classList.toggle("tunnelVisionPicked", at !== -1);
      if (at === -1) return;
      if (n.node instanceof HTMLElement) {
        const badge = html("span", "tunnelVisionBadge badge badge-sm absolute left-full top-0 -translate-x-1/2"
          + " -translate-y-1/2 bg-[var(--accent)] text-white", n.node);
        badge.textContent = String(at + 1);
        return;
      }
      const badge = el("g", { class: "tunnelVisionBadge", transform: `translate(${n.w},0)` }, n.node);
      el("circle", { cx: 0, cy: 0, r: 9 }, badge);
      el("text", { x: 0, y: 0 }, badge).textContent = String(at + 1);
    });
  }

  function startTunnel() {
    if (!tunnelVisionPick || !tunnelVisionPick.length) return;
    const pick = tunnelVisionPick.slice();
    cancelTvPick();
    openTunnel(pick);
  }

  // The Task Card's Tunnel Vision button: the selected task goes first in the
  // remembered pick, the last one drops out past three, and the screen opens.
  function tunnelVisionFromTaskCard() {
    const uuid = selected;
    if (!tunnelVisionPickable(nodeOf(uuid))) return;
    const pick = [uuid].concat(tunnelVisionRemembered().filter((u) => u !== uuid)).slice(0, TUNNEL_VISION_MAX);
    deselect();
    openTunnel(pick);
  }

  // The ? button rides inside the modal while it is open, so it stays clickable.
  const keysHelpBox = document.querySelector(".keyshelp");

  function openTunnel(pick) {
    tunnelVisionShown = pick;
    tunnelVisionReopen = false;
    tunnelVisionRemember(pick, true);
    $("tunnelVisionScreen").append(keysHelpBox);
    buildTunnel();
    $("tunnelVisionScreen").showModal();   // focuses the autofocus × button
  }

  function closeTunnel() {
    if (!tunnelVisionShown) return;
    if (document.activeElement && document.activeElement.closest("#tunnelVisionList")) {
      document.activeElement.blur();   // saves a notes edit in progress
    }
    saveScratchpad();   // text left in the scratchpad becomes a task, not lost
    tunnelVisionRemember(tunnelVisionShown, false);
    tunnelVisionShown = null;
    if ($("tunnelVisionScreen").open) $("tunnelVisionScreen").close();
    $("tunnelVisionScreen").after(keysHelpBox);
    $("tunnelVisionList").innerHTML = "";
  }

  // Saves one of a Tunnel Vision card's note boxes — the permanent note
  // ("details") or the per-job note ("notes") — as the flyout's fields do.
  function commitTvNote(uuid, field, area) {
    const n = nodeOf(uuid);
    if (!n) return;
    const next = area.value.replace(/\s+$/, "");   // trailing blank lines add nothing
    if (next === (n[field] || "")) return;
    pushHistory();
    n[field] = next;
    safeBuild(serialize(), { keepView: true, keepFilter: true }, "saving notes");
    setDirty(true);
  }

  // A Tunnel Vision note box, editable in place: saves on blur or Ctrl+Enter,
  // and Escape puts back the saved text.
  function tunnelVisionNoteBox(uuid, field, ariaLabel) {
    const area = document.createElement("textarea");
    area.rows = 3;
    area.className = "textarea w-full";
    area.spellcheck = false;
    area.dataset.field = field;
    area.setAttribute("aria-label", ariaLabel);
    const fit = () => { area.style.height = "auto"; area.style.height = area.scrollHeight + 2 + "px"; };
    area.addEventListener("input", fit);
    area.addEventListener("blur", () => commitTvNote(uuid, field, area));
    area.addEventListener("click", (e) => clickChecklistMarker(area, e));
    area.addEventListener("keydown", (e) => {
      if (continueChecklist(area, e) || toggleChecklistMarker(area, e)) { fit(); return; }
      if (e.key === "Escape") {
        e.stopPropagation();
        const m = nodeOf(uuid);
        area.value = (m && m[field]) || "";
        fit();
        area.blur();
      } else if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
        e.preventDefault();
        area.blur();
      }
    });
    return area;
  }

  // The cards are made once per opening and refreshed in place after each
  // rebuild, so a rebuild never takes the cursor out of a notes box.
  function buildTunnel() {
    const list = $("tunnelVisionList");
    list.innerHTML = "";
    tunnelVisionShown.forEach((uuid) => {
      const n = nodeOf(uuid);
      if (!n) return;
      const li = document.createElement("li");
      li.dataset.uuid = uuid;
      const box = document.createElement("input");
      box.type = "checkbox";
      box.className = "checkbox checkbox-lg";
      box.id = "tunnelVision-" + uuid;
      box.addEventListener("change", () => {
        // A finished task sinks to the bottom, below any finished earlier.
        const done = box.checked;   // read first: redrawing resets the box
        setDone(uuid, done);
        if (done) tunnelVisionOrder(tunnelVisionShown.filter((u) => u !== uuid).concat(uuid));
        // Finishing the last open task ends the session, as the window's × does.
        if (selected) deselect();   // the board behind stays as it was
        if (done && tunnelVisionShown.filter((u) => nodeOf(u)).every(tunnelVisionDone)) {
          closeTunnel();
          tunnelVisionRemember([], false);   // a finished session leaves nothing to pick back up
        }
      });
      // Plain text, not a <label>: only the box itself ticks the task.
      const label = document.createElement("span");
      label.className = "tunnelVisionDesc";
      const btns = document.createElement("div");
      btns.className = "tunnelVisionCardBtns";
      btns.append(
        tunnelVisionCardBtn("↑", "tunnelVisionUp", "Move up", () => tunnelVisionMove(uuid, -1)),
        tunnelVisionCardBtn("↓", "tunnelVisionDown", "Move down", () => tunnelVisionMove(uuid, 1)),
        tunnelVisionCardBtn("×", "tunnelVisionRemove", "Take off the screen (the task stays on the board)", () => tunnelVisionRemove(uuid)));
      const head = document.createElement("div");
      head.className = "tunnelVisionHead";
      head.append(box, label, btns);

      const perm = document.createElement("div");
      perm.className = "tunnelVisionPerm";
      perm.append(tunnelVisionNoteLabel("Permanent note"), tunnelVisionNoteBox(uuid, "details", "Permanent note for this task"));

      const notes = document.createElement("div");
      notes.className = "tunnelVisionNotes";
      const pin = document.createElement("input");
      pin.type = "checkbox";
      pin.className = "tunnelVisionPin checkbox checkbox-xs";
      pin.addEventListener("change", () => setPinned(uuid, pin.checked, { select: null }));
      const pinLabel = document.createElement("label");
      pinLabel.className = "flex items-center gap-1.5 ml-auto text-[11.5px] text-[var(--ui-soft)] cursor-pointer";
      pinLabel.append(pin, " list in notes panel");
      const notesHead = document.createElement("div");
      notesHead.className = "flex items-center gap-2.5";
      notesHead.append(tunnelVisionNoteLabel("Notes"), pinLabel);
      notes.append(notesHead, tunnelVisionNoteBox(uuid, "notes", "Notes for this task"));

      li.append(head, perm, notes);
      list.append(li);
    });
    drawTunnel();
  }

  function tunnelVisionCardBtn(text, cls, title, onClick) {
    const b = document.createElement("button");
    b.type = "button";
    b.className = cls + " btn btn-sm btn-square";
    b.textContent = text;
    b.title = title;
    b.setAttribute("aria-label", title);
    b.addEventListener("click", onClick);
    return b;
  }

  // Sets the screen's order, which is the remembered pick order from then on.
  function tunnelVisionOrder(pick) {
    tunnelVisionShown = pick;
    tunnelVisionRemember(pick, true);
    drawTunnel();
  }

  const tunnelVisionDone = (uuid) => { const n = nodeOf(uuid); return !!(n && n.done); };
  // Open tasks first, then completed ones, each keeping its own order.
  const tunnelVisionSorted = (pick) => pick.filter((u) => !tunnelVisionDone(u)).concat(pick.filter(tunnelVisionDone));

  // A card moves only among cards of its own kind, open or completed.
  function tunnelVisionMove(uuid, step) {
    const i = tunnelVisionShown.indexOf(uuid), j = i + step;
    if (i === -1 || j < 0 || j >= tunnelVisionShown.length) return;
    if (tunnelVisionDone(tunnelVisionShown[j]) !== tunnelVisionDone(uuid)) return;
    const next = tunnelVisionShown.slice();
    next[i] = next[j];
    next[j] = uuid;
    tunnelVisionOrder(next);
  }

  function tunnelVisionRemove(uuid) {
    const li = $("tunnelVisionList").querySelector(`li[data-uuid="${CSS.escape(uuid)}"]`);
    if (li) {
      if (li.contains(document.activeElement)) document.activeElement.blur();   // saves a notes edit
      li.remove();
    }
    const next = tunnelVisionShown.filter((u) => u !== uuid);
    if (!next.length) { tunnelVisionShown = next; closeTunnel(); return; }
    tunnelVisionOrder(next);
  }

  /* --- the scratchpad --- */

  const tunnelVisionStamp = (d) => {
    const p = (x) => String(x).padStart(2, "0");
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate())
         + " " + p(d.getHours()) + ":" + p(d.getMinutes());
  };

  // Turns the scratchpad's text into a new temporary task on the board.
  function saveScratchpad() {
    const area = $("tunnelVisionPadText");
    const text = area.value.replace(/\s+$/, "");
    if (!text.trim()) return;
    pushHistory();
    const data = JSON.parse(serialize());
    data.nodes.push({ uuid: newUuid(), description: "Scratchpad " + tunnelVisionStamp(new Date()),
                      notes: text, projectSpecific: true });
    if (!safeBuild(JSON.stringify(data, null, 2), { keepView: true, keepFilter: true, animate: true },
                   "saving the scratchpad")) return;
    setDirty(true);
    area.value = "";
    refreshScratchpad();
  }

  function refreshScratchpad() {
    $("tunnelVisionPadSave").disabled = !$("tunnelVisionPadText").value.trim();
  }

  $("tunnelVisionPadText").addEventListener("input", refreshScratchpad);
  $("tunnelVisionPadText").addEventListener("keydown", (e) => {
    const area = $("tunnelVisionPadText");
    if (continueChecklist(area, e) || toggleChecklistMarker(area, e)) { refreshScratchpad(); return; }
    if (e.key === "Escape") {
      e.stopPropagation();
      area.blur();
    } else if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      saveScratchpad();
    }
  });
  $("tunnelVisionPadSave").addEventListener("click", saveScratchpad);

  function tunnelVisionNoteLabel(text) {
    const s = document.createElement("span");
    s.className = "tunnelVisionNoteLabel";
    s.textContent = text;
    return s;
  }

  function drawTunnel() {
    if (!tunnelVisionShown) return;
    const sorted = tunnelVisionSorted(tunnelVisionShown);   // completed tasks always sink below open ones
    if (sorted.join() !== tunnelVisionShown.join()) { tunnelVisionShown = sorted; tunnelVisionRemember(sorted, true); }
    const list = $("tunnelVisionList");
    // Re-appended in pick order only when out of order, since moving a card
    // would take the cursor out of its notes box.
    const inDom = [...list.children].map((li) => li.dataset.uuid);
    const want = tunnelVisionShown.filter((u) => inDom.includes(u));
    if (want.join() !== inDom.join()) {
      want.forEach((u) => list.append(list.querySelector(`li[data-uuid="${CSS.escape(u)}"]`)));
    }
    const live = tunnelVisionShown.filter((u) => nodeOf(u));
    list.querySelectorAll("li").forEach((li) => {
      const at = live.indexOf(li.dataset.uuid);
      const done = tunnelVisionDone(li.dataset.uuid);
      li.querySelector(".tunnelVisionUp").disabled = at <= 0 || tunnelVisionDone(live[at - 1]) !== done;
      li.querySelector(".tunnelVisionDown").disabled = at === -1 || at === live.length - 1
        || tunnelVisionDone(live[at + 1]) !== done;
    });
    list.querySelectorAll("li").forEach((li) => {
      const n = nodeOf(li.dataset.uuid);
      if (!n) { li.hidden = true; return; }
      li.hidden = false;
      li.classList.toggle("done", !!n.done);
      li.querySelector("input[type=checkbox]").checked = !!n.done;
      li.querySelector(".tunnelVisionPin").checked = !!n.pinned;
      li.querySelector(".tunnelVisionDesc").textContent = n.description || "(untitled task)";
      li.querySelector(".tunnelVisionPerm").hidden = !n.details;
      li.querySelectorAll("textarea").forEach((area) => {
        if (document.activeElement === area) return;
        area.value = n[area.dataset.field] || "";
        area.style.height = "auto";
        area.style.height = area.scrollHeight + 2 + "px";
      });
    });
  }

  /* ---------- group Tunnel Vision ---------- */

  // A group the Task Card can narrow the board to: a real box holding tasks.
  const groupTunnelVisionPickable = (n) => !!n && !n.gate && !n.synthetic && !n.template && n.kids.length > 0;

  function openGroupTunnelVision(uuid) {
    if (!groupTunnelVisionPickable(nodeOf(uuid))) return;
    if (tunnelVisionPick) cancelTvPick();
    tunnelVisionRemember(tunnelVisionMemory().pick, false, uuid);
    prereqFor = null;
    groupTunnelVisionFor = uuid;
    safeBuild(serialize(), { keepView: true, keepFilter: true, animate: true }, "showing the group");
    fit();
  }

  function closeGroupTunnelVision() {
    if (!groupTunnelVisionFor) return;
    const keep = selected;
    groupTunnelVisionFor = null;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: keep, animate: true }, "showing the whole board");
    fit();
  }

  // Where every task lands on the whole board, so group Tunnel Vision can
  // keep its tasks in that left-to-right order with only the empty columns
  // closed up.
  function wholeBoardColumns(raw) {
    const keep = groupTunnelVisionFor;
    groupTunnelVisionFor = null;
    try {
      return new Map(layout(parse(raw)).nodes.map((n) => [n.uuid, n.layer || 0]));
    } finally {
      groupTunnelVisionFor = keep;
    }
  }

  // The nav's Tunnel Vision button names the group, and the board darkens.
  function refreshGroupTunnelVision() {
    const on = !!groupTunnelVisionFor, b = $("tunnel");
    boardClasses.toggle("groupTunnelVision", on);
    // the Next Up Band drops behind the boxes, into the darkened background
    $("view").insertBefore(gBand, on ? gGroups : $("gEdgesTop"));
    b.querySelector("span").textContent = on ? "Tunnel Vision: " + short(groupTunnelVisionFor) : "Tunnel Vision";
    b.classList.toggle("on", on || !!tunnelVisionPick);
    b.setAttribute("aria-pressed", String(on || !!tunnelVisionPick));
    b.title = on ? "Show the whole board again" : "Pick up to three tasks to work on with everything else blacked out";
  }

  $("tunnel").addEventListener("click", () => {
    if (groupTunnelVisionFor) closeGroupTunnelVision();
    else if (tunnelVisionPick) cancelTvPick();
    else beginTvPick();
  });
  $("tunnelStart").addEventListener("click", startTunnel);
  $("groupTunnelVisionClose").addEventListener("click", closeGroupTunnelVision);
  $("taskCardTunnelVision").addEventListener("click", () => {
    if (selected && groupTunnelVisionPickable(nodeOf(selected))) openGroupTunnelVision(selected);
    else tunnelVisionFromTaskCard();
  });
  $("taskCardAddPrerequisite").addEventListener("click", () => { if (selected) beginLink(selected, "in"); });
  $("taskCardAddDependent").addEventListener("click", () => { if (selected) beginLink(selected, "out"); });
  // The Task Card's rank buttons pick the same way a box's ← and → do.
  [["taskCardRankHigher", "after"], ["taskCardRankLower", "before"]].forEach(([id, side]) => {
    $(id).addEventListener("click", () => {
      if (!selected) return;
      const uuid = selected;
      deselect();
      beginRankPick(uuid, side);
    });
  });
  // The × button's form closes the dialog, and closeTunnel catches up on
  // "close". Escape is left to the page's own Escape handling, innermost first.
  $("tunnelVisionScreen").addEventListener("close", closeTunnel);
  $("tunnelVisionScreen").addEventListener("cancel", (e) => e.preventDefault());

  function setProjectSpecific(uuid, value) {
    const n = nodeOf(uuid);
    if (!n || n.pSpec === value) return;
    pushHistory();
    n.pSpec = value;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: false },
              "marking a task temporary");
    setDirty(true);
  }

  function drawProjectSpecific(n) {
    const b = $("taskCardTemporary");
    // a template's copies are always temporary, so it has nothing to toggle
    b.hidden = !!n.template;
    b.setAttribute("aria-pressed", String(n.pSpec));
    b.title = n.pSpec ? "Belongs to this job only — click to keep it job to job"
                      : "Mark as belonging to this job only";
    // Clicking here blurs the description, which saves it; note where the
    // caret was first so typing can pick up again once the toggle lands.
    b.onmousedown = () => {
      const box = $("insTitle");
      b.resume = document.activeElement === box
        ? [box.selectionStart, box.selectionEnd] : null;
    };
    b.onclick = () => {
      const resume = b.resume;
      b.resume = null;
      setProjectSpecific(n.uuid, !n.pSpec);
      if (!resume) return;
      const box = $("insTitle");
      box.focus();
      box.setSelectionRange(Math.min(resume[0], box.value.length),
                            Math.min(resume[1], box.value.length));
    };
  }

  // The big box beside the description: status at a glance, one click to flip it.
  function drawDone(n) {
    const cb = $("insDone");
    cb.checked = n.gate ? n.passed : n.done;
    cb.disabled = n.gate || n.groupDone;     // nothing to toggle: the gate or the contents decide
    cb.title = n.gate
      ? "A gate clears itself once nothing it waits on is outstanding"
      : n.groupDone
        ? "Finished because everything inside this box is — reopen one of those to reopen this"
        : n.done
          ? "Reopen this task"
          : (n.kids.length ? "Mark complete — closes the box and hides what's inside"
                           : "Mark this task complete");
    cb.onchange = () => setDone(n.uuid, cb.checked, true);
  }

  function drawType(n) {
    const box = $("insType");
    box.textContent = "";
    const seg = document.createElement("span");
    seg.className = "join";
    [["task", false], ["gate", true]].forEach(([label, isGate]) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "btn btn-xs join-item";
      b.dataset.kind = label;
      b.textContent = label;
      b.setAttribute("aria-pressed", String(n.gate === isGate));
      b.title = isGate ? "A milestone — drawn as a circle, carries no effort" : "Ordinary task";
      b.addEventListener("click", () => setGate(n.uuid, isGate));
      seg.appendChild(b);
    });
    box.appendChild(seg);
  }

  function setMoreMenu(open) {
    $("moreMenu").hidden = !open;
    $("insMore").setAttribute("aria-expanded", String(!!open));
  }

  $("insMore").addEventListener("click", (e) => {
    e.stopPropagation();
    const open = $("moreMenu").hidden;
    setSnoozeRow(false);
    setMoreMenu(open);
  });
  $("moreMenu").addEventListener("click", (e) => e.stopPropagation());
  document.addEventListener("click", () => setMoreMenu(false));

  $("moreDetails").addEventListener("click", () => {
    setMoreMenu(false);
    const n = selected && nodeOf(selected);
    if (!n) return;
    drawDetails(n, true);
    const box = $("insDetails");
    box.focus();
    box.scrollIntoView({ block: "nearest" });
  });

  /* ---------- nesting ---------- */

  let nesting = null;    // uuid of the task waiting to be dropped into a box

  // Shared by the picker (nestProblem) and the card-drag gesture below —
  // both ask "can `kid` go inside `box`?" against the same rules.
  function dropProblem(kid, box) {
    if (!kid) return "not nesting";
    if (box === kid) return "a task can't hold itself.";
    const b = G.allById.get(box);
    const n = G.allById.get(kid);
    if (!b || !n) return "that task isn't here any more.";
    if (b.gate || n.gate) return "gates can't nest.";
    if (b.groupSelf) return short(box) + " is already inside a box, and nesting only goes one level.";
    if (n.kids.length) return short(kid) + " holds tasks of its own, and nesting only goes one level.";
    return null;
  }

  function nestProblem(box) { return dropProblem(nesting, box); }

  function beginNest(uuid) {
    if (linking) cancelLink();
    if (duping) cancelDupe();
    nesting = uuid;
    boardClasses.add("linking");
    $("linkbar").classList.add("show");
    const box = $("linkNew");
    box.placeholder = "Search for a box, or name a new one";
    box.value = "";
    clearNestHits();
    $("linkMsg").innerHTML = "Pick the task that should <b>hold</b> "
      + esc(G.allById.get(uuid).description);
    const n = G.byId.get(uuid);
    if (n && n.node) n.node.classList.add("armed");
    box.focus();
  }

  function cancelNest() {
    if (!nesting) return;
    nesting = null;
    boardClasses.remove("linking");
    $("linkbar").classList.remove("show");
    $("linkNew").placeholder = "…or type a new task name";
    clearNestHits();
    G.nodes.forEach((x) => x.node.classList.remove("target", "blocked", "armed"));
  }

  /* ---------- drag to regroup ---------- */

  // A lighter-weight sibling of the nesting picker above: same drop rules
  // (dropProblem), same target/blocked highlight classes, but driven by the
  // pointer instead of a click-to-arm, click-to-drop sequence.
  let cardDrag = null;   // { uuid, startX, startY, baseX, baseY, moved, overNode, overValid }

  function dragEligible(n) {
    return !!n && !n.gate && !n.synthetic && !n.kids.length;
  }

  function beginCardDrag(uuid, e) {
    const n = G.byId.get(uuid);
    if (!n || !n.node) return;
    cardDrag = {
      uuid, startX: e.clientX, startY: e.clientY, baseX: n.x, baseY: n.y,
      moved: false, overNode: null, overValid: false
    };
    window.addEventListener("pointermove", onCardDragMove);
    window.addEventListener("pointerup", onCardDragUp);
  }

  function previewCardDrop(uuid) {
    if (!cardDrag || !cardDrag.moved) return;
    G.nodes.forEach((x) => x.node.classList.remove("target", "blocked"));
    cardDrag.overNode = uuid || null;
    cardDrag.overValid = false;
    if (!uuid || uuid === cardDrag.uuid) return;
    const why = dropProblem(cardDrag.uuid, uuid);
    const on = G.byId.get(uuid);
    if (on) on.node.classList.add(why ? "blocked" : "target");
    cardDrag.overValid = !why;
  }

  function onCardDragMove(e) {
    if (!cardDrag) return;
    const dx = e.clientX - cardDrag.startX, dy = e.clientY - cardDrag.startY;
    if (!cardDrag.moved) {
      if (Math.abs(dx) + Math.abs(dy) <= 4) return;
      cardDrag.moved = true;
      dragged = true;
      boardClasses.add("carddrag");
      const n = G.byId.get(cardDrag.uuid);
      if (n && n.node) { n.node.classList.add("carddrag"); n.node.style.pointerEvents = "none"; }
    }
    const n = G.byId.get(cardDrag.uuid);
    if (n && n.node) {
      placeNode(n, cardDrag.baseX + dx / tf.k, cardDrag.baseY + dy / tf.k);
    }
  }

  // Puts the dragged card back exactly where it was and drops all the
  // drag-only state; a caller that wants to keep the new group calls
  // setGroup itself right after, so the structural-edit glide takes over
  // from this reset position instead of from wherever the pointer let go.
  function endCardDrag(uuid) {
    window.removeEventListener("pointermove", onCardDragMove);
    window.removeEventListener("pointerup", onCardDragUp);
    boardClasses.remove("carddrag");
    G.nodes.forEach((x) => x.node.classList.remove("target", "blocked"));
    const n = G.byId.get(uuid);
    if (n && n.node) {
      n.node.classList.remove("carddrag");
      n.node.style.pointerEvents = "";
      placeNode(n, n.x, n.y);
    }
  }

  function cancelCardDrag() {
    if (!cardDrag) return;
    const uuid = cardDrag.uuid;
    cardDrag = null;
    endCardDrag(uuid);
  }

  function onCardDragUp() {
    if (!cardDrag) return;
    const { uuid, moved, overNode, overValid } = cardDrag;
    cardDrag = null;
    endCardDrag(uuid);
    if (!moved) return;                        // a plain click — its own handler opens the flyout
    if (!overNode) setGroup(uuid, null);        // dropped on empty canvas
    else if (overValid) setGroup(uuid, overNode);
    // else: dropped on a target that wouldn't accept it — leave it as it was
  }

  /* ---------- duplicating into groups ---------- */

  let duping = null;      // uuid of the task waiting to be duplicated into a box
  let dupePicks = [];     // uuids of the boxes picked so far, in pick order

  // Only an existing box can be picked — this doesn't make a new one on the
  // fly the way Nesting does.
  function dupeProblem(box) {
    if (!duping) return "not duplicating";
    if (box === duping) return "a task can't duplicate into itself.";
    const b = G.allById.get(box);
    if (!b) return "that task isn't here any more.";
    if (!b.kids.length) return "only an existing group can be picked here.";
    if (dupePicks.includes(box)) return "already picked.";
    return null;
  }

  function beginDupe(uuid) {
    if (linking) cancelLink();
    if (nesting) cancelNest();
    duping = uuid;
    dupePicks = [];
    boardClasses.add("linking");
    $("linkbar").classList.add("show");
    $("linkCreate").hidden = true;
    $("dupeConfirm").hidden = false;
    const box = $("linkNew");
    box.placeholder = "Search for a group to duplicate into";
    box.value = "";
    clearNestHits();
    drawDupePicks();
    drawDupePrompt();
    const n = G.byId.get(uuid);
    if (n && n.node) n.node.classList.add("armed");
    box.focus();
  }

  function cancelDupe() {
    if (!duping) return;
    const n = G.byId.get(duping);
    duping = null;
    dupePicks = [];
    boardClasses.remove("linking");
    $("linkbar").classList.remove("show");
    $("linkNew").placeholder = "…or type a new task name";
    $("linkCreate").hidden = false;
    $("dupeConfirm").hidden = true;
    clearNestHits();
    drawDupePicks();
    if (n && n.node) n.node.classList.remove("armed");
    G.nodes.forEach((x) => x.node.classList.remove("target", "blocked", "armed"));
  }

  function drawDupePrompt(why) {
    const who = esc(G.allById.get(duping).description);
    const base = dupePicks.length
      ? "Pick another group for " + who + ", or Duplicate to finish."
      : "Pick a group to duplicate " + who + " into, or Duplicate to copy it in place.";
    $("linkMsg").innerHTML = base + (why ? ' <span class="why">— ' + esc(why) + "</span>" : "");
  }

  function previewDupe(uuid) {
    if (!duping) return;
    G.nodes.forEach((n) => n.node.classList.remove("target", "blocked"));
    if (!uuid) { drawDupePrompt(); return; }
    const why = dupeProblem(uuid);
    const on = G.byId.get(uuid);          // a search hit may be off the canvas
    if (on) on.node.classList.add(why ? "blocked" : "target");
    drawDupePrompt(why);
  }

  function drawDupePicks() {
    const box = $("dupePicks");
    box.textContent = "";
    box.hidden = !duping;
    if (!duping) return;
    dupePicks.forEach((uuid) => {
      const chip = document.createElement("span");
      chip.className = "dupepick";
      const nm = document.createElement("span");
      nm.textContent = short(uuid);
      chip.appendChild(nm);
      const x = document.createElement("button");
      x.type = "button";
      x.className = "cut";
      x.textContent = "×";
      x.title = "Remove this group";
      x.setAttribute("aria-label", "Remove " + nm.textContent + " from the pick list");
      x.addEventListener("click", () => removeDupePick(uuid));
      chip.appendChild(x);
      box.appendChild(chip);
    });
    $("dupeConfirm").textContent = dupePicks.length
      ? "Duplicate into " + plural(dupePicks.length, "group")
      : "Duplicate";
  }

  function chooseDupe(uuid) {
    const why = dupeProblem(uuid);
    if (why) { drawDupePrompt(why); return; }
    dupePicks.push(uuid);
    $("linkNew").value = "";
    drawNestHits();
    drawDupePicks();
    previewDupe(null);
    $("linkNew").focus();
  }

  function removeDupePick(uuid) {
    dupePicks = dupePicks.filter((x) => x !== uuid);
    drawDupePicks();
    drawNestHits();
    $("linkNew").focus();
  }

  function confirmDupe() {
    if (!duping) return;
    const groups = dupePicks.slice();
    cancelDupe();
    duplicateNode(groups);
  }

  /* --- picking a task by name instead of hunting for it on the canvas ---
     Shared by all three pick modes: nesting looks for the box to go inside,
     linking looks for the task at the other end, duping looks for a box to
     copy into. Only the eligibility test differs. --- */

  const NEST_HITS = 12;
  let nestHits = [];     // hit descriptors currently listed: {kind:"task",uuid} or {kind:"tag",tag}
  let nestPick = -1;     // keyboard highlight, -1 = none

  const picking = () => (nesting ? "nest" : (linking ? "link" : (duping ? "dupe" : null)));
  const pickProblem = (uuid) => (nesting ? nestProblem(uuid) : (linking ? linkProblem(uuid) : dupeProblem(uuid)));

  // A picker hit is either a task ({kind:"task", uuid}) or — only when
  // linking a task or gate's In side — a tag ({kind:"tag", tag, count}).
  const pickPreview = (hit) => {
    if (!hit) {
      if (nesting) previewNest(null);
      else if (linking) previewTarget(null);
      else if (duping) previewDupe(null);
      return;
    }
    if (hit.kind === "tag") { previewTagHit(hit); return; }
    if (nesting) previewNest(hit.uuid);
    else if (linking) previewTarget(hit.uuid);
    else previewDupe(hit.uuid);
  };
  const pickChoose = (hit) => {
    if (hit.kind === "tag") { chooseTagLink(hit.tag); return; }
    if (nesting) completeNest(hit.uuid);
    else if (linking) completeLink(hit.uuid);
    else chooseDupe(hit.uuid);
  };

  // Tags currently linked into `uuid` (lower-cased, for case-insensitive
  // duplicate checks) — a tag already picked isn't offered again.
  function linkedTagsInto(uuid) {
    const set = new Set();
    G.allEdges.forEach((e) => { if (e.fromTag !== undefined && e.to === uuid) set.add(e.fromTag.toLowerCase()); });
    return set;
  }

  function tagCountAll(tag) {
    return G.allNodes.filter((n) => (n.tags || []).includes(tag)).length;
  }

  const TAG_HITS = 8;

  // Matching tags for the in/out search bar — only offered on a task or
  // gate's In side (section 6, "Tag-based links"). Existing tags that match
  // the query come first; typing text that names no existing tag offers
  // creating a new one, the same way an unmatched task name offers Create.
  function tagHitsFor(q) {
    if (!linking || linking.side !== "in") return [];
    const already = linkedTagsInto(linking.uuid);
    const catalog = tagCatalog();
    const matches = catalog.filter((t) => !already.has(t.toLowerCase()) && t.toLowerCase().indexOf(q) !== -1)
      .slice(0, TAG_HITS)
      .map((t) => ({ kind: "tag", tag: t, count: tagCountAll(t) }));
    const raw = $("linkNew").value.trim();
    const exact = catalog.some((t) => t.toLowerCase() === q);
    if (raw && !exact && !already.has(raw.toLowerCase())) {
      matches.push({ kind: "tag", tag: raw, count: tagCountAll(raw), isNew: true });
    }
    return matches;
  }

  function previewTagHit(hit) {
    G.nodes.forEach((n) => n.node.classList.remove("target", "blocked"));
    const tagged = new Set(G.allNodes.filter((n) => (n.tags || []).includes(hit.tag)).map((n) => n.uuid));
    G.nodes.forEach((n) => { if (tagged.has(n.uuid)) n.node.classList.add("target"); });
    const who = esc(G.byId.get(linking.uuid).description);
    const extra = hit.isNew
      ? "no task carries this tag yet — it applies once one does"
      : plural(hit.count, "task") + " carry it now";
    $("linkMsg").innerHTML = "Add every task tagged <b>" + esc(hit.tag) + "</b> as a prerequisite of "
      + who + ' <span class="why">— ' + extra + "</span>";
  }

  function chooseTagLink(tag) {
    if (!linking || linking.side !== "in") return;
    const to = linking.uuid;
    const dup = G.allEdges.some((e) => e.fromTag && e.fromTag.toLowerCase() === tag.toLowerCase() && e.to === to);
    if (dup) { $("linkMsg").innerHTML = '<span class="why">That tag-link already exists.</span>'; return; }
    cancelLink();
    pushHistory();
    const data = JSON.parse(serialize());
    const edge = { fromTag: tag, to: to };
    if (!permanentMode) edge.temp = true;
    data.edges.push(edge);
    build(JSON.stringify(data, null, 2), { keepView: true, keepFilter: true, select: to, animate: true });
    setDirty(true);
    note("Linked tag “" + tag + "” → " + short(to) + (permanentMode ? " (permanent)." : "."));
  }

  function clearNestHits() {
    nestHits = [];
    nestPick = -1;
    const box = $("linkHits");
    box.textContent = "";
    box.hidden = true;
  }

  // description with the matched run marked, so it's clear why a row is here
  function markMatch(text, q) {
    const frag = document.createDocumentFragment();
    const at = text.toLowerCase().indexOf(q);
    if (at === -1 || !q) { frag.appendChild(document.createTextNode(text)); return frag; }
    frag.appendChild(document.createTextNode(text.slice(0, at)));
    const hit = document.createElement("b");
    hit.textContent = text.slice(at, at + q.length);
    frag.appendChild(hit);
    frag.appendChild(document.createTextNode(text.slice(at + q.length)));
    return frag;
  }

  function drawNestHits() {
    if (!picking()) { clearNestHits(); return; }
    const box = $("linkHits");
    const q = $("linkNew").value.trim().toLowerCase();
    box.textContent = "";
    nestHits = [];
    nestPick = -1;
    if (!q) { box.hidden = true; return; }
    box.hidden = false;

    const anchor = nesting || duping || (linking && linking.uuid);
    let blocked = 0, over = 0;
    const found = [];
    G.allNodes.forEach((n) => {
      if ((n.description || "").toLowerCase().indexOf(q) === -1) return;
      if (n.uuid === anchor) return;
      if (pickProblem(n.uuid)) { blocked++; return; }
      if (found.length < NEST_HITS) found.push(n);
      else over++;
    });
    const tagHits = tagHitsFor(q);

    if (!found.length && !tagHits.length) {
      const li = document.createElement("li");
      li.className = "none";
      const q0 = "“" + $("linkNew").value.trim() + "”";
      li.textContent = duping
        ? (blocked ? "No group matching " + q0 + " is free to duplicate into."
                   : "No group matches " + q0 + ".")
        : blocked
        ? (nesting ? "No task matching " + q0 + " can hold this one."
                   : "Nothing matching " + q0 + " can be linked here — hover one on the "
                     + "canvas to see why.")
        : "Nothing matches " + q0 + " — Create makes a new "
          + (nesting ? "box." : "task.");
      box.appendChild(li);
      return;
    }

    found.forEach((n) => {
      const li = document.createElement("li");
      li.setAttribute("role", "option");
      li.setAttribute("aria-selected", "false");
      const nm = document.createElement("span");
      nm.className = "nm";
      nm.appendChild(markMatch(n.description || n.uuid, q));
      li.appendChild(nm);

      const marks = [];
      if ((nesting || duping) && n.kids.length) marks.push("holds " + n.kids.length);
      if (linking && n.gate) marks.push("gate");
      if (n.done) marks.push("done");
      if (!onCanvas(n.uuid)) marks.push("hidden");
      if (marks.length) {
        const m = document.createElement("span");
        m.className = "meta";
        m.textContent = marks.join(" · ");
        li.appendChild(m);
      }

      const hit = { kind: "task", uuid: n.uuid };
      li.addEventListener("mousedown", (ev) => ev.preventDefault());   // keep focus in the field
      li.addEventListener("click", () => pickChoose(hit));
      li.addEventListener("mouseenter", () => pickPreview(hit));
      box.appendChild(li);
      nestHits.push(hit);
    });

    if (over) {
      const li = document.createElement("li");
      li.className = "none";
      li.textContent = over + " more match — keep typing to narrow it down.";
      box.appendChild(li);
    }

    tagHits.forEach((hit) => {
      const li = document.createElement("li");
      li.setAttribute("role", "option");
      li.setAttribute("aria-selected", "false");
      li.className = "tagoption";
      const nm = document.createElement("span");
      nm.className = "nm";
      const lbl = document.createElement("b");
      lbl.textContent = "Tag: ";
      nm.appendChild(lbl);
      nm.appendChild(markMatch(hit.tag, hit.isNew ? "" : q));
      li.appendChild(nm);
      const m = document.createElement("span");
      m.className = "meta";
      m.textContent = hit.isNew ? "new tag" : plural(hit.count, "task");
      li.appendChild(m);

      li.addEventListener("mousedown", (ev) => ev.preventDefault());
      li.addEventListener("click", () => pickChoose(hit));
      li.addEventListener("mouseenter", () => pickPreview(hit));
      box.appendChild(li);
      nestHits.push(hit);
    });
  }

  function moveNestPick(step) {
    if (!nestHits.length) return;
    nestPick = nestPick < 0
      ? (step > 0 ? 0 : nestHits.length - 1)
      : (nestPick + step + nestHits.length) % nestHits.length;
    const rows = [...$("linkHits").querySelectorAll('li[role="option"]')];
    rows.forEach((li, i) => li.setAttribute("aria-selected", String(i === nestPick)));
    if (rows[nestPick]) rows[nestPick].scrollIntoView({ block: "nearest" });
    pickPreview(nestHits[nestPick]);
  }

  function previewNest(uuid) {
    if (!nesting) return;
    G.nodes.forEach((n) => n.node.classList.remove("target", "blocked"));
    const who = esc(G.allById.get(nesting).description);
    if (!uuid || uuid === nesting) {
      $("linkMsg").innerHTML = "Pick the task that should <b>hold</b> " + who;
      return;
    }
    const why = nestProblem(uuid);
    const on = G.byId.get(uuid);          // a search hit may be off the canvas
    if (on) on.node.classList.add(why ? "blocked" : "target");
    $("linkMsg").innerHTML = "Pick the task that should <b>hold</b> " + who
      + (why ? ' <span class="why">— ' + esc(why) + "</span>" : "");
  }

  // Naming a task while picking a box makes the box: the commonest reason to
  // want one is that it doesn't exist yet.
  function createBoxFor() {
    const text = $("linkNew").value.replace(/\s+/g, " ").trim();
    if (!text) { $("linkNew").focus(); return; }
    const kid = nesting;
    const n = G.allById.get(kid);
    if (!n) { cancelNest(); return; }
    if (n.kids.length) {
      $("linkMsg").innerHTML = '<span class="why">'
        + esc(short(kid) + " holds tasks of its own, and nesting only goes one level.")
        + "</span>";
      return;
    }
    cancelNest();
    pushHistory();
    const id = newUuid();
    const fresh = stampMode({ uuid: id, description: text });

    const data = JSON.parse(serialize());
    data.nodes.push(fresh);
    const moved = data.nodes.find((x) => x.uuid === kid);
    if (moved) moved.group = id;
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id, animate: true },
                   "making a box")) return;
    setDirty(true);
    if (G.byId.has(id)) centreOn(G.byId.get(id));
    note("Made " + short(id) + " and put " + short(kid) + " inside it.");
  }

  // The link bar serves all three pick modes; the name field means whichever
  // is live. Duplicating into groups only offers existing boxes, so there is
  // nothing to name.
  function createNamed() {
    if (duping) return;
    if (nesting) { createBoxFor(); return; }
    createLinked();
  }

  function completeNest(box) {
    const why = nestProblem(box);
    if (why) { $("linkMsg").innerHTML = '<span class="why">' + esc(why) + "</span>"; return; }
    const kid = nesting;
    cancelNest();
    setGroup(kid, box);
  }

  function setGroup(uuid, group) {
    const n = G.allById.get(uuid);
    if (!n || n.groupSelf === group) return;
    pushHistory();
    n.groupSelf = group;
    if (!safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: true },
                   group ? "nesting a task" : "moving a task out")) return;
    setDirty(true);
    note(group ? "Put " + short(uuid) + " inside " + short(group) + "."
                : "Moved " + short(uuid) + " out of its box.");
  }

  // Make a task straight into a box, the way a port makes one on a link.
  function addNested(box) {
    const text = ($("nestNew").value || "").replace(/\s+/g, " ").trim();
    if (!text) { $("nestNew").focus(); return; }
    const b = G.allById.get(box);
    if (!b) return;
    pushHistory();
    const id = newUuid();
    const fresh = stampMode({ uuid: id, description: text, group: box });
    const data = JSON.parse(serialize());
    data.nodes.push(fresh);
    if (!safeBuild(JSON.stringify(data, null, 2),
                   { keepView: true, keepFilter: true, select: id, animate: true },
                   "adding a nested task")) return;
    setDirty(true);
    note("Added " + short(id) + " inside " + short(box) + ".");
  }

  function drawNest(n) {
    const box = $("insNest");
    box.textContent = "";
    if (n.gate) {
      const s = document.createElement("span");
      s.className = "hint";
      s.textContent = "gates don't nest";
      box.appendChild(s);
      return;
    }

    const row = document.createElement("div");
    row.className = "row wrap";
    const btn = (label, title, fn) => {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "btn btn-xs";
      b.textContent = label;
      b.title = title;
      b.addEventListener("click", fn);
      row.appendChild(b);
      return b;
    };

    if (n.groupSelf) {
      const groupName = (G.allById.get(n.groupSelf) || {}).description;
      const who = document.createElement("div");
      who.className = "hint";
      who.style.marginBottom = "5px";
      who.appendChild(document.createTextNode("inside " + groupName));
      const rm = document.createElement("button");
      rm.type = "button";
      rm.className = "cut";
      rm.textContent = "×";
      rm.title = "Take this task out of the box holding it";
      rm.setAttribute("aria-label", "Remove from " + groupName);
      rm.addEventListener("click", () => setGroup(n.uuid, null));
      who.appendChild(rm);
      if (n.tgroup) who.appendChild(document.createTextNode(" — drawn under " + n.tgroup + " for now"));
      box.appendChild(who);
      btn("Reassign…", "Put this task inside a different box — click, then pick the box",
          () => beginNest(n.uuid));
    } else if (n.kids.length) {
      const who = document.createElement("div");
      who.className = "hint";
      who.style.marginBottom = "5px";
      who.textContent = "holds " + plural(n.kids.length, "task")
        + (n.collapsed ? " — closed" : "");
      box.appendChild(who);
    } else {
      btn("Nest inside…", "Put this task inside another one — click, then pick the box",
          () => beginNest(n.uuid));
    }

    if (!n.group) {
      const add = document.createElement("span");
      add.className = "nestadd";
      const inp = document.createElement("input");
      inp.type = "text";
      inp.className = "input input-xs";
      inp.id = "nestNew";
      inp.placeholder = "name a task to put inside";
      inp.spellcheck = false;
      inp.autocomplete = "off";
      inp.addEventListener("keydown", (ev) => {
        ev.stopPropagation();
        if (ev.key === "Enter") { ev.preventDefault(); addNested(n.uuid); }
      });
      add.appendChild(inp);
      const go = document.createElement("button");
      go.type = "button";
      go.className = "btn btn-xs";
      go.textContent = "Add";
      go.title = "Create this task inside the box";
      go.addEventListener("click", () => addNested(n.uuid));
      add.appendChild(go);
      row.appendChild(add);
    }
    box.appendChild(row);
  }

  function setGate(uuid, value) {
    const n = nodeOf(uuid);
    if (!n || n.gate === value) return;
    pushHistory();
    n.gate = value;
    if (value) { n.done = n.doneSelf = false; n.span = 1; unrank(n); }   // gates carry none of these
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid, animate: true },
              "changing task type");
    setDirty(true);
  }

  // Every tag any task in the file currently carries, so a task can pick up
  // one already in use without retyping it.
  function tagCatalog() {
    const seen = new Set();
    const out = [];
    if (G) G.allNodes.concat(G.templates).forEach((n) => (n.tags || []).forEach((t) => {
      if (!seen.has(t)) { seen.add(t); out.push(t); }
    }));
    return out.sort((a, b) => a.localeCompare(b));
  }

  function setTags(uuid, tags) {
    const n = nodeOf(uuid);
    if (!n) return;
    pushHistory();
    n.tags = tags;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: uuid }, "changing tags");
    setDirty(true);
  }

  function addTag(uuid, tag) {
    const n = nodeOf(uuid);
    if (!n) return;
    const t = String(tag).replace(/\s+/g, " ").trim();
    if (!t || n.tags.includes(t)) return;
    setTags(uuid, n.tags.concat([t]));
  }

  function removeTag(uuid, tag) {
    const n = nodeOf(uuid);
    if (!n) return;
    setTags(uuid, n.tags.filter((t) => t !== tag));
  }

  function drawTags(n) {
    const box = $("insTags");
    box.textContent = "";
    if (n.gate) {
      const hint = document.createElement("span");
      hint.className = "hint";
      hint.textContent = "not used for gates";
      box.appendChild(hint);
      return;
    }

    // Only the task's own tags live here; the rest of the file's tags wait
    // behind the + in the tag picker.
    const chips = document.createElement("div");
    chips.className = "tagchips";
    n.tags.forEach((t) => {
      const chip = document.createElement("span");
      chip.className = "tagchip";
      const nm = document.createElement("span");
      nm.textContent = t;
      chip.appendChild(nm);
      const re = document.createElement("button");
      re.type = "button";
      re.className = "cut";
      re.textContent = "↻";
      re.title = "Reactivate: reopen every task tagged " + t + " and everything after them";
      re.setAttribute("aria-label", "Reactivate tag " + t);
      re.addEventListener("click", () => reactivate({ tag: t }, "tag “" + t + "”"));
      chip.appendChild(re);
      const x = document.createElement("button");
      x.type = "button";
      x.className = "cut";
      x.textContent = "×";
      x.title = "Remove this tag";
      x.setAttribute("aria-label", "Remove tag " + t);
      x.addEventListener("click", () => removeTag(n.uuid, t));
      chip.appendChild(x);
      chips.appendChild(chip);
    });
    const plus = document.createElement("button");
    plus.type = "button";
    plus.className = "addtag btn btn-xs btn-circle";
    plus.textContent = "+";
    plus.title = "Pick tags for this task";
    plus.setAttribute("aria-label", "Pick tags");
    plus.addEventListener("click", () => openTagPicker(n.uuid));
    chips.appendChild(plus);
    box.appendChild(chips);

    // every rebuild redraws the flyout; keep an open picker in step with it
    if (tagPickFor === n.uuid) drawTagPicker();
    else if (tagPickFor) closeTagPicker();
  }

  /* ---------- tag picker ---------- */

  let tagPickFor = null;    // uuid whose tags the picker is editing
  let tagPickSeen = new Set();  // every tag listed since it opened, so one toggled off stays to toggle back

  function openTagPicker(uuid) {
    tagPickFor = uuid;
    tagPickSeen = new Set();
    $("tagPickNew").value = "";
    drawTagPicker();
    const dlg = $("tagPicker");
    if (!dlg.open) dlg.showModal();
    $("tagPickNew").focus();
  }

  function closeTagPicker() {
    tagPickFor = null;
    const dlg = $("tagPicker");
    if (dlg.open) dlg.close();
  }

  function drawTagPicker() {
    const n = tagPickFor && nodeOf(tagPickFor);
    if (!n || n.gate) { closeTagPicker(); return; }
    $("tagPickFor").textContent = n.description;
    const list = $("tagPickList");
    list.textContent = "";
    tagCatalog().forEach((t) => tagPickSeen.add(t));
    const all = [...tagPickSeen].sort((a, b) => a.localeCompare(b));
    if (!all.length) {
      const hint = document.createElement("span");
      hint.className = "hint";
      hint.textContent = "No tags in this file yet — type one below.";
      list.appendChild(hint);
      return;
    }
    all.forEach((t) => {
      const on = n.tags.includes(t);
      const b = document.createElement("button");
      b.type = "button";
      b.className = "btn btn-xs rounded-full";
      b.textContent = t;
      b.setAttribute("aria-pressed", String(on));
      b.title = on ? "Remove this tag from the task" : "Add this tag to the task";
      b.addEventListener("click", () => {
        if (on) removeTag(n.uuid, t);
        else addTag(n.uuid, t);
        // the rebuild redrew this button; put focus back on its replacement
        const again = [...$("tagPickList").children].find((x) => x.textContent === t);
        if (again) again.focus();
      });
      list.appendChild(b);
    });
  }

  function submitNewTag() {
    const inp = $("tagPickNew");
    const t = inp.value.trim();
    if (!t || !tagPickFor) { inp.focus(); return; }
    inp.value = "";
    addTag(tagPickFor, t);
    inp.focus();
  }

  $("tagPickAdd").addEventListener("click", submitNewTag);
  $("tagPickClose").addEventListener("click", closeTagPicker);
  $("tagPickNew").addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); submitNewTag(); }
  });
  // Escape closes the picker and nothing else — without the stop, the page's
  // own Escape handling would go on to deselect the task underneath.
  $("tagPicker").addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return;
    e.preventDefault();
    e.stopPropagation();
    closeTagPicker();
  });
  $("tagPicker").addEventListener("cancel", (e) => { e.preventDefault(); closeTagPicker(); });
  // the dialog's own box is padding-free, so a click landing on it is the backdrop
  $("tagPicker").addEventListener("click", (e) => {
    if (e.target === $("tagPicker")) closeTagPicker();
  });

  let notesFor = null;    // uuid whose notes are in the box

  function drawNotes(n) {
    notesFor = n.uuid;
    const box = $("insNotes");
    box.value = n.notes || "";
    sizeNotes();
    $("notesHint").textContent = "";
    const pin = $("insPin");
    pin.checked = !!n.pinned;
  }

  // Tunnel Vision passes select: null, leaving the board behind it as it was.
  function setPinned(uuid, value, { select = uuid } = {}) {
    const n = G.allById.get(uuid);
    if (!n || n.pinned === value) return;
    pushHistory();
    n.pinned = value;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select }, "listing a note");
    setDirty(true);
  }

  function buildNotesList() {
    const list = $("notesList");
    const empty = $("notesEmpty");
    list.textContent = "";
    const rows = G.allNodes.filter((n) => n.pinned && n.notes);
    $("notesCount").textContent = rows.length ? rows.length : "";
    $("notesToggle").hidden = rows.length === 0 && !$("notesPanel").classList.contains("open");
    $("notesToggle").querySelector("span").textContent = "Notes";

    empty.hidden = rows.length > 0;
    if (!rows.length) {
      empty.textContent = "Nothing listed yet. Tick “list in notes panel” under a task's notes "
        + "to collect it here.";
      return;
    }
    rows.forEach((n) => {
      const li = document.createElement("li");
      const who = document.createElement("div");
      who.className = "who";
      who.textContent = n.description || n.uuid;
      const body = document.createElement("div");
      body.className = "body";
      body.textContent = n.notes;
      li.appendChild(who);
      li.appendChild(body);

      // Collecting notes from finished work is the point of this list, so being
      // off the canvas isn't worth saying when we've already said why.
      const marks = [];
      if (n.done) marks.push("complete");
      if (!marks.length && !G.byId.has(n.uuid)) marks.push("hidden from view");
      if (marks.length) {
        const f = document.createElement("div");
        f.className = "flags";
        f.textContent = marks.join(" · ");
        li.appendChild(f);
      }

      li.addEventListener("click", () => {
        openDetails(n.uuid);
        if (G.byId.has(n.uuid)) centreOn(G.byId.get(n.uuid));
      });
      list.appendChild(li);
    });
  }

  function openDetailsAndCentre(uuid) {
    openDetails(uuid);
    if (G.byId.has(uuid)) centreOn(G.byId.get(uuid));
  }

  // Details are what the task is, kept from one job to the next; notes are what
  // happened on this one and get cleared by Reset. Same box, different lifetime.
  let detailsFor = null;

  // The box stays out of the way until the task actually has a permanent note,
  // or you ask for one from the menu. A template always shows it.
  function drawDetails(n, reveal) {
    detailsFor = n.uuid;
    const box = $("insDetails");
    box.value = n.details || "";
    const show = reveal || !!n.details || !!n.template;
    $("detailsWrap").hidden = !show;
    $("moreDetails").textContent = n.details ? "Edit permanent note" : "Add permanent note";
    if (show) sizeDetails();
    $("detailsHint").textContent = "";
  }

  function sizeDetails() {
    const box = $("insDetails");
    box.style.height = "auto";
    box.style.height = Math.min(220, Math.max(52, box.scrollHeight + 2)) + "px";
  }

  function commitDetails() {
    if (!detailsFor || !nodeOf(detailsFor)) return;
    const n = nodeOf(detailsFor);
    const next = $("insDetails").value.replace(/\s+$/, "");
    if (next === n.details) return;
    pushHistory();
    n.details = next;
    const keep = detailsFor;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: keep }, "saving details");
    setDirty(true);
    $("detailsHint").textContent = next ? "saved" : "details cleared";
  }

  // Enter on a checklist line in a note box starts the next item: a newline
  // plus an unindented "- [ ] ". The new line only ever holds one checkbox:
  // with the cursor in the line's indent or marker, an empty item goes in
  // above and the line moves down whole; a selection ending inside a marker
  // takes that marker with it. Returns true when it handled the key.
  function continueChecklist(box, e) {
    if (e.key !== "Enter" || e.shiftKey || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return false;
    const v = box.value;
    const markerAt = (pos) => {   // [line start, marker end] of pos's line; marker end is -1 off a checklist line
      const ls = v.lastIndexOf("\n", pos - 1) + 1;
      const m = /^ *- \[[ xX]\] /.exec(v.slice(ls));
      return [ls, m ? ls + m[0].length : -1];
    };
    let start = box.selectionStart, end = box.selectionEnd;
    const [lineStart, markerEnd] = markerAt(start);
    if (markerEnd < 0) return false;
    e.preventDefault();
    let text = "\n- [ ] ", caret = null;
    const lineEnd = v.indexOf("\n", lineStart) < 0 ? v.length : v.indexOf("\n", lineStart);
    if (start === end && end === markerEnd && lineEnd === markerEnd && /\[ \] $/.test(v.slice(lineStart, markerEnd))) {
      // an empty unticked item ends the list: its marker is wiped, leaving a
      // blank line, and the cursor starts the plain line below
      text = "\n";
      start = lineStart;
    } else if (end < markerEnd) {
      text = "- [ ] \n";
      start = end = lineStart;
      caret = markerEnd + text.length;
    } else {
      if (start < markerEnd) start = markerEnd;
      const [endLine, endMarker] = markerAt(end);
      if (endLine > lineStart && end < endMarker) end = endMarker;
    }
    box.focus();
    box.setSelectionRange(start, end);
    if (!document.execCommand("insertText", false, text)) {   // execCommand keeps native undo
      box.setRangeText(text, start, end, "end");
      box.dispatchEvent(new Event("input", { bubbles: true }));
    }
    if (caret !== null) box.setSelectionRange(caret, caret);
    return true;
  }

  // Ctrl+L in a note box cycles the current line's checklist marker: a plain
  // line gains "- [ ] " at its start, and "[ ]" <-> "[x]" on an item line.
  // The cursor stays with its text. Returns true when it handled the key.
  function toggleChecklistMarker(box, e) {
    if (e.key.toLowerCase() !== "l" || !e.ctrlKey || e.shiftKey || e.metaKey || e.altKey || e.isComposing) return false;
    e.preventDefault();
    const start = box.selectionStart, end = box.selectionEnd;
    const lineStart = box.value.lastIndexOf("\n", start - 1) + 1;
    const m = /^( *)- \[([ xX])\]( ?)/.exec(box.value.slice(lineStart));   // a missing trailing space is added
    let at, len, text;
    if (m) { at = lineStart + m[1].length + 3; len = 2 + m[3].length; text = (m[2] === " " ? "x" : " ") + "] "; }
    else { at = lineStart; len = 0; text = "- [ ] "; }
    const shift = text.length - len;
    box.focus();
    box.setSelectionRange(at, at + len);
    if (!document.execCommand("insertText", false, text)) {   // execCommand keeps native undo
      box.setRangeText(text, at, at + len);
      box.dispatchEvent(new Event("input", { bubbles: true }));
    }
    box.setSelectionRange(start >= at + len ? start + shift : start, end >= at + len ? end + shift : end);
    return true;
  }

  function sizeNotes() {
    const box = $("insNotes");
    box.style.height = "auto";
    box.style.height = Math.min(220, Math.max(52, box.scrollHeight + 2)) + "px";
  }

  // A single click on the space or "x" between a checklist line's "[" and
  // "]" in a note box toggles that item, the cursor staying where the click
  // put it. Clicks with a modifier, or that select text, are left alone.
  function clickChecklistMarker(box, e) {
    if (e.detail !== 1 || e.shiftKey || e.ctrlKey || e.metaKey || e.altKey) return false;
    const pos = box.selectionStart;
    if (pos !== box.selectionEnd) return false;
    const lineStart = box.value.lastIndexOf("\n", pos - 1) + 1;
    const m = /^( *)- \[([ xX])\]/.exec(box.value.slice(lineStart));
    if (!m) return false;
    const at = lineStart + m[1].length + 3;   // the character between the brackets
    if (pos !== at && pos !== at + 1) return false;   // the click landed on that character
    const text = m[2] === " " ? "x" : " ";
    box.focus();
    box.setSelectionRange(at, at + 1);
    if (!document.execCommand("insertText", false, text)) {   // execCommand keeps native undo
      box.setRangeText(text, at, at + 1);
      box.dispatchEvent(new Event("input", { bubbles: true }));
    }
    box.setSelectionRange(pos, pos);
    return true;
  }

  function commitNotes() {
    if (!notesFor || !nodeOf(notesFor)) return;
    const n = nodeOf(notesFor);
    const next = $("insNotes").value.replace(/\s+$/, "");   // trailing blank lines add nothing
    if (next === n.notes) return;
    pushHistory();
    n.notes = next;
    const keep = notesFor;
    safeBuild(serialize(), { keepView: true, keepFilter: true, select: keep }, "saving notes");
    setDirty(true);
    $("notesHint").textContent = next ? "saved" : "notes cleared";
  }

  function commitEdit() {
    if (!editing || !nodeOf(editing)) return;
    const box = $("insTitle");
    const next = box.value.replace(/\s+/g, " ").trim();
    const n = nodeOf(editing);
    if (!next) { box.value = n.description; sizeBox(box); return; }
    if (next === n.description) return;
    pushHistory();
    n.description = next;
    if (n.raw) n.raw.description = next;
    const keep = editing;
    setDirty(true);
    build(serialize(), { keepView: true, keepFilter: true, select: keep, animate: true });
    $("insHint").textContent = fileHandle || (checklistHandle && !n.pSpec) ? "" : "edited — link a file to save";
  }

  /* --- linking a file -------------------------------------------------- */

  function linkedTo(handle) {
    fileHandle = handle;
    $("closeFile").disabled = false;
    setFileTag(handle.name);
  }

  // False when the file wouldn't draw: safeBuild has already said why, and
  // the link stays as it was.
  async function adopt(handle, load) {
    if (load) {
      const text = await (await handle.getFile()).text();
      const scratch = isFromScratch(text);
      if (!scratch && !checklistHandle) { toast(NEEDS_CHECKLIST, true); return false; }
      const what = "reading " + handle.name;
      if (!(scratch ? buildFromScratch(text, what) : buildJoined(checklistText(), text, null, what))) return false;
      if (scratch !== fromScratch) history.length = 0;   // undo can't cross into the other kind of bid
      setFromScratch(scratch);
      bidWritten = text;
      dirty = false;
      $("save").disabled = true;
    } else bidWritten = null;
    linkedTo(handle);
    remember(handle);
    addRecentFile(handle);
    if (dirty) scheduleSave();
    return true;
  }

  // Draws the checklist joined with a bid file's text. False when it
  // wouldn't draw, having said why.
  function buildJoined(checklistText, bidText, opts, what) {
    let joined;
    try {
      joined = combineFiles(checklistText, bidText);
    } catch (err) {
      toast("Couldn't draw the graph (" + what + "): " + err.message, true);
      return false;
    }
    const was = { extras: checklistExtras, orphans: bidOrphans };
    checklistExtras = joined.extras;
    bidOrphans = joined.orphans;
    if (safeBuild(joined.text, opts, what)) return true;
    checklistExtras = was.extras;
    bidOrphans = was.orphans;
    return false;
  }

  // Draws a from-scratch bid file on its own. False when it wouldn't draw,
  // having said why.
  function buildFromScratch(text, what) {
    try { readFileJson(text, "The bid file"); } catch (err) {
      toast("Couldn't draw the graph (" + what + "): " + err.message, true);
      return false;
    }
    const was = bidOrphans;
    bidOrphans = 0;
    if (safeBuild(text, null, what)) return true;
    bidOrphans = was;
    return false;
  }

  // Puts the controls in step with the kind of bid on the board.
  function setFromScratch(on) {
    fromScratch = !!on;
    if (fromScratch && permanentMode) setPermanentMode(false);
    $("permanentModeToggle").disabled = fromScratch;
    $("permanentModeToggle").title = fromScratch
      ? "A from-scratch bid has no checklist — everything made belongs to this job"
      : "New tasks and links join the checklist for every bid while on";
    drawChecklistButton();
    if (fromScratch) $("emptyHint").hidden = true;
  }

  function drawChecklistButton(remembered) {
    const b = $("checklistFile");
    b.disabled = fromScratch;
    $("checklistFileLabel").textContent = fromScratch ? "No checklist"
      : checklistHandle ? checklistHandle.name : "Link checklist";
    b.title = fromScratch ? "This bid was started from scratch — it uses no checklist"
      : checklistHandle
      ? "Edits to the checklist save straight to " + checklistHandle.name + " — click to pick another checklist file"
      : remembered ? "Reconnect to " + remembered.name : "Pick the checklist file, bid_checklist.json in the repo";
    $("addNode").disabled = CAN_SAVE_FILES && !checklistHandle && !fromScratch;
  }

  // Links the checklist file and draws the board from it, joined with the
  // job on the board. With `bidToo`, a bid file remembered from before
  // then loads onto it.
  async function adoptChecklist(handle, bidToo) {
    const text = await (await handle.getFile()).text();
    const first = !checklistHandle;
    if (!first) {
      // Anything pending goes to the current checklist before switching away from it.
      clearTimeout(saveTimer);
      while (saving) await new Promise((r) => setTimeout(r, 50));
      if (dirty) await runSave();
    }
    if (!buildJoined(text, bidPart(), first ? null : { keepView: true, keepFilter: true },
                     "reading " + handle.name)) return false;
    checklistHandle = handle;
    checklistWritten = text;
    remember(handle, CHECKLIST_KEY);
    drawChecklistButton();
    $("emptyHint").hidden = true;
    if (bidToo && !fileHandle) {
      const bid = await recall();
      if (bid && await canWrite(bid, true)) {
        try { if (await adopt(bid, true)) note("Reconnected to " + bid.name + "."); } catch (e) { /* bid file moved */ }
      }
    }
    return true;
  }

  async function chooseChecklist() {
    if (!checklistHandle) {
      const remembered = await recall(CHECKLIST_KEY);
      if (remembered) {
        if (!(await canWrite(remembered, true))) {
          toast("Write access denied — edits can't be saved to " + remembered.name + ".", true);
          return;
        }
        try {
          if (await adoptChecklist(remembered, true)) toast("Linked to the checklist " + remembered.name + ".");
        } catch (err) {
          toast("Could not reopen " + remembered.name + " — it may have moved. Click again to pick it.", true);
          forget(CHECKLIST_KEY);
          drawChecklistButton();
        }
        return;
      }
    }
    try {
      const [h] = await window.showOpenFilePicker({
        types: [{ description: "Checklist JSON", accept: { "application/json": [".json"] } }]
      });
      if (!(await canWrite(h, true))) {
        toast("Write access denied — edits can't be saved to that file.", true);
        return;
      }
      if (await adoptChecklist(h, true)) toast("Linked to the checklist " + h.name + ".");
    } catch (err) {
      if (err && err.name !== "AbortError") toast(err.message, true);
    }
  }

  async function forget(key) {
    try {
      const db = await idb();
      await new Promise((res) => {
        const t = db.transaction(STORE, "readwrite");
        t.objectStore(STORE).delete(key);
        t.oncomplete = res;
        t.onerror = res;
      });
    } catch (e) { /* nothing stored */ }
  }

  async function openFile() {
    try {
      const [h] = await window.showOpenFilePicker({
        types: [{ description: "Graph JSON", accept: { "application/json": [".json"] } }]
      });
      if (!(await canWrite(h, true))) {
        toast("Write access denied — edits can't be saved to that file.", true);
        return;
      }
      if (!(await flushPending())) return;
      if (await adopt(h, true)) toast("Linked to " + h.name + ". Edits now save automatically.");
    } catch (err) {
      if (err && err.name !== "AbortError") toast(err.message, true);
    }
  }

  async function saveAs() {
    if (!CAN_SAVE_FILES) return downloadJson();
    try {
      const h = await window.showSaveFilePicker({
        suggestedName: fileHandle ? fileHandle.name : "bid_checklist_graph.json",
        types: [{ description: "Graph JSON", accept: { "application/json": [".json"] } }]
      });
      await adopt(h, false);
      dirty = true;
      await runSave();
      if (!dirty) toast("Saved as " + h.name + ". Edits now save to it automatically.");
    } catch (err) {
      if (err && err.name !== "AbortError") toast(err.message, true);
    }
  }

  // A new bid file holding a blank board, with no checklist behind it.
  async function newFromScratch() {
    try {
      const h = await window.showSaveFilePicker({
        suggestedName: "bid_from_scratch.json",
        types: [{ description: "Graph JSON", accept: { "application/json": [".json"] } }]
      });
      if (!(await flushPending())) return;
      await writeText(h, FROM_SCRATCH_EMPTY);
      if (!(await adopt(h, true))) return;
      setNavCard(false);
      toast("Started " + h.name + " from scratch. Edits save to it automatically.");
    } catch (err) {
      if (err && err.name !== "AbortError") toast(err.message, true);
    }
  }

  function downloadJson() {
    const url = URL.createObjectURL(new Blob([bidPart()], { type: "application/json" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = "bid_checklist_graph.json";
    a.click();
    URL.revokeObjectURL(url);
    setDirty(false);
    toast("Downloaded — overwrite your file with it.");
  }

  // On load: if a file was linked before, reconnect silently when the browser
  // still holds the permission, otherwise put it at the top of the Recent list
  // for a one-click reopen (granting write access always needs a gesture).
  // The checklist file comes first; a bid file waits on the Recent list
  // until the checklist is linked.
  async function restoreLink() {
    if (!CAN_SAVE_FILES) return;
    const list = await recall(CHECKLIST_KEY);
    if (list && await canWrite(list, false)) {
      try { await adoptChecklist(list, false); } catch (e) { /* checklist file moved */ }
    }
    if (!checklistHandle) drawChecklistButton(list);
    const h = await recall();
    if (!h) { drawRecentFiles(); return; }
    if (await canWrite(h, false)) {
      let scratch = false;
      try { scratch = isFromScratch(await (await h.getFile()).text()); } catch (e) { /* file moved */ }
      if (checklistHandle || scratch) {
        try { if (await adopt(h, true)) note("Reconnected to " + h.name + "."); } catch (e) { drawRecentFiles(); /* file moved */ }
        return;
      }
    }
    addRecentFile(h);
  }

  // Everything up or downstream of a task in the whole document, not just the
  // part currently drawn — the only honest answer for a task that's off-canvas.
  let chainCache = null;      // document adjacency, rebuilt with the graph

  function chainStep(dir) {
    if (!chainCache) chainCache = {};
    if (!chainCache[dir]) {
      const m = new Map();
      G.allEdges.forEach((e) => {
        const k = dir === "in" ? e.to : e.from, v = dir === "in" ? e.from : e.to;
        if (!m.has(k)) m.set(k, []);
        m.get(k).push(v);
      });
      chainCache[dir] = m;
    }
    return chainCache[dir];
  }

  function docChain(uuid, dir) {
    const step = chainStep(dir);
    const seen = new Set([uuid]);
    const stack = [uuid];
    while (stack.length) {
      (step.get(stack.pop()) || []).forEach((x) => {
        if (!seen.has(x)) { seen.add(x); stack.push(x); }
      });
    }
    return seen;
  }

  function select(uuid) {
    if (selected === uuid) { deselect(); return; }
    openDetails(uuid);
  }

  // Show a task's details. Works for tasks the filter has taken off the canvas,
  // so the notes panel can lead to finished work without disturbing the view.
  function openDetails(uuid) {
    const n = nodeOf(uuid);
    if (!n) return;
    if (duping) cancelDupe();
    if (selEdge) clearEdge();
    closeTgPanel();            // shares the right edge with node details
    // Show it first: a hidden textarea reports a scrollHeight of 0, so sizing
    // the description or the notes to their content has to happen on screen or
    // they collapse to a single line.
    $("inspector").classList.add("show");
    // Every selection raises the Task Card, since it holds the Delete button;
    // Tunnel Vision is there only for a task or a group.
    $("taskCard").classList.add("show");
    $("taskCardTunnelVision").hidden = !(tunnelVisionPickable(n) || groupTunnelVisionPickable(n));
    $("taskCardTunnelVision").title = groupTunnelVisionPickable(n)
      ? "Show only this group, centred on a darkened board" : "Open this task first in Tunnel Vision";
    // A task's links start here; a group's start from the ports on its box.
    const linkable = tunnelVisionPickable(n) && onCanvas(uuid);
    $("taskCardAddPrerequisite").hidden = !linkable;
    $("taskCardAddDependent").hidden = !linkable;
    $("taskCardRankHigher").hidden = !linkable;
    $("taskCardRankLower").hidden = !linkable;
    $("taskCardTempGroup").hidden = !linkable;
    // A template shows only what carries over to its copies.
    $("inspector").classList.toggle("tmpl", !!n.template);
    const here = onCanvas(uuid) || !!n.template;
    selected = uuid;
    setTempGroupList(null);
    refreshPrereqs();
    paint();
    G.nodes.forEach((x) => {
      x.node.classList.toggle("sel", x.uuid === uuid);
      if (x.hdrNode) x.hdrNode.classList.toggle("sel", x.uuid === uuid);
    });

    editing = uuid;
    const box = $("insTitle");
    box.value = n.description;
    sizeBox(box);
    $("insHint").textContent = "";
    drawDone(n);
    drawProjectSpecific(n);
    drawType(n);
    // plain tasks only (the inline display:block would beat a hidden attribute)
    $("makeTmplItem").style.display = n.gate || n.kids.length || n.synthetic ? "none" : "block";
    $("reactItem").style.display = n.synthetic ? "none" : "block";
    drawNest(n);
    setMoreMenu(false);
    drawDetails(n);
    drawNotes(n);
    drawSnooze(n);
    drawHideCleared(n);
    drawWidth(n);
    drawTags(n);
    resetDeleteButton(n);
    drawWhereabouts(uuid, here);

    neighbours($("insIn"), "in", uuid);
    neighbours($("insOut"), "out", uuid);
    drawRanked(n);
    markTmplSel();
  }

  // Tasks only: the tasks ranked directly above and directly below this one,
  // each row opening that task.
  function drawRanked(n) {
    const off = n.gate || !!n.synthetic;
    [["insAbove", (n.above || [])],
     ["insBelow", G.allNodes.filter((x) => (x.above || []).includes(n.uuid)).map((x) => x.uuid)]]
      .forEach(([id, uuids]) => {
        const box = $(id);
        box.textContent = "";
        box.hidden = $(id + "Label").hidden = off;
        if (off) return;
        if (!uuids.length) { box.textContent = "None"; return; }
        const ul = document.createElement("ul");
        uuids.forEach((u) => {
          const li = document.createElement("li");
          li.className = "edgerow rankrow";
          const nm = document.createElement("span");
          const node = G.allById.get(u);
          nm.textContent = (node && node.description) || u;
          nm.title = "Open this task";
          if (!G.byId.has(u)) li.classList.add("offscreen");
          nm.addEventListener("click", () => openDetails(u));
          li.appendChild(nm);
          ul.appendChild(li);
        });
        box.appendChild(ul);
      });
  }

  // Say when a task isn't drawn, and offer the one click that puts it back.
  function drawWhereabouts(uuid, here) {
    const box = $("insWhere");
    box.textContent = "";
    box.hidden = here;
    if (here) return;
    const n = nodeOf(uuid);
    const holder = n && n.groupSelf ? nodeOf(n.groupSelf) : null;
    const until = n && (n.snoozeUntil || (holder && holder.snoozeUntil));
    const sleeping = !!until && hideSnoozed;
    const say = document.createElement("span");
    say.textContent = sleeping
      ? "Snoozed until " + showDay(until) + " — snoozed tasks are hidden."
      : "Not on the canvas — finished work is hidden.";
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "btn btn-xs";
    btn.textContent = "Show it";
    btn.title = sleeping ? "Show snoozed tasks and jump to this one" : "Show finished work and jump to this task";
    btn.addEventListener("click", () => {
      if (sleeping) toggleSnoozeFilter();
      else toggleFilter();
      if (onCanvas(uuid)) { openDetails(uuid); centreOn(G.byId.get(uuid)); }
    });
    box.appendChild(say);
    box.appendChild(btn);
  }


  function removeTagEdge(tag, to) {
    const gone = "tag “" + tag + "” → " + short(to);
    pushHistory();
    const data = JSON.parse(serialize());
    data.edges = data.edges.filter((x) => !(x.fromTag === tag && x.to === to));
    safeBuild(JSON.stringify(data, null, 2),
              { keepView: true, keepFilter: true, animate: true, select: to },
              "deleting a tag prerequisite");
    setDirty(true);
    note("Deleted " + gone + " — Ctrl+Z to undo.");
  }

  // Lists the links that actually exist in the document — including links to
  // tasks currently hidden — and never the bridges drawn across hidden work.
  // A tag-link is one edge in the file no matter how many tasks it currently
  // matches, so it gets one row here too, not one per matching task.
  function neighbours(box, dir, uuid) {
    box.textContent = "";
    const taskRows = G.allEdges
      .filter((e) => e.fromTag === undefined && (dir === "in" ? e.to === uuid : e.from === uuid))
      .map((e) => ({ kind: "task", other: dir === "in" ? e.from : e.to, temp: e.temp }));
    const tagRows = dir === "in"
      ? G.allEdges.filter((e) => e.fromTag !== undefined && e.to === uuid).map((e) => ({
          kind: "tag", tag: e.fromTag, temp: e.temp,
          count: G.allNodes.filter((n) => (n.tags || []).includes(e.fromTag)).length
        }))
      : [];
    const rows = taskRows.concat(tagRows);
    if (!rows.length) { box.textContent = "—"; return; }

    const ul = document.createElement("ul");
    rows.forEach((r) => {
      const li = document.createElement("li");
      li.className = "edgerow";
      const nm = document.createElement("span");
      if (r.kind === "tag") {
        nm.textContent = "tag: " + r.tag + " — " + plural(r.count, "task");
        if (!r.count) { li.classList.add("offscreen"); nm.title = "no task carries this tag yet"; }
      } else {
        const node = G.allById.get(r.other);
        nm.textContent = (node && node.description) || r.other;
        if (!G.byId.has(r.other)) {        // linked task is filtered out of view
          li.classList.add("offscreen");
          nm.title = "currently hidden";
        }
      }
      if (r.temp) {
        li.classList.add("temprow");
        nm.title = (nm.title ? nm.title + " · " : "") + "temporary link";
      }
      const x = document.createElement("button");
      x.type = "button";
      x.className = "cut";
      x.textContent = "×";
      x.title = r.kind === "tag" ? "Delete this tag prerequisite" : "Delete this link";
      x.setAttribute("aria-label", r.kind === "tag" ? "Delete tag-link " + r.tag
                                                      : "Delete link to " + nm.textContent);
      x.addEventListener("click", () => {
        if (r.kind === "tag") { removeTagEdge(r.tag, uuid); return; }
        const from = dir === "in" ? r.other : uuid;
        const to = dir === "in" ? uuid : r.other;
        removeEdge(from, to, uuid);
      });
      li.appendChild(nm);
      li.appendChild(x);
      ul.appendChild(li);
    });
    box.appendChild(ul);
  }

  function deselect() {
    if (duping) cancelDupe();
    selected = null;
    editing = null;
    paint();
    G.nodes.forEach((n) => {
      n.node.classList.remove("sel");
      if (n.hdrNode) n.hdrNode.classList.remove("sel");
    });
    $("inspector").classList.remove("show");
    $("taskCard").classList.remove("show");
    setSnoozeRow(false);
    setTempGroupList(null);
    markTmplSel();
    refreshPrereqs();
  }

  function esc(s) {
    return String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  }

  /* ---------- pan + zoom ---------- */

  // A group's own label holds its on-screen size as the board zooms out —
  // rather than shrinking away with everything else — with nothing capping
  // how far it grows. The box it sits in never resizes for this: the label
  // simply spills past the box's edges once it needs more room than the box
  // has. A multi-line label gets its own line spacing scaled up to match, so
  // its lines don't run into each other. Zooming in past 100% is left alone;
  // the label just scales with the board. A gate's label grows the same way,
  // re-centred on its circle as it does.
  function updateGroupLabelFonts() {
    if (tf.k === labelZoomK) return;
    labelZoomK = tf.k;
    const k = tf.k;
    const size = k >= 1 ? LABEL_BASE : LABEL_BASE / k;
    const grow = size / LABEL_BASE;
    const curLineH = LINE_H * grow;
    groupLabelEls.forEach((label) => {
      label.style.fontSize = size.toFixed(2) + "px";
      [...label.children].forEach((ts, i) => { if (i) ts.setAttribute("dy", curLineH); });
      if (label.dataset.cy) {
        const lines = label.children.length;
        label.setAttribute("y", +label.dataset.cy - ((lines - 1) * curLineH) / 2 + 5 * grow);
      }
    });
  }

  function applyTf() {
    view.setAttribute("transform", `translate(${tf.x},${tf.y}) scale(${tf.k})`);
    // The cards zoom by CSS zoom, not scale(): zoom lays their text out again
    // at its on-screen size, so it stays as crisp as the drawing's. The pan
    // sits on cardView, outside the zoom, so it stays in screen pixels.
    cardView.style.transform = `translate(${tf.x}px,${tf.y}px)`;
    cardView.style.setProperty("--zoom", tf.k);
    cardGhosts.style.zoom = tf.k;
    cardNodes.style.zoom = tf.k;
    updateGroupLabelFonts();
  }

  // The view that frames `list` as tightly as Fit frames the whole board.
  function frameView(list) {
    const r = svg.getBoundingClientRect();
    if (!r.width || !list || !list.length) return null;
    const pad = 48;
    const x0 = Math.min(...list.map((n) => n.x));
    const x1 = Math.max(...list.map((n) => n.x + n.w));
    const y0 = Math.min(...list.map((n) => n.y)) - 10;
    const y1 = Math.max(...list.map((n) => n.y + n.h));
    const k = Math.max(0.1, Math.min((r.width - pad * 2) / (x1 - x0), (r.height - pad * 2) / (y1 - y0), 1.35));
    return { k: k, x: (r.width - (x1 - x0) * k) / 2 - x0 * k, y: (r.height - (y1 - y0) * k) / 2 - y0 * k };
  }

  function frame(list) {
    const v = frameView(list);
    if (!v) return;
    stopViewTween();
    setViewMode(null);
    tf.x = v.x; tf.y = v.y; tf.k = v.k;
    applyTf();
  }

  function fit() {
    if (!G) return;
    frame(G.nodes);
  }

  // Where Fit Next Up puts the view: zoomed so the whole band fits beside
  // any open left-side flyout, centred top to bottom, and pushed as far left
  // as it goes — just right of that flyout, or of the board's own edge.
  function bandView() {
    const r = svg.getBoundingClientRect();
    if (!G || !G.band || !r.width) return null;
    const pad = 48, gap = 16;
    let inset = notesPanel.classList.contains("open") ? notesPanel.offsetWidth : 0;
    if (r.width - inset < 160) inset = 0;     // a flyout filling the screen leaves nothing to fit beside
    const b = G.band;
    const k = Math.max(0.1, Math.min((r.width - inset - gap - pad) / b.w, (r.height - pad * 2) / b.h, 1.35));
    return { k: k, x: inset + gap - b.x * k, y: (r.height - b.h * k) / 2 - b.top * k };
  }

  function placeBand() {
    const v = bandView();
    if (!v) return false;
    tf.x = v.x; tf.y = v.y; tf.k = v.k;
    return true;
  }

  function fitNextUp() {
    stopViewTween();
    if (!placeBand()) return;
    applyTf();
    setViewMode("nextUp");
  }

  // Re-frame the band while the mode is on, after anything that changes the
  // room it has on screen.
  function refitNextUp() {
    if (viewMode === "nextUp") fitNextUp();
  }

  function updateFitNextUp() {
    const off = !G || !G.band;
    const title = off ? "Nothing is outstanding — no Next Up Band to fit to"
                       : "Fit the Next Up Band to view";
    $("fitNextUp").disabled = off;
    $("fitNextUp").title = title;
    if (off && viewMode === "nextUp") setViewMode(null);
  }

  // a whole-graph fit can be too small to read; open near the sources instead
  // A freshly opened board — page load, a newly linked file — is
  // framed whole by the whole-board fit. Remember where that left the view so
  // the post-webfont re-measure can refit if nobody has moved it since.
  let openedView = null;
  function openingView() {
    const r = svg.getBoundingClientRect();
    if (!G || !r.width) return;
    fit();
    openedView = { x: tf.x, y: tf.y, k: tf.k };
  }

  function zoomAt(cx, cy, factor) {
    stopViewTween();
    setViewMode(null);
    const k = Math.min(3, Math.max(0.12, tf.k * factor));
    const s = k / tf.k;
    tf.x = cx - (cx - tf.x) * s;
    tf.y = cy - (cy - tf.y) * s;
    tf.k = k;
    applyTf();
  }

  let drag = null;
  let dragged = false;

  function onMove(e) {
    if (!drag) return;
    if (e.clientX === drag.x && e.clientY === drag.y) return;
    stopViewTween();
    setViewMode(null);
    tf.x = drag.ox + (e.clientX - drag.x);
    tf.y = drag.oy + (e.clientY - drag.y);
    if (Math.abs(e.clientX - drag.x) + Math.abs(e.clientY - drag.y) > 4) dragged = true;
    applyTf();
  }

  function onUp() {
    drag = null;
    boardClasses.remove("dragging");
    window.removeEventListener("pointermove", onMove);
    window.removeEventListener("pointerup", onUp);
  }

  // Edges, ports and tickboxes stop the press reaching the card-drag handler
  // above, so the "was that a drag?" flag has to be cleared where nothing can
  // stop it: otherwise one drag left it stuck on and every later edge or node
  // click was ignored.
  [svg, cardLayer].forEach((t) => t.addEventListener("pointerdown", (e) => {
    if (e.button === 0) dragged = false;
  }, true));

  function startPan(e) {
    drag = { x: e.clientX, y: e.clientY, ox: tf.x, oy: tf.y };
    boardClasses.add("dragging");
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
  }

  // The left button pans too, but only when the press starts on empty
  // canvas — e.target is the svg element itself there, never a card, gate,
  // group box, port, edge or tickbox, each of which swallows the press for
  // its own gesture first (section 6, "Drag to regroup").
  svg.addEventListener("pointerdown", (e) => {
    if (e.button !== 0 || e.target !== svg) return;
    startPan(e);
  });

  // The middle button pans from anywhere — over a task, an edge, a port, the
  // lot. It has to run in the capture phase because all of those swallow the
  // press on the way up, and the browser's own middle-click behaviour (the
  // autoscroll cursor, or a paste on Linux) has to be called off in the same
  // breath: preventing pointerdown doesn't stop the mousedown that follows it.
  // The card layer gets the same, so a middle press on a card pans too.
  [svg, cardLayer].forEach((t) => {
    t.addEventListener("pointerdown", (e) => {
      if (e.button !== 1) return;
      e.preventDefault();
      startPan(e);
    }, true);
    t.addEventListener("mousedown", (e) => { if (e.button === 1) e.preventDefault(); }, true);
    t.addEventListener("auxclick", (e) => { if (e.button === 1) e.preventDefault(); }, true);
  });

  $("linkbar").addEventListener("pointerdown", (e) => e.stopPropagation());
  svg.addEventListener("click", (e) => {
    if (e.target !== svg || dragged) return;
    if (tunnelVisionPick) return;
    if (rankPick) cancelRankPick();
    else if (linking) cancelLink();
    else if (selEdge) clearEdge();
    else { deselect(); closeTgPanel(); }
  });
  // The wheel zooms over a card just as over the drawing.
  [svg, cardLayer].forEach((t) => t.addEventListener("wheel", (e) => {
    e.preventDefault();
    const r = svg.getBoundingClientRect();
    zoomAt(e.clientX - r.left, e.clientY - r.top, e.deltaY < 0 ? 1.12 : 1 / 1.12);
  }, { passive: false }));

  const searchBox = $("search");
  searchBox.addEventListener("input", () => runSearch(searchBox.value));
  // The Search Card drops from the top edge in the top-left corner, clear of
  // the Task Card, so the two can be up together.
  const searchCard = $("searchCard");
  function openSearch() {
    setNavCard(false);
    searchCard.classList.add("show");
    searchBox.focus({ preventScroll: true });
    searchBox.select();
  }
  function closeSearch() {
    searchBox.value = "";
    runSearch("");
    searchCard.classList.remove("show");
    searchBox.blur();
  }
  $("searchToggle").addEventListener("click", openSearch);
  $("closeSearch").addEventListener("click", closeSearch);
  // Previous / Next step like Shift+Enter / Enter; pressing them keeps the
  // cursor in the search box so the keys still work straight after.
  [["previousSearchHit", -1], ["nextSearchHit", 1]].forEach(([id, dir]) => {
    const button = $(id);
    button.addEventListener("mousedown", (e) => e.preventDefault());
    button.addEventListener("click", () => stepSearch(dir));
  });
  searchBox.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); stepSearch(e.shiftKey ? -1 : 1); }
    else if (e.key === "Escape") { e.stopPropagation(); closeSearch(); }
  });

  // "/" opens the search, as it does in most tools
  document.addEventListener("keydown", (e) => {
    const typing = e.target && (e.target.tagName === "TEXTAREA" || e.target.tagName === "INPUT");
    if (e.key === "/" && !typing && !tunnelVisionShown && !e.ctrlKey && !e.metaKey) {
      e.preventDefault();
      openSearch();
    }
  });

  $("hideFilter").addEventListener("click", toggleFilter);
  $("snoozeFilter").addEventListener("click", toggleSnoozeFilter);
  $("taskCardPrereqs").addEventListener("click", togglePrereqs);
  $("edgeCardPrereqs").addEventListener("click", togglePrereqs);
  $("prereqsClose").addEventListener("click", () => setPrereqs(null));
  $("priority").addEventListener("click", togglePriority);
  refreshPriority();
  $("linkCreate").addEventListener("click", createNamed);
  $("permanentModeToggle").addEventListener("click", () => {
    setPermanentMode(!permanentMode);
    setNavCard(false);
  });
  $("permanentModeClose").addEventListener("click", () => setPermanentMode(false));
  $("linkNew").addEventListener("input", () => { if (picking()) drawNestHits(); });
  $("linkNew").addEventListener("keydown", (e) => {
    if (picking() && (e.key === "ArrowDown" || e.key === "ArrowUp")) {
      e.preventDefault();
      moveNestPick(e.key === "ArrowDown" ? 1 : -1);
      return;
    }
    if (e.key === "Enter") {
      e.preventDefault();
      // a row picked with the arrow keys wins; otherwise the text names a new box
      if (picking() && nestPick >= 0) pickChoose(nestHits[nestPick]);
      else createNamed();
      return;
    }
    if (e.key === "Escape") { e.stopPropagation(); cancelLink(); cancelNest(); cancelDupe(); }
  });
  $("dupeConfirm").addEventListener("click", confirmDupe);
  $("addNode").addEventListener("click", addNode);
  $("fitNextUp").addEventListener("click", fitNextUp);

  // Highlighting is no help if the ring is off screen, so a click goes to it.
  $("warn").addEventListener("click", () => {
    if (!G) return;
    const on = G.nodes.filter((n) => n.loop);
    if (!on.length) return;
    showLoop(true);
    frame(on);
  });
  $("warn").addEventListener("keydown", (e) => {
    if (e.key === "Enter" || e.key === " ") { e.preventDefault(); $("warn").click(); }
  });

  $("warn").addEventListener("mouseenter", () => showLoop(true));
  $("warn").addEventListener("mouseleave", () => showLoop(false));
  $("warn").addEventListener("focus", () => showLoop(true));
  $("warn").addEventListener("blur", () => showLoop(false));

  document.addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return;
    if (!$("keysPanel").hidden) { setKeysPanel(false); return; }   // it floats over Tunnel Vision too
    if (tunnelVisionShown) { closeTunnel(); return; }
    if ($("tagPicker").open) return;           // the picker's own cancel closes it
    if (document.activeElement === $("insTitle")) return;
    if (document.activeElement === $("insNotes")) return;
    if (document.activeElement === $("insDetails")) return;
    if (!$("navCard").hidden) { setNavCard(false); return; }
    if (!$("moreMenu").hidden) { setMoreMenu(false); return; }
    if (!$("taskCardSnoozeRow").hidden) { setSnoozeRow(false); return; }
    if (tempGroupListStage) { setTempGroupList(null); return; }
    if (cardDrag) { cancelCardDrag(); return; }
    if (tunnelVisionPick) { cancelTvPick(); return; }
    if (rankPick) { cancelRankPick(); return; }
    if (linking) { cancelLink(); return; }
    if (nesting) { cancelNest(); return; }
    if (duping) { cancelDupe(); return; }
    if (selEdge) { clearEdge(); return; }
    if (selected) { deselect(); return; }
    if (templatesCard.classList.contains("show")) { setTemplatesCard(false); return; }
    if (tgOpen) { closeTgPanel(); return; }
    if (groupTunnelVisionFor) { closeGroupTunnelVision(); return; }
    if (prereqFor) { setPrereqs(null); return; }
    if (query || searchCard.classList.contains("show")) { closeSearch(); return; }
  });
  window.addEventListener("resize", () => {
    if (viewMode === "nextUp") refitNextUp();
    else fit();
  });

  /* ---------- nav card ---------- */

  // The nav lives in a card the logo button drops open. It stays open while
  // its controls are used, and closes on the logo, Escape, a press outside or
  // a Recent file opening.
  function setNavCard(open) {
    $("navCard").hidden = !open;
    $("logoButton").setAttribute("aria-expanded", String(!!open));
  }
  $("logoButton").addEventListener("click", () => setNavCard($("navCard").hidden));
  document.addEventListener("pointerdown", (e) => {
    if ($("navCard").hidden) return;
    if (e.target.closest && e.target.closest("#navCard, #logoButton")) return;
    setNavCard(false);
  }, true);

  /* ---------- keyboard shortcuts ---------- */

  // A task N just added, still waiting on its first description commit —
  // Escape in that description takes it back off the board.
  let freshTask = null;

  function setKeysPanel(open) {
    $("keysPanel").hidden = !open;
    $("keysHelp").setAttribute("aria-expanded", String(!!open));
    $("keysHelp").classList.toggle("on", !!open);
  }
  $("keysHelp").addEventListener("click", () => setKeysPanel($("keysPanel").hidden));
  document.addEventListener("pointerdown", (e) => {
    if ($("keysPanel").hidden) return;
    if (e.target.closest && e.target.closest(".keyshelp")) return;
    setKeysPanel(false);
  }, true);

  // Bare single keys only — never while typing in a field, or with a modifier held
  document.addEventListener("keydown", (e) => {
    if (e.ctrlKey || e.altKey || e.metaKey || e.repeat) return;
    if (tunnelVisionShown) return;   // nothing on the board is reachable behind the Tunnel Vision screen
    const t = e.target;
    if (t && (t.tagName === "TEXTAREA" || t.tagName === "INPUT" || t.tagName === "SELECT"
              || t.isContentEditable)) return;
    if (e.key.toLowerCase() === "t") {
      if (selEdge) return;
      if (!selected) {
        // Nothing selected: back into whichever Tunnel Vision was opened last
        const group = tunnelVisionMemory().group, pick = tunnelVisionRemembered();
        if (group && groupTunnelVisionPickable(nodeOf(group))) {
          e.preventDefault();
          if (groupTunnelVisionFor !== group) openGroupTunnelVision(group);
        } else if (!group && pick.length) {
          e.preventDefault();
          if (tunnelVisionPick) cancelTvPick();
          if (groupTunnelVisionFor) closeGroupTunnelVision();
          openTunnel(pick);
        }
        return;
      }
      // As the Task Card's Tunnel Vision button does, for a selected task
      if (!tunnelVisionPickable(nodeOf(selected))) return;
      e.preventDefault();
      if (tunnelVisionPick) cancelTvPick();
      tunnelVisionFromTaskCard();
    } else if (e.key === "Delete" && selected && !selEdge) {
      // Straight away, like the card's red × — Ctrl+Z brings it back
      const n = G.byId.get(selected);
      if (!n || n.synthetic || !onCanvas(n.uuid)) return;
      e.preventDefault();
      deleteNode(n.uuid);
    } else if (e.key.toLowerCase() === "n") {
      if ($("addNode").disabled) return;
      e.preventDefault();   // keeps the n out of the new task's description
      addNode();
      if (selected) freshTask = selected;
    }
  });

  $("closeFile").addEventListener("click", async () => {
    if (!fileHandle) return;
    // Anything pending goes to the file first; a save that fails keeps it linked.
    clearTimeout(saveTimer);
    while (saving) await new Promise((r) => setTimeout(r, 50));
    if (dirty) await runSave();
    if (dirty) return;
    const name = fileHandle.name;
    const checklist = checklistHandle ? checklistText() : null;
    fileHandle = null;
    setFromScratch(false);
    bidWritten = null;
    await forget(KEY);
    $("closeFile").disabled = true;
    setFileTag(null);
    drawRecentFiles();                  // the closed file joins the list
    history.length = 0;                 // undo can't reach back into a closed file
    // the checklist stays, fresh for the next bid
    if (checklist) buildJoined(checklist, EMPTY, null, "closing the file");
    else safeBuild(EMPTY, null, "closing the file");
    setDirty(false);
    toast("Closed " + name + ".");
  });

  $("checklistFile").addEventListener("click", () => chooseChecklist());
  $("openFile").addEventListener("click", () => openFile());
  $("newFromScratch").addEventListener("click", () => newFromScratch());
  $("save").addEventListener("click", () => fileHandle ? runSave() : saveAs());
  $("saveAs").addEventListener("click", () => saveAs());

  if (!CAN_SAVE_FILES) {
    $("checklistFile").hidden = true;
    $("openFile").hidden = true;
    $("newFromScratch").hidden = true;
    $("save").hidden = true;
    $("closeFile").hidden = true;
    $("saveAs").querySelector("span").textContent = "Download JSON";
    $("saveAs").title = "This browser can't write files directly — download, then overwrite your file with it.";
  }

  $("insPin").addEventListener("change", () => {
    if (notesFor) setPinned(notesFor, $("insPin").checked);
  });

  const notesPanel = $("notesPanel");
  function setNotesPanel(open) {
    notesPanel.classList.toggle("open", open);
    document.querySelector("main").classList.toggle("notes-open", open);
    refitNextUp();
    $("notesToggle").classList.toggle("on", open);
    $("notesToggle").setAttribute("aria-expanded", String(open));
    if (!open) buildNotesList();          // may need to hide the button again
  }
  $("notesToggle").addEventListener("click", () => setNotesPanel(!notesPanel.classList.contains("open")));
  $("closeNotes").addEventListener("click", () => setNotesPanel(false));

  // The Templates Card drops from the top edge over the logo button, which
  // pops up out of its way; the nav card it opens from closes as it drops.
  const templatesCard = $("templatesCard");
  function setTemplatesCard(open) {
    if (open) setNavCard(false);
    templatesCard.classList.toggle("show", open);
    templatesCard.inert = !open;
    $("tmplToggle").classList.toggle("on", open);
    $("tmplToggle").setAttribute("aria-expanded", String(open));
  }
  templatesCard.inert = true;
  $("tmplToggle").addEventListener("click", () => setTemplatesCard(!templatesCard.classList.contains("show")));
  // A press off the card closes it — except in the node details flyout and
  // its Task Card, where the template just opened from the card is edited.
  document.addEventListener("pointerdown", (e) => {
    if (!templatesCard.classList.contains("show")) return;
    if (e.target.closest && e.target.closest("#templatesCard, #tmplToggle, #inspector, #taskCard")) return;
    setTemplatesCard(false);
  }, true);
  $("addTmpl").addEventListener("click", addTemplate);

  const detailsBox = $("insDetails");
  detailsBox.addEventListener("input", () => { sizeDetails(); $("detailsHint").textContent = "unsaved"; });
  detailsBox.addEventListener("blur", commitDetails);
  detailsBox.addEventListener("click", (e) => clickChecklistMarker(detailsBox, e));
  detailsBox.addEventListener("keydown", (e) => {
    if (continueChecklist(detailsBox, e) || toggleChecklistMarker(detailsBox, e)) return;
    if (e.key === "Escape") {
      e.stopPropagation();
      if (detailsFor && nodeOf(detailsFor)) detailsBox.value = nodeOf(detailsFor).details || "";
      sizeDetails();
      detailsBox.blur();
    } else if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      commitDetails();
      detailsBox.blur();
    }
  });

  const notesBox = $("insNotes");
  notesBox.addEventListener("input", () => { sizeNotes(); $("notesHint").textContent = "unsaved"; });
  notesBox.addEventListener("blur", commitNotes);
  notesBox.addEventListener("click", (e) => clickChecklistMarker(notesBox, e));
  notesBox.addEventListener("keydown", (e) => {
    if (continueChecklist(notesBox, e) || toggleChecklistMarker(notesBox, e)) return;
    if (e.key === "Escape") {
      e.stopPropagation();
      if (notesFor && nodeOf(notesFor)) notesBox.value = nodeOf(notesFor).notes || "";
      sizeNotes();
      notesBox.blur();
    } else if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      commitNotes();
      notesBox.blur();
    }
  });

  // description editing
  const titleBox = $("insTitle");
  titleBox.addEventListener("blur", commitEdit);
  titleBox.addEventListener("input", () => sizeBox(titleBox));
  titleBox.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      commitEdit();
      titleBox.blur();
    } else if (e.key === "Tab" && !e.shiftKey && !e.ctrlKey && !e.altKey && !e.metaKey
               && notesBox.offsetParent) {
      // Tab hops straight to the Notes box, past the buttons and rows between.
      e.preventDefault();
      commitEdit();
      notesBox.focus();
    } else if (e.key === "Escape") {
      e.stopPropagation();
      const discard = freshTask && freshTask === editing;
      if (editing && nodeOf(editing)) titleBox.value = nodeOf(editing).description;
      sizeBox(titleBox);
      titleBox.blur();
      // The add was the last history step, so popping it puts the board back
      // exactly as it was before N, with nothing left over to undo.
      if (discard && history.length) {
        build(history.pop(), { keepView: true, keepFilter: true, animate: true });
        setDirty(true);
        note("New task discarded.");
      }
    }
  });
  titleBox.addEventListener("blur", () => { freshTask = null; });

  // Ctrl+J / Ctrl+K in any textarea move the cursor down / up one typed line,
  // landing at the end of that line. Captured so the browser's own Ctrl+J
  // (Downloads) and Ctrl+K (search) never fire while typing.
  document.addEventListener("keydown", (e) => {
    const box = e.target;
    if (!box || box.tagName !== "TEXTAREA") return;
    if (!e.ctrlKey || e.shiftKey || e.altKey || e.metaKey || e.isComposing) return;
    const k = e.key.toLowerCase();
    if (k !== "j" && k !== "k") return;
    e.preventDefault();
    const v = box.value, at = box.selectionEnd;
    let to;
    if (k === "j") {
      const nl = v.indexOf("\n", at);
      if (nl < 0) to = v.length;
      else {
        const next = v.indexOf("\n", nl + 1);
        to = next < 0 ? v.length : next;
      }
    } else {
      const lineStart = v.lastIndexOf("\n", box.selectionStart - 1) + 1;
      to = lineStart === 0 ? 0 : lineStart - 1;   // the previous line's end sits just before this line's newline
    }
    box.setSelectionRange(to, to);
  }, true);

  document.addEventListener("keydown", (e) => {
    const typing = e.target && (e.target.tagName === "TEXTAREA" || e.target.tagName === "INPUT");
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "s") {
      e.preventDefault();
      if (dirty) (fileHandle ? runSave() : saveAs());
      return;
    }
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "z" && !typing) {
      e.preventDefault();
      undo();
      return;
    }
    if ((e.key === "Delete" || e.key === "Backspace") && !typing && selEdge) {
      e.preventDefault();
      deleteEdge();
    }
  });

  $("dupNode").addEventListener("click", () => {
    setMoreMenu(false);
    if (!selected) return;
    const src = nodeOf(selected);
    if (!src || src.synthetic) return;
    if (src.gate || src.kids.length) { duplicateNode(); return; }
    beginDupe(src.uuid);
  });
  $("makeTmpl").addEventListener("click", () => {
    setMoreMenu(false);
    if (selected) makeTemplateFrom(selected);
  });
  $("reactNode").addEventListener("click", () => {
    setMoreMenu(false);
    const n = selected && nodeOf(selected);
    if (n && !n.synthetic && !n.template) reactivate(n.uuid, short(n.uuid));
  });
  $("delNode").addEventListener("click", deleteNodeClicked);
  $("delEdge").addEventListener("click", deleteEdge);
  $("rankEdge").addEventListener("click", rankEdge);
  $("closeEdge").addEventListener("click", clearEdge);

  window.addEventListener("beforeunload", (e) => {
    if (!dirty) return;
    if (fileHandle || checklistHandle) { try { runSave(); } catch (err) { /* best effort */ } }
    e.preventDefault();
    e.returnValue = "";
  });

  /* ---------- boot ---------- */

  // The header carries no counts — only the two things that mean the file
  // isn't what it looks like.
  function stats(g) {
    const bad = [];
    if (g.cyclic) bad.push("contains a loop");
    if (g.dropped) bad.push("dropped " + plural(g.dropped, "bad link"));
    if (g.rankDropped) bad.push("dropped " + plural(g.rankDropped, "bad rank"));
    if (bidOrphans) bad.push("dropped " + plural(bidOrphans, "task") + " missing from the checklist");
    const box = $("warn");
    box.textContent = bad.join(" · ");
    box.hidden = bad.length === 0;
    const drawn = g.edges.some((e) => e.loop);
    box.classList.toggle("live", drawn);
    box.title = drawn
      ? "Hover to light up the loop, click to zoom to it. One of the links in red has to go."
      : (g.cyclic ? "The loop is in work that isn't drawn — show finished work to see it." : "");
    if (!drawn) showLoop(false);
  }

  // Paint the ring on hover. The arrowheads follow from CSS, so there is nothing
  // to swap back afterwards.
  function showLoop(on) {
    boardClasses.toggle("showloop", !!on);
  }

  function setFileTag(name) {
    const tag = $("fileTag");
    tag.textContent = name || "no file linked";
    tag.classList.toggle("nofile", !name);
    tag.title = name ? "Edits save straight to " + name : "Edits live in the page only";
  }

  let lastGood = null;

  // Never let a failed render leave an empty canvas: say what went wrong and
  // put the last graph that worked back on screen.
  function safeBuild(raw, opts, what) {
    try {
      build(raw, opts);
      return true;
    } catch (err) {
      console.error("Flowline: " + (what || "render") + " failed", err);
      if (lastGood && lastGood !== raw) {
        try { build(lastGood); } catch (e2) { /* nothing more we can do */ }
      }
      toast("Couldn't draw the graph (" + (what || "render") + "): "
        + (err && err.message ? err.message : String(err)), true);
      return false;
    }
  }

  function build(raw, opts) {
    opts = opts || {};
    const before = opts.animate ? positionsNow() : null;
    const anchor = opts.keepView ? anchorNow(opts.hold || opts.select || selected) : null;
    if (linking) {
      linking = null;
      boardClasses.remove("linking");
      $("linkbar").classList.remove("show");
      $("ghost").removeAttribute("d");
    }
    if (rankPick) {
      rankPick = null;
      boardClasses.remove("linking");
      $("linkbar").classList.remove("show", "rankpick");
    }
    if (!opts.keepView) { prereqFor = null; groupTunnelVisionFor = null; }   // a newly opened or closed file shows whole
    groupTunnelVisionColumns = groupTunnelVisionFor ? wholeBoardColumns(raw) : null;
    const g = layout(parse(raw));
    if (before) captureGhosts(g); else clearGhosts();
    G = g;
    chainCache = null;
    selected = null;
    editing = null;
    selEdge = null;
    $("edgeCard").classList.remove("show");
    $("inspector").classList.remove("show");
    $("taskCard").classList.remove("show");
    render(g);
    if (tunnelVisionPick) refreshTvPick();
    drawTunnel();
    if (tunnelVisionReopen && !tunnelVisionShown) {
      const pick = tunnelVisionRemembered();   // empty until a bid holding the pick has loaded
      if (pick.length) openTunnel(pick);
    }
    stats(g);
    refreshFilter();
    refreshSnoozeFilter();
    refreshPrereqs();
    refreshGroupTunnelVision();
    buildNotesList();
    buildTmplList();
    updateFitNextUp();
    runSearch(query, true);
    let shift = null;
    if (opts.keepView) {
      const was = { x: tf.x, y: tf.y, k: tf.k };
      // With Fit Next Up on, the view follows the band rather than holding
      // the anchor still.
      const placed = viewMode === "nextUp" ? placeBand() : holdAnchor(anchor);
      if (placed
          && (tf.x !== was.x || tf.y !== was.y || tf.k !== was.k) && before) {
        shift = { x0: was.x, y0: was.y, k0: was.k, x1: tf.x, y1: tf.y, k1: tf.k };
        tf.x = was.x; tf.y = was.y; tf.k = was.k;   // animateFrom walks it across
      }
      applyTf();
    } else openingView();
    // The Temporary Group Flyout stays open across a rebuild while its group
    // still has anything parked in it.
    if (tgOpen && tgMembers(tgOpen).length) { drawTgPanel(); markTgSel(); }
    else closeTgPanel();
    if (opts.select && g.allById.has(opts.select)) openDetails(opts.select);
    if (before) animateFrom(before, shift);
    else if (shift) { tf.x = shift.x1; tf.y = shift.y1; tf.k = shift.k1; applyTf(); }
    if (!gNodes.childNodes.length && !cardNodes.childNodes.length && !gGroups.childNodes.length
        && !gGates.childNodes.length && g.nodes.length) {
      throw new Error("layout produced " + g.nodes.length + " nodes but nothing was drawn");
    }
    $("emptyHint").hidden = !!checklistHandle || fromScratch || !CAN_SAVE_FILES || g.allNodes.some((n) => !n.synthetic);
    lastGood = raw;
  }

  build(EMPTY);
  drawChecklistButton();
  restoreLink();
  // Re-wrap labels once the webfonts land, since text measurement changes.
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(() => {
      const src = lastGood || EMPTY;
      const untouched = openedView && tf.x === openedView.x && tf.y === openedView.y
        && tf.k === openedView.k;
      if (safeBuild(src, { keepView: true, keepFilter: true }, "re-measuring after fonts loaded")
          && untouched) openingView();
    });
  }
})();
