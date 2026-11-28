# C01 progress tracker (INC-2207 · call-centre complaints)

Last updated: 2026-11-28
Full details, numbers and file citations: [diagnosis_log.md](diagnosis_log.md)
Plain-English end-to-end explanation: [C01_end_to_end.pdf](C01_end_to_end.pdf)

---

## Status

| # | Step | Status |
|---|---|---|
| 1 | Measure the healthy database (reference ×5) | ✅ 13 Nov |
| 2 | Measure the broken database (armed ×5) | ✅ 13 Nov |
| 2b | Statistics + measurement notes (M1–M4) | ✅ 18 Nov |
| 3 | Hypotheses (H1–H3) → diagnosis (D1–D5) | ✅ 28 Nov: H1 + H2 confirmed, H3 rejected |
| 4 | Root cause + fix (`work/fix.sql`) | ✅ 28 Nov: applied 3×, always without errors, safe to re-run |
| 5 | Prove the fix on a clean database | ✅ 28 Nov: fixed2 = **102.6 %** of same-day reference2 |
| 6 | Declare AI use (statement §7) | ⬜ later |
| 7 | Write the C01 part of the report | ⬜ |

---

## The story in 6 lines
1. **Symptom:** NOPM 79 447 → 42 577 (−46 %). Each transaction reads 98 → 224 blocks. Writes, errors and parsing unchanged.
2. **What the arm touched** (`changes_2d`, `stats_tpcc`): CUSTOMER_I2 **dropped**, ORDERS_I2 **INVISIBLE**. Statistics unchanged.
3. **Which SQL got expensive** (`top_sql_*`): customer-by-surname 0cwux 3 → 270 gets/exec (plan changed). Customer's last order csv0x ~4 → 847. Payment and ostat got slower only because they call these two (60 % by-name arithmetic).
4. **Why** (execution plans): without the right index, Oracle scans ~3000 rows of the district and throws most away (`filter`), instead of jumping straight to the row (`access`).
5. **Fix:** recreate CUSTOMER_I2 exactly as the original (C_LAST, C_W_ID, C_D_ID, C_FIRST, C_ID), make ORDERS_I2 visible, gather index stats.
6. **Proof:** plans back to the original hash, reads/transaction ~98, NOPM 85 486 against 83 281 for the healthy database the same evening (difference not significant).

---

## Done (checklist)

### A. Cleanup
- [x] Machine line in the log (M1, 8 cores, 16 GB; Docker 8 CPUs / 7.65 GiB; DB cpu_count = 2)
- [x] Fix file name: `work/fix.sql`
- [x] Archive cleared: plans, index lists and the 18 Nov diag run moved to `results/evidence/c01_armed_plans/`. Nothing was irrelevant, so nothing was deleted.

### B. Hypotheses
- [x] H1: CUSTOMER_I2 dropped → customer-by-last-name lookup expensive
- [x] H2: ORDERS_I2 invisible → last-order-of-customer lookup expensive
- [x] H3: something else (statistics, parsing, locks, CPU)

### C. Diagnosis
- [x] D1 `top_sql_*` baseline against armed (per-execution columns only)
- [x] D2 60 % by-name arithmetic: payment 175 ≈ 173, ostat 1009 ≈ 1016
- [x] D3 execution plans + index columns → H1, H2 confirmed
- [x] D4 statistics, parsing, redo, rollbacks, waits unchanged → H3 rejected
- [x] D5 original definition of CUSTOMER_I2 / ORDERS_I2 from a fresh DB (`evidence/c01_fresh/`)

### D. Root cause and fix
- [x] Root cause written
- [x] `work/fix.sql`: create CUSTOMER_I2 (only if missing), ORDERS_I2 visible, index stats, stop on error, print result
- [x] Alternatives considered and rejected (6 + production note)
- [x] Applied 3 times on 28 Nov: #1 freshly armed (clean), #2 re-run (clean, "already exists"), #3 freshly armed (clean)

### E. Proof
- [x] First fixed series (16:19): reads/tx ~98 ✅ but NOPM 67 747 ❌. Host was slow (warmup 66 516, CPU/tx +31 %), see M5/M6. Not used as proof.
- [x] reference2 series (17:17, healthy, same day): 83 281 ± 2 126
- [x] fixed2 series (18:05, armed + fix, same conditions): **85 486 ± 1 708 = 102.6 %** → proven
- [x] Evidence + AWR saved for fixed, reference2, fixed2 (`evidence/c01_fixed*`, `c01_reference2`, `awr_12_13_*.html`)

---

## What's left
- [ ] Declare AI use (statement §7)
- [ ] (optional) Use `awr_compare_13_14_vs_23_24.html` in the report
- [ ] Write the C01 section of the report from diagnosis_log.md
- [ ] Commit the work to git (not done yet)

---

## Concepts cheat-sheet
- **NOPM (New Orders Per Minute):** the main speed score. Higher is better. TPM counts all transactions.
- **Warmup:** a first short run to load data into memory. Thrown away. Also useful as a "how fast is the Mac right now" check.
- **AWR (Automatic Workload Repository):** Oracle's built-in recorder. It takes snapshots of its counters, and a report shows what happened between two snapshots.
- **Logical read (get):** reading one data block from memory. More reads for the same work means less efficient work.
- **Per-transaction normalisation:** total ÷ number of transactions. It shows the cost of *one* transaction, which is fair even when the two phases complete different amounts of work, or the host is faster or slower.
- **Redo:** the log of changes. Unchanged redo means the writes didn't change.
- **Hard parse:** building a new execution plan from scratch. Expensive if it happens a lot.
- **Wait event:** what sessions wait on. *resmgr:cpu quantum* means they're queuing for CPU, so the database is CPU-bound.
- **Execution plan / PHV:** the steps Oracle chooses to run a query. PHV (Plan Hash Value) is the plan's fingerprint. Same SQL_ID + different PHV = the plan changed.
- **access vs filter:** `access` = columns used to jump through an index (cheap). `filter` = columns checked row by row after reading (extra reads).
- **Index:** like a book's index. It only helps if the WHERE columns match its *leading* columns. INVISIBLE = it exists but the optimizer ignores it.
- **Mean ± s, CI95:** the average, how much the runs spread out, and the range where the true average probably lies.
- **Welch t-test:** checks whether two averages really differ or just look different because of noise.
- **Outlier / drift:** one run very different from the rest, or results moving steadily in one direction.
- **Threats to validity:** the known weaknesses of your measurements. Writing them down makes the report more credible.
