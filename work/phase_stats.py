#!/usr/bin/env python3
"""phase_stats.py — per-phase statistics for one challenge, from results/results.csv.

Usage (on your computer, in the kit folder):
    python3 work/phase_stats.py            # challenge c01
    python3 work/phase_stats.py c03

Phases: the 'reference' runs + every label of the given challenge (armed, fixed, ...).
Only runs with the default lab parameters are used (10 W, 8 VU, 2 min ramp-up,
5 min, keying/thinking off); others are listed as EXCLUDED. warmup/test/diag are ignored.

Prints, per phase:
  1. n, mean, sample s (n-1), min, max, 95% CI (Student t), CV% for each metric,
     including per-transaction metrics (x_per_s / (tpm/60)).
  2. Run order + drift: least-squares slope of NOPM vs run number (% of mean per run).
  3. Outlier check: runs whose NOPM is > 25% away from the phase median,
     and the NOPM stats recomputed without them (sensitivity only — keep the run in results/).
  4. AWR vs HammerDB: (nopm - nopm_driver)/nopm_driver per run, flagged if > 5%.
Then the ratio of each phase mean to the reference mean.
"""
import csv, math, statistics, sys
from pathlib import Path

CH = sys.argv[1] if len(sys.argv) > 1 else "c01"
CSV = Path(__file__).resolve().parent.parent / "results" / "results.csv"
DEFAULT = dict(warehouses="10", vu="8", rampup_min="2", duration_min="5", keyandthink="off")
IGNORE = {"test", "warmup", "warmup2", "diag"}
T95 = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262}
OUTLIER_PCT = 25.0

RAW = ["nopm", "tpm", "nopm_driver", "tpm_driver", "rollbacks_per_min",
       "hard_parses_per_s", "logical_reads_per_s", "redo_kb_per_s"]
# derived per-transaction metrics: name -> function(row)
tps = lambda r: float(r["tpm"]) / 60.0
DERIVED = {
    "lreads_per_txn":    lambda r: float(r["logical_reads_per_s"]) / tps(r),
    "redo_kb_per_txn":   lambda r: float(r["redo_kb_per_s"]) / tps(r),
    "hparses_per_ktxn":  lambda r: 1000 * float(r["hard_parses_per_s"]) / tps(r),
    "rollback_pct_txn":  lambda r: 100 * float(r["rollbacks_per_min"]) / float(r["tpm"]),
    "awr_vs_hdb_nopm_%": lambda r: 100 * (float(r["nopm"]) - float(r["nopm_driver"])) / float(r["nopm_driver"]),
}

def val(r, k):
    return DERIVED[k](r) if k in DERIVED else float(r[k])

def describe(xs):
    n = len(xs); m = statistics.mean(xs)
    if n < 2:
        return dict(n=n, mean=m, s=float("nan"), min=m, max=m, lo=float("nan"), hi=float("nan"), cv=float("nan"))
    s = statistics.stdev(xs)                      # sample s, divides by n-1
    h = T95.get(n - 1, 1.96) * s / math.sqrt(n)
    return dict(n=n, mean=m, s=s, min=min(xs), max=max(xs), lo=m - h, hi=m + h, cv=100 * s / m if m else float("nan"))

def slope(xs):
    """least-squares slope of xs vs 1..n"""
    n = len(xs); t = range(1, n + 1); tm = (n + 1) / 2; xm = statistics.mean(xs)
    return sum((a - tm) * (b - xm) for a, b in zip(t, xs)) / sum((a - tm) ** 2 for a in t)

# ---------- load ----------
phases = {}
for r in csv.DictReader(open(CSV)):
    if r["label"] in IGNORE:
        continue
    if r["label"] != "reference" and r["challenge"] != CH:
        continue
    if any(r[k] != v for k, v in DEFAULT.items()):
        print(f"EXCLUDED (non-default params): {r['timestamp']} {r['label']} run {r['run']}")
        continue
    phases.setdefault(r["label"], []).append(r)
