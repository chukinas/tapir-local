"""Build the bid-checklist directed graph from the master checklist.

Writes bid_checklist_graph.json next to this script, and re-embeds the graph
into bid_checklist_graph.html if that file is present.

Run:  python build_graph.py
"""

import json, os, sys, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
CANDIDATES = [
    os.path.join(HERE, "..", "estimating_process", "checklist_master.json"),
    "/mnt/user-data/uploads/claude_estimating_context/estimating_process/checklist_master.json",
]
SRC = next((os.path.normpath(c) for c in CANDIDATES if os.path.exists(c)), None)
if SRC is None:
    raise SystemExit("checklist_master.json not found; tried:\n  " + "\n  ".join(CANDIDATES))

OUT_JSON = os.path.join(HERE, "bid_checklist_graph.json")
OUT_HTML = os.path.join(HERE, "bid_checklist_graph.html")
NS = uuid.UUID("6f2a1c30-9b4e-5d81-a0c7-3e5b1d9f4a20")

master = json.load(open(SRC, encoding="utf-8"))

# section label -> category
CAT = {
    "Easy Initial": "phase:intake",
    "Location": "phase:intake",
    "Labor": "phase:labor",
    "Review Broad Scope": "phase:scope-review",
    "Specs": "phase:specs",
    "Dates": "phase:dates",
    "Project Parameters": "phase:parameters",
    "Accubid initial stuff": "phase:accubid-setup",
    "Contract Stuff": "phase:contract",
    "RFI": "phase:rfi",
    "Devices and Receptacles": "system:devices",
    "Demolition": "system:demolition",
    "Distribution": "system:distribution",
    "Fire Alarm": "system:fire-alarm",
    "Nurse Call": "system:nurse-call",
    "Generator": "system:generator",
    "Rigging": "system:rigging",
    "Major Medical Equipment": "system:medical-equipment",
    "Lightning Protection": "system:lightning-protection",
    "Plumbing": "system:plumbing",
    "Mechanical": "system:mechanical",
    "Temp Power & Light": "system:temp-power",
    "Access Controls & Security": "system:security",
    "Low Voltage": "system:low-voltage",
    "Lighting": "system:lighting",
    "Takeoff Checks": "phase:takeoff-qc",
    "Other Accubid": "phase:pricing",
    "Bid Proposal": "phase:proposal",
    "Post-Review": "phase:review",
    "Send Bid": "phase:send",
}

# labels too generic to stand alone in a graph node
GENERIC = {
    "takeoff", "review quote", "review", "send", "accubid counts",
    "accubid takeoff", "receive quote", "ceiling heights and types",
}

sections = master["sections"]
nodes, index = [], {}

for si, sec in enumerate(sections):
    slabel = sec["label"]
    cat = CAT[slabel]
    for ti, task in enumerate(sec["tasks"]):
        label = task if isinstance(task, str) else task["label"]
        desc = f"{slabel}: {label}" if label.strip().lower() in GENERIC else label
        u = str(uuid.uuid5(NS, f"{slabel}|{label}"))
        index[(si, ti)] = u
        node = {"uuid": u, "description": desc}
        if cat.startswith("system:"):      # only system tags reach the graph
            node["tags"] = [cat]
        nodes.append(node)

assert len({n["uuid"] for n in nodes}) == len(nodes), "uuid collision"

S = {sec["label"]: i for i, sec in enumerate(sections)}
INTAKE, LOC, LAB, SCOPE, SPEC, DATE, PARAM, ACC, CONTRACT, RFI = (
    S["Easy Initial"], S["Location"], S["Labor"], S["Review Broad Scope"], S["Specs"],
    S["Dates"], S["Project Parameters"], S["Accubid initial stuff"], S["Contract Stuff"], S["RFI"])
DEV, DEMO, DIST, FA, NC, GEN, RIG, MED, LP = (
    S["Devices and Receptacles"], S["Demolition"], S["Distribution"], S["Fire Alarm"],
    S["Nurse Call"], S["Generator"], S["Rigging"], S["Major Medical Equipment"],
    S["Lightning Protection"])
PLB, MECH, TEMP, SEC, LV, LIGHT = (
    S["Plumbing"], S["Mechanical"], S["Temp Power & Light"],
    S["Access Controls & Security"], S["Low Voltage"], S["Lighting"])
