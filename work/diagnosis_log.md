# Diagnosis log

Dated log of hypotheses, evidence and decisions. Write the hypotheses BEFORE diagnosing.
Every entry cites the file(s) in results/ it relies on.

---

## C01 · Call-centre complaints (INC-2207)

### Setup
- Date:
- Machine: (CPU, cores, RAM, macOS version, Docker Desktop version + resources assigned)
- lab run defaults: 8 VU, 10 warehouses, rampup 2 min, duration 5 min, keyandthink off

### Phase log
| Date/time | Phase | Command | Result file(s) | AWR snaps | Notes |
|---|---|---|---|---|---|
|  | reset | docker compose down && up -d --wait | – | – | |
|  | warmup | lab run --label warmup --duration 1 | | | discarded |
|  | reference | lab run --label reference --runs 5 | | | |
|  | arm | lab arm c01 | | | |
|  | armed | lab run --label armed --runs 5 | | | |

### Hypotheses (written before diagnosis)
<!-- For each: H1 — what I think · based on which facts · what would confirm it · what would refute it -->

### Diagnosis steps
<!-- For each step: date · what I ran · what I saw (with numbers) · file · H kept/rejected -->

### Root cause

### Fix (work/fix_c01.sql) and alternatives considered

### Proof on a clean database