for rs in phases.values():
    rs.sort(key=lambda r: r["timestamp"])

# ---------- report ----------
means = {}
hdr = f"{'metric':20}{'n':>3}{'mean':>12}{'s':>11}{'min':>11}{'max':>11}{'CI95 low':>12}{'CI95 high':>12}{'CV%':>7}"
for label, rs in phases.items():
    print(f"\n{'=' * len(hdr)}\n{label.upper()}   source: results/results.csv, timestamps "
          f"{rs[0]['timestamp']} .. {rs[-1]['timestamp']}, AWR snaps "
          + ", ".join(f"{r['awr_begin']}-{r['awr_end']}" for r in rs))
    print(hdr)
    for k in RAW + list(DERIVED):
        d = describe([val(r, k) for r in rs]); means[(label, k)] = d["mean"]
        print(f"{k:20}{d['n']:>3}{d['mean']:>12.2f}{d['s']:>11.2f}{d['min']:>11.2f}{d['max']:>11.2f}"
              f"{d['lo']:>12.2f}{d['hi']:>12.2f}{d['cv']:>7.1f}")

    nopm = [float(r["nopm"]) for r in rs]
    print("\nrun order (NOPM):  " + "  ->  ".join(f"r{r['run']} {r['nopm']}" for r in rs))
    if len(rs) >= 3:
        b = slope(nopm)
        print(f"drift: slope {b:+.0f} NOPM/run = {100 * b / statistics.mean(nopm):+.1f}% of mean per run")
    print("top_wait: " + ", ".join(sorted({r["top_wait"] for r in rs})))

    med = statistics.median(nopm)
    out = [r for r in rs if abs(float(r["nopm"]) - med) / med * 100 > OUTLIER_PCT]
    if out:
        for r in out:
            print(f"OUTLIER: run {r['run']} ({r['timestamp']}) NOPM {r['nopm']} is "
                  f"{100 * (float(r['nopm']) - med) / med:+.1f}% from median {med:.0f}")
        kept = [float(r["nopm"]) for r in rs if r not in out]
        d = describe(kept)
        print(f"  NOPM without outlier(s): n={d['n']} mean={d['mean']:.1f} s={d['s']:.1f} "
              f"CI95=[{d['lo']:.1f}, {d['hi']:.1f}] CV={d['cv']:.1f}%   (sensitivity only)")
        means[(label, "nopm_no_outlier")] = d["mean"]
    else:
        print(f"no run > {OUTLIER_PCT:.0f}% from the median")

    print("AWR (db) vs HammerDB NOPM per run:")
    for r in rs:
        x = val(r, "awr_vs_hdb_nopm_%")
        print(f"  run {r['run']}: db {r['nopm']:>6}  hammerdb {r['nopm_driver']:>6}  diff {x:+5.1f}%"
              + ("   <-- > 5%" if abs(x) > 5 else ""))

if "reference" in phases:
    print(f"\n{'=' * len(hdr)}\nPHASE MEAN / REFERENCE MEAN")
    others = [l for l in phases if l != "reference"]
    print(f"{'metric':20}" + "".join(f"{l:>14}" for l in others))
    for k in RAW + list(DERIVED):
        if k == "awr_vs_hdb_nopm_%":
            continue
        print(f"{k:20}" + "".join(f"{100 * means[(l, k)] / means[('reference', k)]:>13.1f}%" for l in others))
    if ("reference", "nopm_no_outlier") in means:
        print(f"{'nopm (ref w/o outl.)':20}" + "".join(
            f"{100 * means[(l, 'nopm')] / means[('reference', 'nopm_no_outlier')]:>13.1f}%" for l in others))
    print("\nC01 success criterion: fixed NOPM mean >= 90% of reference mean, "
          "and the difference larger than the run-to-run spread.")