QC, PRICE, PROP, POST, SEND = (
    S["Takeoff Checks"], S["Other Accubid"], S["Bid Proposal"],
    S["Post-Review"], S["Send Bid"])

E = []
def link(a, b):
    E.append((a, b))
def chain(sec, idxs):
    for a, b in zip(idxs, idxs[1:]):
        link((sec, a), (sec, b))

# --- intake -------------------------------------------------------------
chain(SCOPE, [0, 1])                       # bid invite emails -> review the site
for t in (0, 1, 2):
    link((SCOPE, 0), (INTAKE, t))          # invite -> salesperson / start date / bid method
for t in (0, 1, 2):
    link((SCOPE, 0), (DATE, t))            # invite -> RFIs due / job walk / bid due
link((SCOPE, 1), (INTAKE, 3))              # review the site -> review photos
link((SCOPE, 1), (LOC, 0))                 # -> google maps link
link((SCOPE, 1), (SCOPE, 2))               # -> review orig docs
for t in (3, 4):
    link((SCOPE, 2), (DATE, t))            # orig docs -> project start / end
chain(LOC, [0, 1, 2])                      # maps -> street view -> site logistics
link((INTAKE, 3), (LOC, 2))                # photos -> site logistics
link((DATE, 1), (LOC, 2))                  # job walk -> site logistics

# --- labor --------------------------------------------------------------
link((LOC, 0), (LAB, 1))                   # address -> IBEW local
link((SCOPE, 2), (LAB, 0))                 # orig docs -> ballpark hours
link((LAB, 0), (LAB, 2))                   # ballpark hours -> union concessions
link((LAB, 1), (LAB, 2))
link((LAB, 1), (LAB, 4))                   # local -> labor ratios
link((LOC, 2), (LAB, 5))                   # site logistics -> labor impacts
link((DATE, 3), (LAB, 5))
link((DATE, 4), (LAB, 5))
link((SPEC, 2), (LAB, 3))                  # review specs -> off-hours work

# --- scope review / specs ----------------------------------------------
chain(SCOPE, [2, 3])                       # orig docs -> sheet index
link((SCOPE, 2), (SCOPE, 4))               # orig docs -> add-alts / breakouts
link((SCOPE, 3), (SPEC, 0))                # sheet index -> find specs
chain(SPEC, [0, 1, 2])                     # find -> transcribe -> review
link((SPEC, 2), (SPEC, 3))                 # review specs -> wiring methods
link((SPEC, 2), (SPEC, 4))                 # -> voltage drop
link((SPEC, 2), (PARAM, 0))                # -> ceiling heights and types
link((SCOPE, 3), (ACC, 0))                 # sheet index -> check accubid scales
for t in range(len(sections[CONTRACT]["tasks"])):
    link((SPEC, 2), (CONTRACT, t))         # review specs -> each contract item

# --- RFI ----------------------------------------------------------------
link((SPEC, 2), (RFI, 0))
link((SCOPE, 2), (RFI, 0))
link((DATE, 0), (RFI, 0))                  # RFIs due -> send
chain(RFI, [0, 1])

# --- takeoffs -----------------------------------------------------------
SCALES = (ACC, 0)
link(SCALES, (DEV, 2)); chain(DEV, [2, 0, 1])            # takeoff -> misc RFQ -> review quote
link(SCALES, (DEMO, 0))
link(SCALES, (DIST, 0)); chain(DIST, [0, 2, 3, 4, 5])    # one-line -> takeoff -> counts -> RFQ -> quote
link((DIST, 0), (DIST, 1))                               # one-line -> transformers suspended?
link((DIST, 5), (DIST, 6))                               # gear quote -> no double-counted CBs
link(SCALES, (FA, 0)); chain(FA, [0, 1, 2, 3])
link(SCALES, (NC, 0)); chain(NC, [0, 1]); chain(NC, [0, 2, 3])
link(SCALES, (GEN, 1)); chain(GEN, [1, 0, 2])
link((DIST, 0), (GEN, 1))
link((DIST, 1), (RIG, 0))                                # suspended transformers -> rigging
link((DIST, 3), (RIG, 0))
chain(RIG, [0, 1, 2, 3])
link(SCALES, (MED, 0)); link((DIST, 0), (MED, 0))
link(SCALES, (LP, 0)); chain(LP, [0, 1, 2])
link(SCALES, (PLB, 0)); chain(PLB, [0, 1, 2])
link((SPEC, 2), (MECH, 0)); chain(MECH, [0, 1, 2, 3]); link(SCALES, (MECH, 3))
link(SCALES, (TEMP, 0))
link(SCALES, (SEC, 0)); chain(SEC, [0, 1])
link(SCALES, (LV, 0)); chain(LV, [0, 1])

