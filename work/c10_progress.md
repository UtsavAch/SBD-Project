# C10: The report that never ends (progress notes)

## Result (success criterion: total power-test time at least 30% below the baseline)

Both series ran on a **clean database** (reset → `lab arm c10` → runs), back to back on 2026-12-04.

| Phase | n | Totals per run (s), sum of the 22 query times | Mean | SD | 95% CI (t=2.776) | Geomean (mean of runs) |
|---|---|---|---|---|---|---|
| reference2 | 5 | 10.20, 9.89, 9.51, 10.10, 9.80 | **9.90** | 0.27 | ±0.34 | **0.3375** |
| fixed2 | 5 | 8.48, 6.30, 6.15, 6.70, 5.81 | **6.69** | 1.05 | ±1.30 | **0.1784** |
| change | | | **−32.4%** | | | **−47.1%** |

- First `reference` series (2026-12-03): mean 10.21 s, geomean 0.356. reference2 agrees with it, so the baseline is reproducible.
- Run 1 of `fixed2` (8.48 s) was the first run after the structures were built (cold). Runs 2 to 5: mean 6.24 s (−37%).
- `lab summary c10` rounds the totals to whole seconds. Use the sum of the per-query times from `results_olap.csv` (or the .json files).
- Config of every run: 1 VU, 1 query set, DOP 2 (no effect: Oracle Free has no parallel execution, see below).

Other labels in `results_olap.csv` (keep them, do not use them for the result):
- `diag`: plan-capture runs.
- `dev`, `dev2`, `dev3`: test runs while designing the fix.
- `fixed`: first fixed series. The Q18 MV was **not used** (no histogram, see M2), so Q18 took 1.95 s and the total was 8.07 s (−18%). Fixed by adding the histogram; this is the reason for `fixed2`.

## Diagnosis (evidence: `results/evidence/c10_reference/plan_Q*.txt`)

- All top queries do `TABLE ACCESS FULL` on LINEITEM (6M rows, 808 MB, ~102K blocks). Q18 and Q21 read it twice.
- Full scans of LINEITEM are **direct path reads**: about 102K physical reads on every execution (autotrace), even when the query is repeated.
- The **LINEITEM PK is (L_LINENUMBER, L_ORDERKEY)**, so no index starts with `l_orderkey`. Every join on the order key must scan.
- `v$option`: **Parallel execution = FALSE** (the DOP 2 setting of the runs has no effect). Available: Partitioning, MV rewrite, Bitmap indexes, Basic and Advanced compression, In-Memory.

## Measures (`work/fix_c10.sql`)

| # | Structure | For | Why (from the plan) | Query before → after (ref2 → fixed2) |
|---|---|---|---|---|
| M1 | MV `MV_Q1_LINEITEM_AGG` grouped by (l_shipdate, flag, status), query rewrite | Q1 | Full scan of 6M rows, filter keeps ~95%, 4-row result. An index cannot help. Grouping by date makes the MV work for the random date of every run. | Q1 1.341 → 0.005 s |
| M2 | MV `MV_Q18_ORDER_QTY` (sum(l_quantity) per order) + index (sum_qty, l_orderkey) + **histogram on sum_qty** | Q18 | Subquery groups 6M rows into 1.5M orders to keep only a handful. MV = 1.5M pre-grouped rows. | Q18 0.775 → 0.060 s |
| M3 | Join MV `MV_Q5_NATION_REVENUE` (o_orderdate, n_name, r_name) | Q5 | 6-table join, full scans, grouped into 25 nations. Region and year change every run, so they are kept as columns. | Q5 0.773 → 0.047 s |
| M4 | Indexes `LINEITEM_SK_OK_DATES_IDX` (l_suppkey, l_orderkey, commit, receipt) and `LINEITEM_OK_SK_DATES_IDX` (l_orderkey, l_suppkey, commit, receipt) | Q21 | The plan did a MERGE JOIN CARTESIAN of NATION × 3M line items, then a second full scan. Now: nation → ~400 suppliers → index range scan; EXISTS/NOT EXISTS answered from the second index. | Q21 1.016 → 0.799 s (direct test 1.03 → 0.5) |
| M5 | Index `LINEITEM_PK_SK_SHIP_IDX` (l_partkey, l_suppkey, l_shipdate, l_orderkey, l_quantity, l_extendedprice, l_discount) | Q9 (+Q17, Q19, Q8, Q3, Q20) | Q9 filter `p_name like '%x%'` cannot use an index, but a narrow covering index on LINEITEM is cheaper to read. `l_shipdate` is included for Q20. | Q9 0.753 → 0.735; **Q17 0.230 → 0.017; Q19 0.380 → 0.083; Q8 0.351 → 0.122; Q3 0.654 → 0.383** |

