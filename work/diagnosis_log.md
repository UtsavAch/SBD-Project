# Diagnosis log

Dated log of hypotheses, evidence and decisions. Write the hypotheses BEFORE diagnosing.
Every entry cites the file(s) in results/ it relies on.

---

## C01 · Call-centre complaints (INC-2207)

### Summary
- **Symptom:** after `lab arm c01`, throughput fell to about half (NOPM 79 447 → 42 577), and each transaction did 2.3× more logical reads (98 → 224).
- **Root cause:** the arm **dropped the index CUSTOMER_I2** and **made the index ORDERS_I2 INVISIBLE**. Two lookups that used to jump straight to their rows now scan about 3000 rows each: customer by last name (3 → 270 gets/exec) and a customer's last order (~4 → 847 gets/exec). The database is CPU-bound, so the extra reading halves throughput.
- **Fix (`work/fix.sql`):** recreate CUSTOMER_I2 exactly as the original, make ORDERS_I2 visible, and gather statistics for the new index.
- **Proof:** on a freshly armed database with the fix, plans and gets per execution are back to the baseline, reads per transaction are back to ~98, and NOPM is **85 486 = 102.6 % of a same-day healthy reference (83 281)**. The difference is not significant.

### Setup
- Dates: 2026-11-13 (baseline + armed), 2026-11-18 (statistics, measurement notes, plan collection), 2026-11-27/28 (hypotheses, diagnosis, fix, proof).
- Machine: Apple M1 (8 cores: 4 performance + 4 efficiency), 16 GB RAM, macOS 27.0.1 (build 26A434); Docker Desktop 4.44.3 (engine 28.3.2), VM resources 8 CPUs / 7.65 GiB memory. Read on 2026-11-27 with `sysctl`, `sw_vers`, `docker version`, `docker info`. Docker settings assumed unchanged since the 13 Nov runs.
- The database itself is limited to `cpu_count = 2` (`changes_2d.txt`). AWR shows `DB CPU(s)` ≈ 2.0 per second in every phase.
- lab run defaults: 8 VU, 10 warehouses, rampup 2 min, duration 5 min, keyandthink off.
- Clock: all times below are WET = UTC (lab file names, AWR and evidence headers agree).

### Where the evidence is (results/)
| Path | What it is | Phase / DB state |
|---|---|---|
| `results.csv`, `*_oltp_run*.json/.log` | one row/file per `lab run` | all |
| `awr_13_14.html` | AWR of reference run 5 | healthy, 13 Nov |
| `awr_23_24.html` | AWR of armed run 5 | armed, 13 Nov |
| `evidence/awr_compare_13_14_vs_23_24.html` | side-by-side of the two (work/awr_compare.py) | 13 Nov |
| `awr_12_13_fixed.html` | AWR of fixed run 5 (first fixed series) | armed + fix, 28 Nov (slow host) |
| `awr_12_13_reference2.html` | AWR of reference2 run 5 | healthy, 28 Nov |
| `awr_12_13_fixed2.html` | AWR of fixed2 run 5 | armed + fix, 28 Nov |
| `evidence/c01_baseline/` | top_sql, stats, parse, changes, ash | healthy, 13 Nov |
| `evidence/c01_baseline_live/` | same + waits/sessions/locks (no workload, see M3) | healthy, 13 Nov |
| `evidence/c01_armed/` | top_sql, stats, parse, changes, ash | armed, 13 Nov |
| `evidence/c01_armed_live/` | same + waits/sessions/locks (during ramp-up, see M3) | armed, 13 Nov |
| `evidence/c01_armed_plans/` | execution plans from AWR history for 0cwux and csv0x, index columns of CUSTOMER/ORDERS | armed DB, 18 Nov |
| `evidence/c01_armed_plans/diag_run/` | the 1-minute `diag` run of 18 Nov (json, log, its results.csv row) | armed DB, 18 Nov, not used in statistics |
| `evidence/c01_fresh/` | index columns + uniqueness of CUSTOMER/ORDERS | fresh unarmed DB, 28 Nov |
| `evidence/c01_fixed/` | top_sql, stats, … after the first fixed series | armed + fix, 28 Nov |
| `evidence/c01_reference2/` | top_sql, stats, … after reference2 | healthy, 28 Nov |
| `evidence/c01_fixed2/` | top_sql, stats, … after fixed2 | armed + fix, 28 Nov |