# lighting
link((SCOPE, 2), (LIGHT, 0))               # orig docs -> site lighting in scope?
link((LIGHT, 0), (LIGHT, 1))               # -> count lights
link(SCALES, (LIGHT, 1))
link((LIGHT, 0), (LIGHT, 2))               # in scope? -> select lighting rep(s)
link((LIGHT, 1), (LIGHT, 3))               # counts -> draft lighting counts doc
link((LIGHT, 3), (LIGHT, 4))               # -> RFQ to vendors
link((LIGHT, 2), (LIGHT, 5)); link((LIGHT, 3), (LIGHT, 5))   # rep selection + doc -> RFQ to reps
link((LIGHT, 4), (LIGHT, 9)); link((LIGHT, 5), (LIGHT, 9))   # RFQs -> review quote
link((LIGHT, 1), (LIGHT, 7))               # counts -> remote drivers?
link((SCOPE, 2), (LIGHT, 8))               # orig docs -> existing fixtures reinstalled?
link((LIGHT, 1), (LIGHT, 6))               # counts -> take off lighting
link((LIGHT, 7), (LIGHT, 6)); link((LIGHT, 8), (LIGHT, 6))

# contract terms that steer vendor RFQs
link((CONTRACT, 1), (DIST, 4))             # Buy American -> gear RFQ
link((CONTRACT, 1), (LIGHT, 4))            # Buy American -> lighting RFQ
link((CONTRACT, 3), (LAB, 5))              # ICRA -> labor impacts

# --- takeoff QC ---------------------------------------------------------
TAKEOFFS = [(DEV, 2), (DEMO, 0), (DIST, 2), (FA, 1), (NC, 1), (GEN, 1), (MED, 0),
            (LP, 0), (PLB, 2), (MECH, 3), (TEMP, 0), (SEC, 0), (LV, 0), (LIGHT, 6)]
for t in TAKEOFFS:
    for chk in (4, 5, 6):                  # every takeoff -> the three cleanup sweeps
        link(t, (QC, chk))
for chk in (4, 5, 6):
    link((QC, chk), (QC, 7))               # sweeps -> move items to "DELETED TAKEOFF"
link((PARAM, 0), (QC, 0))                  # ceiling heights -> ceiling check
link((SPEC, 4), (QC, 1))                   # voltage drop spec -> voltage drop check
link((SPEC, 3), (QC, 2))                   # wiring methods -> EMT vs MC vs AC
link((DIST, 2), (QC, 3))                   # distribution takeoff -> panel schedule skim

# --- pricing ------------------------------------------------------------
for t in (0, 1, 2, 3, 7):
    link((QC, t), (PRICE, 0))              # QC complete -> set up bid summaries
link((PRICE, 0), (PRICE, 1))               # -> run pricing
link((PRICE, 1), (PRICE, 2))               # -> check for red boxes
link((PRICE, 1), (PRICE, 3))               # -> look for standouts
link((PRICE, 1), (PRICE, 12))              # -> review Eqpmt tab
link((LAB, 4), (PRICE, 4))                 # ratios -> confirm teamsize
link((LAB, 1), (PRICE, 5))                 # local -> confirm labor rates
link((LAB, 2), (PRICE, 5))                 # union concessions -> labor rates
link((LAB, 3), (PRICE, 5))                 # off-hours work -> labor rates
link((LAB, 0), (PRICE, 6))                 # ballpark hours -> compare actual vs estimate
link((PRICE, 4), (PRICE, 6)); link((PRICE, 5), (PRICE, 6))
link((PRICE, 6), (PRICE, 7))               # -> check total hours with PM
link((PRICE, 7), (PRICE, 8)); link((LAB, 5), (PRICE, 8))     # -> IncLb (labor impacts)
link((PRICE, 7), (PRICE, 9))               # -> IndLb
link((RIG, 3), (PRICE, 10))                # rigging cost -> Subs tab
QUOTES = [(DEV, 1), (DIST, 5), (FA, 3), (NC, 3), (GEN, 2), (LP, 2),
          (SEC, 1), (LV, 1), (LIGHT, 9)]
