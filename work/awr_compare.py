#!/usr/bin/env python3
"""awr_compare.py — put the key sections of two AWR HTML reports side by side.

Usage (on your Mac, in the kit folder):
    python3 work/awr_compare.py results/awr_13_14.html results/awr_23_24.html [--threshold=1.5]
    # -> results/evidence/awr_compare_13_14_vs_23_24.html   (open it in a browser)
    # B/A cells are shaded when B >= threshold x A or B <= A / threshold.

For each section, rows are matched by their key (event name, statistic, sql_id, segment)
and shown as   A | B | B/A.   A is the first report (baseline), B the second (armed).

Caveats when reading it:
  * SQL and segment sections in AWR are TOP-N lists: "-" means "not in that report's top N",
    not "zero". Check the other SQL sections or @top_sql before concluding anything.
  * Throughput differs between phases, so totals and per-second values partly move with it.
    Per-transaction / per-execution values compare the WORK done per unit and are fairer.
"""
import sys, os, re
from html.parser import HTMLParser


class Tables(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tables, self.cur, self.row, self.cell = [], None, None, None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "table":
            self.cur = {"summary": a.get("summary", ""), "rows": []}
            self.tables.append(self.cur)
        elif tag == "tr" and self.cur is not None:
            self.row = []
            self.cur["rows"].append(self.row)
        elif tag in ("td", "th") and self.row is not None:
            self.cell = ""

    def handle_endtag(self, tag):
        if tag in ("td", "th") and self.cell is not None:
            self.row.append(" ".join(self.cell.split()))
            self.cell = None

    def handle_data(self, d):
        if self.cell is not None:
            self.cell += d


def load(path):
    p = Tables()
    with open(path, encoding="utf-8", errors="replace") as f:
        p.feed(f.read())
    return p.tables


def find(tables, summary_part):
    for t in tables:
        if summary_part.lower() in t["summary"].lower() and len(t["rows"]) > 1:
            return t["rows"][0], t["rows"][1:]
    return None, []


def num(s):
    if s is None:
        return None
    s = s.replace(",", "").strip()
    m = re.fullmatch(r"(-?[\d.]+)\s*(ns|us|ms|s)?", s)
    if not m:
        return None
    v = float(m.group(1))
    unit = m.group(2)
    return v * {"ns": 1e-6, "us": 1e-3, "ms": 1.0, "s": 1e3}[unit] if unit else v  # times -> ms


def ratio(a, b):
    a, b = num(a), num(b)
    if a is None or b is None:
        return ""
    if a == 0:
        return "new" if b else "="
    return f"{b / a:.2f}x"


# (title, AWR table summary text, key columns, value columns, extra text column)
SECTIONS = [
    ("Load Profile", "load profile", [0], ["Per Second", "Per Transaction", "Per Exec"], None),
    ("Top 10 foreground events", "top 10 wait events", ["Event"],
     ["Waits", "Total Wait Time (sec)", "Avg Wait", "% DB time"], "Wait Class"),
    ("Time model", "time model statistics", ["Statistic Name"], ["Time (s)", "% of DB Time"], None),
    ("Key instance activity", "Key Instance activity", ["Statistic"], ["per Second", "per Trans"], None),
    ("SQL ordered by Elapsed Time", "top SQL by elapsed time", ["SQL Id"],
     ["Executions", "Elapsed Time per Exec (s)", "Elapsed Time (s)", "%Total"], "SQL Text"),
    ("SQL ordered by Gets", "top SQL by buffer gets", ["SQL Id"],
     ["Executions", "Gets per Exec", "Buffer Gets", "%Total"], "SQL Text"),
    ("SQL ordered by Executions", "top SQL by number of executions", ["SQL Id"],
     ["Executions", "Rows Processed", "Rows per Exec"], "SQL Text"),
    ("Segments by Logical Reads", "top segments by logical reads", ["Owner", "Object Name", "Subobject Name"],
     ["Logical Reads", "%Total"], "Obj. Type"),
    ("Segments by Physical Reads", "top segments by physical reads.", ["Owner", "Object Name", "Subobject Name"],
     ["Physical Reads", "%Total"], "Obj. Type"),
    ("Segments by Table Scans", "top segments by table scans", ["Owner", "Object Name", "Subobject Name"],
     ["Table Scans", "%Total"], "Obj. Type"),
]


def index(header, rows, keys, vals, extra):
    def col(name):
        if isinstance(name, int):
            return name
        return header.index(name) if name in header else None
    kc = [col(k) for k in keys]
    vc = {v: col(v) for v in vals}
    ec = col(extra) if extra else None
    out = {}
    for r in rows:
        if any(c is None or c >= len(r) for c in kc):
            continue
        k = " ".join(r[c] for c in kc if r[c]).strip()
        if not k:
            continue
        out[k] = {
            "vals": {v: (r[c] if c is not None and c < len(r) else None) for v, c in vc.items()},
            "extra": r[ec] if ec is not None and ec < len(r) else "",
        }
    return out, [v for v, c in vc.items() if c is not None]


def section(ta, tb, title, summ, keys, vals, extra):
    """Returns (title, cols, rows, extra) or (title, None, None, None) if missing.
    Each row: (key, [a values], [b values], [(ratio text, ratio float or None)], extra text)."""
    ha, ra = find(ta, summ)
    hb, rb = find(tb, summ)
    if ha is None and hb is None:
        return title, None, None, None
    ia, va = index(ha or [], ra, keys, vals, extra) if ha else ({}, [])
    ib, vb = index(hb or [], rb, keys, vals, extra) if hb else ({}, [])
    cols = [v for v in vals if v in va or v in vb]
    order = list(ia) + [k for k in ib if k not in ia]
    rows = []
    for k in order:
        a = ia.get(k, {"vals": {}, "extra": ""})
        b = ib.get(k, {"vals": {}, "extra": ""})
        av = [a["vals"].get(c) or "-" for c in cols]
        bv = [b["vals"].get(c) or "-" for c in cols]
        rv = []
        for c in cols:
            x, y = num(a["vals"].get(c)), num(b["vals"].get(c))
            rv.append((ratio(a["vals"].get(c), b["vals"].get(c)),
                       (y / x) if (x not in (None, 0) and y is not None) else None))
        rows.append((k, av, bv, rv, (a["extra"] or b["extra"])))
    return title, cols, rows, extra


CSS = """
:root{--bg:#f6f7f9;--sheet:#fff;--ink:#1b2430;--muted:#5d6b7a;--rule:#d5dbe2;
  --up:#fbe3d6;--up-ink:#8a3a0e;--down:#dcebfb;--down-ink:#174a85;--head:#eef1f5}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){--bg:#141b22;--sheet:#1b242d;--ink:#e3e9ef;
  --muted:#9aa9b8;--rule:#2d3a47;--up:#4a2a17;--up-ink:#f5bf9b;--down:#18324d;--down-ink:#a9cdf5;--head:#212c37}}
:root[data-theme="dark"]{--bg:#141b22;--sheet:#1b242d;--ink:#e3e9ef;--muted:#9aa9b8;--rule:#2d3a47;
  --up:#4a2a17;--up-ink:#f5bf9b;--down:#18324d;--down-ink:#a9cdf5;--head:#212c37}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:14px/1.5 -apple-system,system-ui,"Segoe UI",sans-serif}
main{max-width:1500px;margin:0 auto;padding:24px 16px 64px}
h1{font-size:1.5rem;margin:0 0 8px}
h2{font-size:1.1rem;margin:32px 0 8px}
.meta,.note{color:var(--muted);font-size:.9rem}
.meta code{font-size:.85rem}
nav{position:sticky;top:0;background:var(--bg);padding:8px 0;border-bottom:1px solid var(--rule);z-index:2;
  display:flex;flex-wrap:wrap;gap:6px 14px;font-size:.88rem}
nav a{color:var(--ink);text-decoration:none;border-bottom:1px dotted var(--muted)}
.legend span{display:inline-block;padding:1px 8px;border-radius:4px;margin-right:6px}
.wrap{overflow-x:auto;background:var(--sheet);border:1px solid var(--rule);border-radius:8px}
table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums}
th,td{padding:5px 10px;border-bottom:1px solid var(--rule);text-align:right;white-space:nowrap}
th{background:var(--head);font-weight:600;position:sticky;top:0}
th.grp{text-align:center;border-left:2px solid var(--rule)}
td.k,th.k{text-align:left;font-family:ui-monospace,Menlo,monospace;font-size:.85rem}
td.x{text-align:left;color:var(--muted);white-space:normal;min-width:260px;font-size:.85rem}
td.g{border-left:2px solid var(--rule)}
td.up{background:var(--up);color:var(--up-ink);font-weight:600}
td.down{background:var(--down);color:var(--down-ink);font-weight:600}
td.na{color:var(--muted)}
tr:hover td{outline:1px solid var(--rule)}
.empty{padding:12px;color:var(--muted)}
"""


def esc(s):
    return (str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))