### Phase log
| Date/time | Phase | Command | Result file(s) | AWR snaps | Notes |
|---|---|---|---|---|---|
| 2026-11-13 (before 10:32, time not recorded) | reset | docker compose down && up -d --wait | – | – | |
| 2026-11-13 10:32 | warmup | lab run --label warmup --duration 1 | 20261113-103208_warmup_oltp_run1.* | 3–4 | discarded |
| 2026-11-13 10:43–11:22 | reference | lab run --label reference --runs 5 | 20261113-104334 … 20261113-111426 _reference_oltp_run1..5.* | 5–6, 7–8, 9–10, 11–12, 13–14 | run 4 is an outlier, see M1 |
| 2026-11-13 11:35 | evidence | collect.sh c01_baseline_live --live | evidence/c01_baseline_live/ | – | no workload was running, see M3 |
| 2026-11-13 12:07 | evidence | collect.sh c01_baseline | evidence/c01_baseline/ | – | static baseline evidence |
| 2026-11-13 12:15 | AWR | lab awr 13 14 | awr_13_14.html | 13–14 | reference run 5 |
| 2026-11-13 14:30:02 | arm | lab arm c01 | evidence/c01_armed/changes_2d.txt; evidence/c01_armed_plans/indexes_customer_orders.txt | – | LAST_DDL = 2026-11-13 14:30:02 for CUSTOMER, ORDERS, ORDERS_I2 (exact time from dba_objects) |
| 2026-11-13 14:36–15:46 | armed | lab run --label armed --runs 5 | 20261113-143622 … 20261113-150721 _armed_oltp_run1..5.* | 15–16, 17–18, 19–20, 21–22, 23–24 | drift (M2); run 5 delayed start (M4) |
| 2026-11-13 14:52 | evidence | collect.sh c01_armed_live --live | evidence/c01_armed_live/ | – | taken during ramp-up of armed run 3, see M3 |
| 2026-11-13 15:47 | evidence | collect.sh c01_armed | evidence/c01_armed/ | – | static armed evidence |
| 2026-11-13 16:53 / 17:02 | AWR | lab awr 23 24; work/awr_compare.py | awr_23_24.html, evidence/awr_compare_13_14_vs_23_24.html | 23–24 | armed run 5, compared with reference run 5 |
| 2026-11-18 21:05–21:24 | evidence | `dbms_xplan.display_workload_repository` for 0cwuxyv314wcg and csv0xdm9c394t; dba_ind_columns / dba_indexes / dba_objects for CUSTOMER, ORDERS; `lab run --label diag --duration 1` (21:17) | evidence/c01_armed_plans/ (plan_awr_*.txt, indexes_customer_orders.txt), evidence/c01_armed_plans/diag_run/ | 26–27 (diag) | armed DB (still the 13 Nov one). Collected before the hypotheses were written, so analysed only afterwards (D3). The diag run's row was taken out of results.csv because it's not a measurement series; its files are kept |
| 2026-11-28 (before 16:01) | reset | docker compose down && up -d --wait | – | – | fresh DB for D5 and the proof |
| 2026-11-28 16:01 | evidence | dba_ind_columns / dba_indexes (fresh DB) | evidence/c01_fresh/indexes_customer_orders.txt | – | D5 |
| 2026-11-28 16:10 | warmup | lab run --label warmup --duration 1 | 20261128-161015_warmup_oltp_run1.* | 2–3 | discarded. NOPM 66 516 against 85 792 for the 13 Nov warmup, see M5 |
| 2026-11-28 between 16:13 and 16:19 | arm + fix (apply #1) | lab arm c01; lab apply /work/mine/fix.sql | (terminal output) | – | clean: "CUSTOMER_I2 created", no ORA- errors, both indexes UNIQUE VISIBLE VALID USERS |
| 2026-11-28 16:19–~16:57 | fixed | lab run --label fixed --runs 5 | 20261128-161916 … 20261128-165004 _fixed_oltp_run1..5.* | 4–5, 6–7, 8–9, 10–11, 12–13 | host slow (M5, M6). Not used as proof |
| 2026-11-28 after 16:57 | fix re-run (apply #2) | lab apply /work/mine/fix.sql | (terminal output) | – | "CUSTOMER_I2 already exists, left as is", no errors: the script is safe to re-run. After the measurements, so no effect on them |
| 2026-11-28 17:07 | evidence | collect.sh c01_fixed; lab awr 12 13 | evidence/c01_fixed/, awr_12_13_fixed.html (renamed from awr_12_13.html so the next series cannot overwrite it) | 12–13 | fixed run 5. Collected before the reset |
| 2026-11-28 (after 17:07) | reset | docker compose down && up -d --wait | – | – | for the same-day reference series (M5) |
| 2026-11-28 17:13 | warmup | lab run --label warmup --duration 1 | 20261128-171341_warmup_oltp_run1.* | 2–3 | discarded. NOPM 88 990: host fast again, see M6 |
| 2026-11-28 17:17–~17:55 | reference2 | lab run --label reference2 --runs 5 (not armed) | 20261128-171734 … 20261128-174830 _reference2_oltp_run1..5.* | 4–5, 6–7, 8–9, 10–11, 12–13 | healthy reference for the proof |
| 2026-11-28 ~17:56 | evidence | collect.sh c01_reference2; lab awr 12 13 | evidence/c01_reference2/, awr_12_13_reference2.html | 12–13 | reference2 run 5 |
| 2026-11-28 (before 18:01) | reset | docker compose down && up -d --wait | – | – | for fixed2 |
| 2026-11-28 18:01 | warmup | lab run --label warmup --duration 1 | 20261128-180149_warmup_oltp_run1.* | 2–3 | discarded. NOPM 81 928: host in the fast state, like reference2 |
| 2026-11-28 between 18:04 and 18:05 | arm + fix (apply #3) | lab arm c01; lab apply /work/mine/fix.sql | (terminal output) | – | clean: "CUSTOMER_I2 created", no ORA- errors |
| 2026-11-28 18:05–~18:43 | fixed2 | lab run --label fixed2 --runs 5 | 20261128-180554 … 20261128-183641 _fixed2_oltp_run1..5.* | 4–5, 6–7, 8–9, 10–11, 12–13 | **the series used for the proof** |
| 2026-11-28 19:03 | evidence | collect.sh c01_fixed2; lab awr 12 13 (renamed) | evidence/c01_fixed2/, awr_12_13_fixed2.html | 12–13 | fixed2 run 5 |

### Degradation measured (2026-11-18)
Source: results/results.csv, computed with `python3 work/phase_stats.py c01` (n = 5 per phase, s with n−1, 95% CI with t(4) = 2.776).

| Metric | Reference mean ± s [CI95] | Armed mean ± s [CI95] | Armed / ref |
|---|---|---|---|
| NOPM | 79 447 ± 15 846 [59 774; 99 119] | 42 577 ± 3 570 [38 146; 47 009] | 53.6 % |
| TPM | 168 349 ± 33 531 | 90 357 ± 7 617 | 53.7 % |
| logical reads / s | 274 546 ± 54 312 | 337 394 ± 38 036 | 122.9 % |
| logical reads / transaction | 97.9 ± 0.45 | 223.8 ± 12.5 | 228.7 % |
| redo KB / transaction | 6.78 ± 0.01 | 6.79 ± 0.03 | 100.2 % |
| rollbacks, % of transactions | 0.47 | 0.47 | 99.2 % |
| hard parses / 1 000 transactions | 0.22 ± 0.24 | 0.25 ± 0.41 | noise (CV > 100 %) |
| top wait (AWR) | resmgr:cpu quantum (all runs) | resmgr:cpu quantum (all runs) | unchanged |

Per-transaction metrics are normalised by TPM (`x_per_s / (tpm/60)`). NOPM/TPM is about 0.47 in both phases, so the transaction mix did not change and normalising by NOPM gives the same ratios.

**What this already said (before any diagnosis):** writing (redo), errors (rollbacks) and parsing did not change. Only the amount of reading per transaction did. The problem is in *how* some queries find their data.

### Measurement notes
**M1 · 2026-11-18 · Reference run 4 is an outlier. Kept, with a note (decision: Option A).**
- Run 20261113-110644 (AWR 11–12): NOPM 52 595, which is −35.4 % against the median of the reference runs (81 467). HammerDB agrees: 53 935, −2.5 %.
- Logical reads per transaction for that run: 182 887 / (111 535 / 60) = 98.4, inside the range of the other runs (97.2–98.4). The database did the same work per transaction and completed fewer of them. Likely cause: host CPU contention outside the database (other load on the laptop, Docker, thermal throttling).
- Effect: reference NOPM s rises from 5 863 to 15 846 (CV 6.8 % → 19.9 %). Without run 4: n = 4, mean 86 160, CI95 [76 832; 95 488].
- Decision (Option A): keep the current reference series and do not re-run it. The run stays in results/. NOPM statistics are reported with and without run 4, and both success thresholds are reported:
  - 90 % × 79 447 = **71 502 NOPM** (all 5 runs, the formal baseline)
  - 90 % × 86 160 = **77 544 NOPM** (without run 4, the stricter one; the fixed phase should aim for this)
- To revisit if the fixed result is unclear. Then a new reference series on a fresh database (Option B) is needed. → **This happened on 28 Nov, see M5, M6 and reference2.**

**M2 · 2026-11-18 · Drift.**
- Armed NOPM in run order: 45 570 → 43 531 → 46 055 → 39 715 → 38 015. Least-squares slope: −1 893 NOPM/run = −4.4 % of the mean per run.
- Reference: −1.5 % per run, but run 4 distorts it.
- Not fully explained. csv0x gets/exec per AWR snapshot in armed (D3 file) go 517 → 580 → 748 → 1081 → 1017 → 1142 → 867 → 907 → 705 → 666. They rise and then fall, so this is not a simple "table grows, query gets slower" effect. Run 5's delayed start (M4) may also contribute. Goes to threats to validity. It does not affect the diagnosis or the proof.

**M3 · 2026-11-18 · The "live" evidence is not equivalent between phases.**
- `c01_baseline_live` (11:35) was collected after reference run 5 had ended (11:22), with no workload. `@waits 30` shows AAS = 0.0 and `@sessions` is empty. It is not live baseline evidence. The static files in that folder (top_sql, stats, parse, changes) are still valid.
- `c01_armed_live` (14:52) was collected during the ramp-up of armed run 3 (started 14:51:56). It came from a timed run, not from a separate `--label diag` run. The ramp-up is outside the measurement window, so run 3 is not affected, but this is not the procedure in the statement.
- Consequence: there is no valid live baseline (waits / sessions / locks under load). For live comparisons, the AWR reports are used instead (all under load). The diagnosis did not need live evidence: it rests on top_sql, stats, plans and AWR.

**M4 · 2026-11-18 · Armed run 5 had a delayed start.**
- Run 20261113-150721 started at 15:07:21, but its AWR measurement window is 15:41:16–15:46:26: 34 min after the start. Reference run 5 took 3 min from start to begin snapshot.
- The measurement window itself is normal (elapsed 5.17 min) and the run finished with all workers SUCCESS.
- Likely cause: the laptop slept or Docker paused. Not verified. For the 28 Nov series, `caffeinate -dims` was used to keep the Mac awake.
- Run 5 is the lowest armed run (38 015) and its AWR (23–24) is the one used for the armed AWR comparison. Kept, but mentioned as a possible contributor to the drift in M2.

**M5 · 2026-11-28 · The host was slower during the first fixed series.**
- Warmup (fresh DB, same settings): NOPM 66 516 at 16:10 on 28 Nov against 85 792 on 13 Nov (−22.5 %). Logical reads per transaction were the same (96.7 against 97.3), so the database did the same work per transaction and completed fewer per minute.
- First fixed series: logical reads per transaction 97.0–98.4, the same as reference (97.2–98.4). NOPM 67 747 ± 3 584, CI95 [63 299; 72 196]. That is 85.3 % of the 13 Nov reference, below both thresholds of M1.
- Interpretation: the database-side work is fully back to the reference level, and the NOPM gap matches a slower host. Possible causes: the MacBook Air M1 is fanless and throttles under sustained load; battery or Low Power Mode; other apps. Not verified.
- Consequence: comparing fixed (28 Nov) with reference (13 Nov) mixes the fix with a change in the machine. → a same-day reference series is needed (M1 Option B).

**M6 · 2026-11-28 · Host speed changed again between the first fixed series and reference2.**
- Warmups on 28 Nov: 66 516 before the fixed series (16:10), 88 990 before reference2 (17:13), 81 928 before fixed2 (18:01). Reads/transaction were the same in all of them (95.7–96.7).
- CPU cost per transaction, from AWR. `DB CPU(s)` per second is about 2.0 in every report (cpu_count = 2), so CPU time per transaction is roughly 2.0 / transactions per second:

| AWR report | Phase | Transactions/s | Logical reads / transaction | DB CPU per transaction |
|---|---|---|---|---|
| awr_13_14 | reference (13 Nov) | 3 155.0 | 98.1 | 0.63 ms |
| awr_23_24 | armed (13 Nov) | 1 348.0 | 214.7 | 1.34 ms (DB CPU 1.8/s) |
| awr_12_13_fixed | fixed (28 Nov, slow host) | 2 409.5 | 98.4 | **0.83 ms** |
| awr_12_13_reference2 | reference2 (28 Nov) | 3 032.5 | 97.6 | 0.66 ms |
| awr_12_13_fixed2 | fixed2 (28 Nov) | 2 946.4 | 98.2 | 0.68 ms |

- In the first fixed series, the same work (98 reads per transaction) cost about 31 % more CPU time than in the references. The CPU itself was slower during that series. The database was not doing more work.
- Consequence: fixed (67 747) / reference2 (83 281) = 81.3 % still mixes the fix with the host change. Decision: re-run the fixed series as **fixed2**, immediately after reference2, under the same conditions (charger plugged in, `caffeinate -dims`, other apps closed). The warmup before fixed2 (81 928) confirmed the host was in the fast state.

### How the diagnosis was done (method)
1. **Measure first.** Five healthy (reference) and five broken (armed) runs. Then look at *per-transaction* numbers to see what kind of work changed: only reading went up.
2. **Look for what the arm touched.** `changes_2d.txt` lists objects whose structure (DDL) changed on arming day: CUSTOMER, ORDERS, ORDERS_I2. `stats_tpcc.txt` (baseline against armed) showed which index-level change happened: CUSTOMER_I2 gone, ORDERS_I2 INVISIBLE. The statistics themselves were unchanged.
3. **Find which SQL got more expensive.** Compare the `top_sql_*` files baseline against armed, using only per-execution columns (GETS_EXEC, CPU_MS_EXEC). EXECS is a running total, so it is not comparable between phases. A statement missing from a top-15 list does not mean it didn't run: it may simply be cheap, so the other baseline lists were checked too.
4. **Write the hypotheses** (H1–H3 below) from these facts, each with what would confirm and refute it.
5. **Test them**: arithmetic linking the procedures to the statements (D2), execution plans and index columns (D3), and ruling out other causes (D4).
6. **Get the exact original index definition** from a fresh database (D5), write the fix, and **prove** it on a freshly armed database against a same-day reference.

### Hypotheses (written before diagnosis)
<!-- For each: H1 — what I think · based on which facts · what would confirm it · what would refute it -->
Written 2026-11-28 from the measurements and the static evidence only (results.csv, changes_2d, stats_tpcc, top_sql_*). The execution plans and index columns had been collected on 18 Nov (phase log) but were analysed only afterwards, in D3, to test the hypotheses.

**H1 · Dropping CUSTOMER_I2 makes the customer-by-last-name lookup expensive.**
- Facts: CUSTOMER_I2 is listed in `c01_baseline/stats_tpcc.txt` and missing from `c01_armed/stats_tpcc.txt`. The CUSTOMER table appears in `c01_armed/changes_2d.txt` (DDL on 13 Nov). Statement 0cwuxyv314wcg (`SELECT ROWID FROM CUSTOMER WHERE C_W_ID AND C_D_ID AND C_LAST ORDER BY C_FIRST`) went from 3 to 270 gets/exec, and its plan hash changed from 2303543932 to 612465046 (`c01_baseline/top_sql_execs.txt`, `c01_armed/top_sql_gets.txt`). The remaining index, CUSTOMER_I1, does not contain C_LAST.
- Would confirm: the baseline plan uses CUSTOMER_I2 with C_LAST in `access(...)`, and the armed plan uses another index with C_LAST only in `filter(...)`.
- Would refute: the baseline plan does not use CUSTOMER_I2, or both phases use the same plan.

**H2 · Making ORDERS_I2 INVISIBLE makes the "last order of a customer" query expensive.**
- Facts: ORDERS_I2 is VISIBLE in the baseline and INVISIBLE in armed (`stats_tpcc.txt`, both phases). ORDERS_I2 appears in `changes_2d`. Statement csv0xdm9c394t (`… FROM ORDERS WHERE O_D_ID AND O_W_ID AND O_C_ID ORDER BY O_ID DESC … ROWNUM = 1`) has 847 gets/exec in armed and is too cheap to appear in any baseline top-15 list.
- Would confirm: the baseline plan uses ORDERS_I2 with O_C_ID in `access(...)`, and the armed plan uses ORDERS_I1 with O_C_ID in `filter(...)`.
- Would refute: the plan is the same in both phases, or the baseline plan does not use ORDERS_I2.

**H3 · Something other than these index changes caused the slowdown (optimizer statistics, parsing, locking/commit, host CPU).**
- Facts against it already: table and index statistics are identical (same NUM_ROWS, BLOCKS, LAST_ANALYZED 27-OCT-26, statistics locked). Hard parses are negligible in both phases. Redo/transaction and rollbacks are unchanged. The top wait is resmgr:cpu quantum in both phases.
- Would confirm: a changed statistic or parameter, a new wait event, or extra work that is not explained by H1 and H2.
- Would refute: H1 and H2 together account for (almost) all of the extra logical reads.

### Diagnosis steps
<!-- For each step: date · what I ran · what I saw (with numbers) · file · H kept/rejected -->
**D1 · 2026-11-28 · Compare gets per execution, baseline against armed.**
Files: `evidence/c01_baseline/top_sql_{gets,execs,ela}.txt`, `evidence/c01_armed/top_sql_gets.txt`. Only per-execution columns are compared. EXECS counts since each cursor was loaded, so the windows differ between phases.

| SQL_ID | What it is | Baseline gets/exec | Armed gets/exec | Plan hash |
|---|---|---|---|---|
| 0cwuxyv314wcg | SELECT customer by last name | 3 | 270 | 2303543932 → 612465046 |
| csv0xdm9c394t | SELECT last order of a customer | not in top lists (cheap) | 847 | changed (see D3) |
| gcvvtwcxafqp5 | ostat procedure (Order-Status) | 12 | 1016 | – (PL/SQL) |
| aw9ttz9acxbc3 | payment procedure | 13 | 173 | – (PL/SQL) |
| 16dhat4ta7xs9 | neword procedure | 107 | 107 | unchanged |
| 04udrf68ccyk7 / f90zn75aphu4w | stock-level | 611 / 610 | 610 / 611 | unchanged |
| d4ujh5yqt1fph | delivery | 234 | 238 | unchanged |

Only two plain SQL statements changed, and both are on CUSTOMER and ORDERS. The two procedures that got more expensive are the ones that call them. → points to H1 and H2.

**D2 · 2026-11-28 · Do the two statements explain the procedures' extra gets?**
- 0cwux execs / (payment execs + ostat execs) = 1 038 704 / (1 573 698 + 157 398) = 0.600. This is the TPC-C rule that 60 % of Payment and Order-Status transactions look the customer up by last name (`:byname`).
- Payment: 13 + 0.6 × 270 = 175 estimated, against 173 measured.
- Ostat: 0.6 × 270 + 1 × 847 = 1009 estimated, against 1016 measured. csv0x execs (157 419) ≈ ostat execs (157 398), so ostat runs csv0x once per call.
- Conclusion: 0cwux and csv0x account for practically all of the extra gets in payment and ostat. → H1 and H2 kept, H3 weakened.

**D3 · 2026-11-28 (evidence collected 2026-11-18) · Execution plans from AWR history, and index columns.**
Files: `evidence/c01_armed_plans/plan_awr_0cwuxyv314wcg.txt`, `plan_awr_csv0xdm9c394t.txt`, `indexes_customer_orders.txt`.

Index columns in armed: CUSTOMER_I1 = (C_W_ID, C_D_ID, C_ID). ORDERS_I1 = (O_W_ID, O_D_ID, O_ID). ORDERS_I2 = (O_W_ID, O_D_ID, O_C_ID, O_ID), INVISIBLE. CUSTOMER_I2 no longer exists.

| Statement | Baseline plan | Armed plan |
|---|---|---|
| 0cwux | PHV 2303543932: `INDEX RANGE SCAN CUSTOMER_I2`, access(C_LAST, C_W_ID, C_D_ID), rows 3, cost 3, no table access and no sort | PHV 612465046: `INDEX RANGE SCAN CUSTOMER_I1` access(C_W_ID, C_D_ID), rows **3000** → `TABLE ACCESS BY INDEX ROWID BATCHED CUSTOMER` filter(C_LAST) → `SORT ORDER BY`, cost 256 |
| csv0x | PHV 1150349667: `INDEX RANGE SCAN DESCENDING ORDERS_I2`, access(O_W_ID, O_D_ID, O_C_ID), rows 1, cost 4 | PHV 883451825: `INDEX RANGE SCAN DESCENDING ORDERS_I1` access(O_W_ID, O_D_ID), rows **3000** → `TABLE ACCESS BY INDEX ROWID ORDERS` filter(O_C_ID), cost 28 |

- csv0x gets/exec per AWR snapshot: 3.9–4.1 in the reference snapshots (5–14), 517–1142 in the armed snapshots (15–24) (same file).
- Why 270 for 0cwux: one district has 300 000 / 100 = 3000 customers. CUSTOMER_I1 lists them by (W, D), so Oracle reads all 3000 entries, visits each row in the table to check C_LAST, then sorts. CUSTOMER holds about 300 000 / 24 377 ≈ 12 rows per block, so 3000 rows ≈ 245 table blocks + ~11 index blocks ≈ 256, which matches the plan cost and the measured 270.
- The baseline plan has no SORT step and no TABLE ACCESS, so CUSTOMER_I2 also contained C_FIRST (the ORDER BY column). Its exact column order is read from a fresh database in D5.
- → **H1 confirmed. H2 confirmed.**

**D4 · 2026-11-28 · Rule out H3.**
- Optimizer statistics: identical in both phases (`stats_tpcc.txt`). The plan change is not caused by statistics.
- Parsing: hard parses ≈ 0.2 per 1 000 transactions in both phases (results.csv).
- Writes and locking: redo/transaction 6.78 → 6.79 KB, rollbacks 0.47 % → 0.47 %.
- CPU: same top wait in both phases. The database is CPU-bound in both, and in armed it spends the CPU on the extra logical reads (98 → 224 per transaction). AWR: DB CPU per transaction 0.63 → 1.34 ms (M6 table).
- → **H3 rejected.**

**D5 · 2026-11-28 · Original definition of the two indexes, read on a fresh (reset, unarmed) database.**
File: `evidence/c01_fresh/indexes_customer_orders.txt` (saved 2026-11-28 16:01:28 UTC, database reset that day and not armed). The tablespace (USERS) was read interactively with `lab sql` and is not in the file. It is confirmed by the output of `lab apply`.
- CUSTOMER_I2 = **UNIQUE** (C_LAST, C_W_ID, C_D_ID, C_FIRST, C_ID), tablespace USERS, VISIBLE.
- ORDERS_I2 = **UNIQUE** (O_W_ID, O_D_ID, O_C_ID, O_ID), tablespace USERS, VISIBLE.
- This matches the baseline plan in D3: C_LAST is the first column (so the access starts with C_LAST), C_FIRST follows (no SORT needed for ORDER BY C_FIRST), and C_ID is included (no table access needed).

### Root cause
`lab arm c01` (2026-11-13 14:30:02) **dropped the index CUSTOMER_I2** and **made the index ORDERS_I2 INVISIBLE**. Without them, Oracle can no longer jump directly to:
1. the customers with a given last name in a district (0cwux, used by 60 % of Payment and Order-Status transactions), or
2. the newest order of a given customer (csv0x, used by every Order-Status transaction).

Instead it reads all ~3000 customers or recent orders of the district and throws away the ones that don't match. Gets per execution rise 3 → 270 and ~4 → 847. As a result, logical reads per transaction more than double (98 → 224). The database is CPU-bound (resmgr:cpu quantum, 2 CPUs), so the extra reading uses up the CPU and throughput drops to about half (NOPM 79 447 → 42 577).

### Fix (work/fix.sql) and alternatives considered
**Fix:** restore both indexes exactly as on a fresh database (D5).
1. `create unique index TPCC.CUSTOMER_I2 on TPCC.CUSTOMER (C_LAST, C_W_ID, C_D_ID, C_FIRST, C_ID) tablespace USERS`. Inside a check, so it is only created if missing and the script can safely run twice.
2. `alter index TPCC.ORDERS_I2 visible`
3. `dbms_stats.gather_index_stats('TPCC','CUSTOMER_I2', force => true)`. TPCC table statistics are locked, so index statistics might not be collected during CREATE INDEX. This collects them for the new index only and leaves the table statistics untouched. Verified: in `c01_fixed2/stats_tpcc.txt` CUSTOMER_I2 has LAST_ANALYZED 28-NOV-26, and the same clustering factor as the original (299 210).
4. `whenever sqlerror exit failure`, so any error stops the script visibly. The script ends with queries on dba_indexes and dba_ind_columns, so the apply output is itself evidence.

**Alternatives considered and rejected:**
- *Fix only one of the two indexes.* D2 shows both statements matter: 0.6 × 270 gets per Payment/Order-Status by name, and 847 per Order-Status. Fixing one leaves part of the degradation.
- *Force the old plans with hints, a SQL profile or a SQL plan baseline.* The good plan for 0cwux needs CUSTOMER_I2, which no longer exists, so there is nothing to force. The SQL also lives inside the HammerDB procedures, which are not ours to change.
- *`OPTIMIZER_USE_INVISIBLE_INDEXES = TRUE`.* Only helps ORDERS_I2, changes optimizer behaviour for every invisible index in the database, and hides the real state of the index.
- *A different new index, e.g. (C_W_ID, C_D_ID, C_LAST).* It would still need a SORT for ORDER BY C_FIRST and a table access. The original 5-column index is proven by the baseline: 3 gets/exec, cost 3.
- *Re-gather table statistics.* Statistics were not the cause (H3 rejected, D4), and the lab locks them on purpose.
- *More CPU for Docker.* Treats the symptom (CPU spent on extra reads), not the cause.
- *Production note:* on a live system, `create index … online` would avoid blocking DML on CUSTOMER during the build. Not used here because the fix is applied before the workload starts, and ONLINE may not be available in this edition. The script must run without errors.

**Times the fix was applied** (all 2026-11-28, see phase log):

| # | When | Database state | Output | Used for |
|---|---|---|---|---|
| 1 | 16:13–16:19 | freshly armed | "CUSTOMER_I2 created", no errors | first fixed series (host slow, not used as proof) |
| 2 | after 16:57 | already fixed | "CUSTOMER_I2 already exists, left as is", no errors | test that the script is safe to re-run |
| 3 | 18:04–18:05 | freshly armed | "CUSTOMER_I2 created", no errors | **fixed2, the proof** |

### Proof on a clean database
Procedure: reset → warmup → `lab arm c01` → `lab apply /work/mine/fix.sql` (clean) → `lab run --label fixed2 --runs 5`. This was run right after a healthy same-day series (reference2) under the same host conditions.

**1. Plans and gets per execution are back to the baseline** (`evidence/c01_fixed/`, `evidence/c01_fixed2/`, top_sql_gets / top_sql_execs):

| SQL_ID | Baseline (13 Nov) | Armed (13 Nov) | Fixed | Fixed2 |
|---|---|---|---|---|
| 0cwuxyv314wcg | PHV 2303543932, 3 gets/exec | PHV 612465046, 270 | **PHV 2303543932, 3** | **PHV 2303543932, 3** |
| csv0xdm9c394t | not in top lists (~4 in AWR) | 847 | not in top lists (cheap) | not in top lists (cheap) |
| gcvvtwcxafqp5 (ostat) | 12 | 1016 | **12** | **12** |
| aw9ttz9acxbc3 (payment) | 13 | 173 | **13** | **13** |

`c01_fixed2/stats_tpcc.txt`: CUSTOMER_I2 and ORDERS_I2 both VISIBLE and VALID.

**2. All measurement series** (results.csv, n = 5 per series, 95 % CI with t(4) = 2.776):

| Series | Date | Warmup NOPM | NOPM mean ± s | CI95 | Reads / transaction | Redo KB / transaction |
|---|---|---|---|---|---|---|
| reference | 13 Nov | 85 792 | 79 447 ± 15 846 | [59 774; 99 119] | 97.2–98.4 | 6.78 |
| armed | 13 Nov | – | 42 577 ± 3 570 | [38 146; 47 009] | 207.9–237.9 | 6.79 |
| fixed (host slow, M5/M6) | 28 Nov 16:19 | 66 516 | 67 747 ± 3 584 | [63 299; 72 196] | 97.0–98.4 | 6.77 |
| reference2 | 28 Nov 17:17 | 88 990 | 83 281 ± 2 126 | [80 641; 85 921] | 97.3–97.8 | 6.78 |
| **fixed2** | 28 Nov 18:05 | 81 928 | **85 486 ± 1 708** | **[83 365; 87 606]** | 97.5–98.5 | 6.78 |

Individual NOPM: reference2 = 83 697, 84 196, 82 947, 79 913, 85 652. fixed2 = 85 526, 87 988, 84 764, 85 846, 83 305.

**3. Verdict**
- fixed2 / reference2 = **102.6 %**. That is above the 90 % threshold (90 % × 83 281 = 74 953), and also above both 13 Nov thresholds (71 502 and 77 544).
- The difference (+2 205 NOPM) is within the noise. Welch t = 1.81, df ≈ 7.6, not significant at 5 %. The CIs overlap. The fixed database performs **the same as the healthy one**, not better.
- fixed2 is 2.0× the armed throughput. Reads per transaction are back from ~224 to ~98, and CPU per transaction from 1.34 ms to 0.68 ms (reference2 0.66 ms).
- **Result: the fix is proven.**

### Threats to validity
- **Host variability.** A fanless laptop shared with other apps: run 4 (M1), the first fixed series (M5/M6). Mitigated by comparing per-transaction metrics, AWR CPU per transaction, and by proving the fix against a same-day reference run back to back.
- **Different days for reference/armed (13 Nov) and the proof (28 Nov).** The proof itself only compares 28 Nov series. The 13 Nov data is used for the diagnosis, which relies on per-execution and per-transaction metrics that don't depend on host speed.
- **Live evidence** is not equivalent between phases (M3). Not needed for the diagnosis.
- **Drift and run 5's delayed start** in the armed series (M2, M4).
- **Small samples** (n = 5 per series). Reported with s and 95 % CI.
- **Tablespace of the original index** read interactively, not saved in a file (D5). Confirmed by the `lab apply` output.

### Open items
- Declare AI use as required by the statement (§7). To be done later.
- Optional: read the AWR comparison report (`awr_compare_13_14_vs_23_24.html`) in the report, to show the same picture under load.