for q in QUOTES:
    link(q, (PRICE, 13))                   # reviewed quotes -> QtMat tab
link((DIST, 6), (PRICE, 13))
link((PRICE, 13), (PRICE, 14))             # QtMat -> quoted material extension is zero
for t in (2, 4, 5, 6, 8):
    link((CONTRACT, t), (PRICE, 11))       # tax status, textura, BIM, warranties, attic stock -> GenExp
link((LAB, 1), (PRICE, 16))                # local -> permits and inspections
link((PRICE, 11), (PRICE, 16))
for t in (2, 3, 8, 9, 10, 11, 12, 14):
    link((PRICE, t), (PRICE, 15))          # every priced tab -> total markup
link((CONTRACT, 0), (PRICE, 15))           # RACP -> total markup
link((CONTRACT, 7), (PRICE, 15))           # liquidated damages -> total markup
link((PRICE, 15), (PRICE, 17)); link((PRICE, 16), (PRICE, 17))   # -> set variant to final price

# --- proposal -----------------------------------------------------------
link((QC, 7), (PROP, 1))                   # clean takeoff -> group ext by system/dwg
link((PROP, 1), (PROP, 0))                 # -> scope of work
link((RFI, 1), (PROP, 0))                  # RFI answers -> scope of work
for t in (2, 3, 6):
    link((PROP, 0), (PROP, t))             # SOW -> furnish/provide, periods, exclusions
link((SCOPE, 3), (PROP, 7))                # sheet index -> verify current drawings
link((PRICE, 17), (PROP, 8))               # final price -> prices
link((SCOPE, 4), (PROP, 8))                # add-alts/breakouts -> prices
link((PROP, 8), (PROP, 4)); link((PROP, 8), (PROP, 5))   # prices -> sent-date, filename date
for t in (2, 3, 4, 5, 6, 7, 8):
    link((PROP, t), (POST, 0))             # proposal complete -> estimate review date
link((POST, 0), (POST, 1))                 # -> estimate approved by
link((POST, 1), (POST, 2)); link((POST, 1), (POST, 3))   # -> update TOC, check field values

# --- send ---------------------------------------------------------------
link((POST, 2), (SEND, 0)); link((POST, 3), (SEND, 0))
link((SEND, 0), (SEND, 1))                 # customer folders -> print to PDF
link((SEND, 1), (SEND, 2))                 # -> send bid to customer(s)
# Deliberately NOT prerequisites of "Send bid to customer(s)": the salesperson,
# the bid method and the bid due date are context for the send, not work that
# has to finish first.
for t in (3, 4, 5, 6):
    link((SEND, 2), (SEND, t))             # sent -> tracker fields, followup flag, check email
    link((SEND, t), (SEND, 7))             # -> mark Action Item complete

# --- renames ------------------------------------------------------------
# Display text only. The uuid stays derived from the source label, so renaming
# here never breaks an existing node's identity.
RENAMES = {
    (SEND, 7): "ProjectHQ: complete action item",   # was "mark Action Item complete"
}

for key, text in RENAMES.items():
    target = index.get(key)
    if target is None:
        raise SystemExit("rename target %r no longer exists in the master checklist" % (key,))
    next(n for n in nodes if n["uuid"] == target)["description"] = text

# --- merges -------------------------------------------------------------
# Several checklist tasks that are really one action in practice. Each entry
# collapses its members into a single node; edges to or from any member are
# redirected to the merged node, and edges that become self-loops are dropped.
MERGES = [
    {
        "label": "Estimating Tracker: Submit",
        "category": "phase:send",
        # Date Estimate Sent / Estimate Amount / mark yellow for followup
        "members": [(SEND, 3), (SEND, 4), (SEND, 5)],
    },
]