def render_html(fa, fb, secs, threshold):
    slug = lambda t: re.sub(r"[^a-z0-9]+", "-", t.lower()).strip("-")
    h = ['<!doctype html><html lang="en"><head><meta charset="utf-8">',
         '<meta name="viewport" content="width=device-width,initial-scale=1">',
         f"<title>AWR comparison</title><style>{CSS}</style></head><body><main>",
         "<h1>AWR comparison</h1>",
         f'<p class="meta">A (baseline): <code>{esc(fa)}</code><br>B (armed): <code>{esc(fb)}</code></p>',
         f'<p class="note legend">B/A shading: <span style="background:var(--up);color:var(--up-ink)">B ≥ {threshold:g}× A</span>'
         f'<span style="background:var(--down);color:var(--down-ink)">B ≤ {1/threshold:.2f}× A</span>'
         "“–” in SQL/segment sections = not in that report's top N (not zero). "
         "Per-second values move with throughput; per-transaction / per-exec compare work per unit.</p>",
         "<nav>" + "".join(f'<a href="#{slug(t)}">{esc(t)}</a>' for t, *_ in secs) + "</nav>"]
    for title, cols, rows, extra in secs:
        h.append(f'<h2 id="{slug(title)}">{esc(title)}</h2>')
        if cols is None or not rows:
            h.append('<div class="wrap"><div class="empty">No data in either report.</div></div>')
            continue
        n = len(cols)
        h.append('<div class="wrap"><table><thead><tr><th class="k" rowspan="2">key</th>')
        h.append(f'<th class="grp" colspan="{n}">A</th><th class="grp" colspan="{n}">B</th>'
                 f'<th class="grp" colspan="{n}">B / A</th>')
        if extra:
            h.append(f'<th class="k" rowspan="2">{esc(extra)}</th>')
        h.append("</tr><tr>")
        for _ in range(3):
            h.append("".join(f'<th{" class=grp" if i == 0 else ""}>{esc(c)}</th>' for i, c in enumerate(cols)))
        h.append("</tr></thead><tbody>")
        for k, av, bv, rv, ex in rows:
            tds = [f'<td class="k">{esc(k)}</td>']
            for grp in (av, bv):
                tds += [f'<td class="{"g " if i == 0 else ""}{"na" if v == "-" else ""}">{esc(v)}</td>'
                        for i, v in enumerate(grp)]
            for i, (txt, r) in enumerate(rv):
                cls = "g " if i == 0 else ""
                if r is not None and r >= threshold:
                    cls += "up"
                elif r is not None and r <= 1 / threshold:
                    cls += "down"
                tds.append(f'<td class="{cls}">{esc(txt)}</td>')
            if extra:
                tds.append(f'<td class="x">{esc(ex)}</td>')
            h.append("<tr>" + "".join(tds) + "</tr>")
        h.append("</tbody></table></div>")
    h.append("</main></body></html>")
    return "\n".join(h)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    threshold = 1.5
    for a in sys.argv[1:]:
        if a.startswith("--threshold="):
            threshold = float(a.split("=", 1)[1])
    if len(args) < 2:
        sys.exit(__doc__)
    fa, fb = args[0], args[1]
    ta, tb = load(fa), load(fb)
    tag = lambda f: os.path.basename(f).replace("awr_", "").replace(".html", "")
    out = args[2] if len(args) > 2 else os.path.join(
        os.path.dirname(fa), "evidence", f"awr_compare_{tag(fa)}_vs_{tag(fb)}.html")
    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    secs = [section(ta, tb, *s) for s in SECTIONS]
    with open(out, "w") as f:
        f.write(render_html(fa, fb, secs, threshold))
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