Side effects seen (fixed2 vs ref2): Q6 +0.08 s and Q14 +0.18 s. Both switched to an INDEX FAST FULL SCAN of M5, which uses the buffer cache and is slower here than a direct-path table scan, even with fewer blocks. Q10 +0.28 s with an unchanged plan (still full scans). The invisible-index test showed the same slowdown with the indexes hidden, so it is not caused by M4/M5.

### Measures tested and rejected
- **Basic compression of LINEITEM** (`alter table ... move online row store compress basic`): 102,917 → 68,141 blocks (−34%), but no gain in the power test (dev3: 6.1 to 7.8 s vs dev2: 6.3 to 6.9 s). The database is CPU-bound, and decompression costs CPU.
- **Plain index on LINEITEM(l_orderkey)**: replaced by `LINEITEM_OK_SK_DATES_IDX` (same leading column).
- **Narrow Q9 index without l_shipdate**: made **Q20 +124%** (nested loops with one table access per row, PART estimated at 1 row) and made the optimizer drop the Q18 MV. Hence l_shipdate in M5 and the Q18 MV index.
- **Parallel query**: not available in Oracle Free.

## Maintenance cost (`results/evidence/c10_fixed/maintenance_cost.txt`, `apply_fix_c10.txt`)

| Structure | Size (MB) | Build (s) | Complete refresh (s) |
|---|---|---|---|
| MV_Q1_LINEITEM_AGG | 0.3 | 2.6 | 2.0 |
| MV_Q18_ORDER_QTY + MV_Q18_SUMQTY_IDX | 29 + 34 | 2.2 + 0.6 | 23.0 (atomic refresh = DELETE + INSERT of 1.5M rows, with the index maintained) |
| MV_Q5_NATION_REVENUE | 6 | 2.3 | 5.0 |
| LINEITEM_SK_OK_DATES_IDX | 248 | 5.1 | n/a |
| LINEITEM_OK_SK_DATES_IDX | 248 | 5.7 | n/a |
| LINEITEM_PK_SK_SHIP_IDX | 304 | 7.0 | n/a |
| **Total** | **~870 MB** (LINEITEM itself: 808 MB) | **~36 s** (whole script) | |

- **DML cost of the 3 LINEITEM indexes**: inserting 60,000 rows (1% of LINEITEM) into a copy of LINEITEM took 0.25 s with only the PK and 0.76 s with the 3 indexes (**≈3×**). This is optimistic, because the copy's indexes were small.
- **MV freshness**: `REFRESH COMPLETE ON DEMAND` + `query_rewrite_integrity = ENFORCED`. After any change to the base tables, the MVs are STALE and Oracle stops using them (answers stay correct, speed goes back to baseline) until `dbms_mview.refresh`. This is acceptable for a replica refreshed by a batch; otherwise use FAST refresh with MV logs (extra cost on every DML).

## Methodology notes (worth a paragraph in the report)
- **sql_id changes every run**: HammerDB fills the TPC-H parameters with random values, so the text changes and so does the sql_id. Identify queries by their text and compare plans by **plan hash value**.
- The TPCH cursors leave the shared pool soon after the run, so `@plan` afterwards says "cannot be found". The plans were captured *during* a diag run with `work/catch_plans.sql` (polling V$SQL from one session) and split with `work/c10/split_plans.py`.
- Query rewrite is **cost-based**. A new index can make the optimizer stop using an MV (it happened twice with Q18). Always check the plans of all 22 queries after each change, not only the target query.
- Direct per-query tests: `work/c10/timeq.sh` (autotrace: time, consistent gets, access paths).
- Run-to-run noise on this laptop is ±10–20% per query. Only compare series measured back to back on a clean database.