for m in MERGES:
    member_ids = {index[k] for k in m["members"]}
    merged = str(uuid.uuid5(NS, "merged|" + m["label"]))
    first = min(i for i, n in enumerate(nodes) if n["uuid"] in member_ids)
    nodes[:] = [n for n in nodes if n["uuid"] not in member_ids]
    merged_node = {"uuid": merged, "description": m["label"]}
    if m.get("category", "").startswith("system:"):
        merged_node["tags"] = [m["category"]]
    nodes.insert(first, merged_node)
    for k, v in list(index.items()):
        if v in member_ids:
            index[k] = merged

edges, seen = [], set()
for a, b in E:
    fa, tb = index[a], index[b]
    if fa == tb or (fa, tb) in seen:
        continue
    seen.add((fa, tb))
    edges.append({"from": fa, "to": tb})

graph = {"nodes": nodes, "edges": edges}

# The viewer edits bid_checklist_graph.json directly and this script cannot see
# those edits — it rebuilds from checklist_master.json. Overwriting would throw
# away hand-made nodes, links and tags, so it takes an explicit flag.
FORCE = "--force" in sys.argv
if os.path.exists(OUT_JSON) and not FORCE:
    existing = json.load(open(OUT_JSON, encoding="utf-8"))
    raise SystemExit(
        "Refusing to overwrite %s\n"
        "  on disk:     %d nodes, %d edges (may include edits made in the viewer)\n"
        "  would write: %d nodes, %d edges regenerated from checklist_master.json\n"
        "Re-run with --force only if you mean to discard the existing graph."
        % (OUT_JSON, len(existing.get("nodes", [])), len(existing.get("edges", [])),
           len(nodes), len(edges)))

json.dump(graph, open(OUT_JSON, "w", encoding="utf-8"), indent=2)


def embed(path, g):
    """Replace the SEED literal inside the viewer with the current graph."""
    if not os.path.exists(path):
        return False
    html = open(path, encoding="utf-8").read()
    start, stop = html.find("  const SEED = {"), html.find("\n  const NS = ")
    if start < 0 or stop < 0:
        raise SystemExit("could not locate the SEED block in " + path)
    body = ["  const SEED = {", "    nodes: ["]
    body += ["      " + json.dumps(n, ensure_ascii=False) + ("," if i < len(g["nodes"]) - 1 else "")
             for i, n in enumerate(g["nodes"])]
    body += ["    ],", "    edges: ["]
    body += ["      " + json.dumps(e, ensure_ascii=False) + ("," if i < len(g["edges"]) - 1 else "")
             for i, e in enumerate(g["edges"])]
    body += ["    ]", "  };"]
    open(path, "w", encoding="utf-8").write(html[:start] + "\n".join(body) + html[stop:])
    return True


print("viewer updated:" if embed(OUT_HTML, graph) else "viewer not found:", OUT_HTML)

# --- sanity checks ------------------------------------------------------
ids = {n["uuid"] for n in nodes}
adj = {i: [] for i in ids}
indeg = {i: 0 for i in ids}
for e in edges:
    assert e["from"] in ids and e["to"] in ids
    adj[e["from"]].append(e["to"])
    indeg[e["to"]] += 1
order, q = [], [i for i in ids if indeg[i] == 0]
while q:
    n = q.pop()
    order.append(n)
    for m in adj[n]:
        indeg[m] -= 1
        if indeg[m] == 0:
            q.append(m)
by = {n["uuid"]: n for n in nodes}
print("nodes", len(nodes), "edges", len(edges))
print("acyclic:", len(order) == len(ids))
iso = [by[i]["description"] for i in ids if not adj[i] and all(e["to"] != i for e in edges)]
print("isolated:", iso)
roots = [by[e]["description"] for e in ids if all(x["to"] != e for x in edges)]
print("sources:", roots)
leaves = [by[e]["description"] for e in ids if not adj[e]]
print("sinks:", leaves)
cats = {}
for n in nodes:
    for t in n.get("tags", []):
        cats[t] = cats.get(t, 0) + 1
print("tags:", len(cats))
for k, v in sorted(cats.items()):
    print("  ", k, v)

# depth report
layer = {i: 0 for i in ids}
for n in order:
    for m in adj[n]:
        layer[m] = max(layer[m], layer[n] + 1)
print("depth:", max(layer.values()) + 1)
from collections import Counter
print("widest layer:", Counter(layer.values()).most_common(3))
