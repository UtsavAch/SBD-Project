# C10: The report that never ends (progress notes)

## Final result (success criterion: total at least 30% below the baseline; 50% is excellent)

Both series ran on a **clean database** (reset → `lab arm c10` → runs), back to back on 2026-12-04.
Fix: `work/fix_c10.sql` (final version, 14 structures).

| Phase | n | Totals per run (s), sum of the 22 query times | Mean | SD | 95% CI (t=2.776) | Geomean (mean of runs) |
|---|---|---|---|---|---|---|
| reference3 | 5 | 10.96, 10.14, 9.89, 9.71, 9.70 | **10.08** | 0.53 | ±0.65 | **0.3469** |
| fixed3 | 5 | 4.81, 3.94, 3.89, 4.42, 3.83 | **4.18** | 0.43 | ±0.53 | **0.0913** |
| change | | | **−58.6%** | | | **−73.7%** |

- 50% threshold = 5.04 s. The mean (4.18) **and every single fixed run** (max 4.81) are below it. Even the upper end of the 95% CI (4.71 s) is −53%.
- The baselines agree: reference (2026-12-03) 10.21 s, reference2 9.90 s, reference3 10.08 s.
- `lab summary c10` rounds totals to whole seconds, so use the sum of the per-query times from `results_olap.csv` (or the .json files).
- Config of every run: 1 VU, 1 query set, DOP 2 (no effect: no parallel execution in Oracle Free).

### History of the series (all kept in `results_olap.csv`)
| Label | What | Mean total | vs its baseline |
|---|---|---|---|
| reference | first baseline | 10.21 | n/a |
| fixed | round 1, Q18 MV **not used** (no histogram) | 8.07 | −18% (vs reference2) |
| reference2 → fixed2 | round 1 (M1–M5) | 9.90 → 6.69 | −32.4% |
| reference3 → fixed3 | round 2 (M1–M11), **final** | 10.08 → 4.18 | **−58.6%** |
| diag, dev, dev2–dev5 | plan captures / design tests | n/a | do not use |

## Diagnosis (evidence: `results/evidence/c10_reference/plan_Q*.txt`)
- All top queries do `TABLE ACCESS FULL` on LINEITEM (6M rows, 808 MB, ~102K blocks). Q18 and Q21 read it twice.
- Full scans of LINEITEM are **direct path reads**: ~102K physical reads on every execution, even when the query is repeated.
- **LINEITEM PK = (L_LINENUMBER, L_ORDERKEY)**, so no index starts with `l_orderkey`.
- `v$option`: **Parallel execution = FALSE**. Available: Partitioning, MV rewrite, Bitmap indexes, compression, In-Memory.
- Most queries scan millions of rows to return a few rows, and their random parameters are mostly **date windows** or a few low-cardinality values (nation, region, ship mode, discount).

## Measures (`work/fix_c10.sql`), query time reference3 → fixed3

| # | Structure | For | Idea | Before → after (s) |
|---|---|---|---|---|
| M1 | MV `MV_Q1_LINEITEM_AGG` (l_shipdate, flag, status) | Q1 | 95% of rows qualify, so an index is useless; pre-aggregate per day, random date = filter on MV | 1.332 → 0.004 |
| M2 | MV `MV_Q18_ORDER_QTY` + index (sum_qty, l_orderkey) + **histogram on sum_qty** | Q18 | sum(l_quantity) per order precomputed | 0.821 → 0.070 |
| M3 | MV `MV_Q5_NATION_REVENUE` (o_orderdate, n_name, r_name) | Q5 | 6-table join precomputed per day and nation | 0.716 → 0.057 |
| M4 | 2 indexes (l_suppkey, l_orderkey, dates), (l_orderkey, l_suppkey, dates) | Q21 | start from the nation's ~400 suppliers (no cartesian); EXISTS checks from the index | 1.035 → 0.836 |
| M5 | Index (l_partkey, l_suppkey, l_shipdate, l_orderkey, l_quantity, l_extendedprice, l_discount) | Q17, Q19, Q8, Q3, Q20 | covering index for joins on l_partkey | Q17 0.255 → 0.018, Q19 0.395 → 0.085, Q8 0.357 → 0.125, Q3 0.684 → 0.398 |
| M6 | MV `MV_Q6_DISCOUNT` (l_shipdate, l_discount, l_quantity) | Q6 | all 3 random filters are grouping columns | 0.211 → 0.078 |
| M7 | MV `MV_Q7_NATION_PAIRS` (supp nation, cust nation, l_shipdate) | Q7 | year derived from l_shipdate | 0.376 → 0.122 |
| M8 | MV `MV_Q9_PART_PROFIT` (l_partkey, n_name, year), PART **not** in the MV | Q9 | Oracle joins PART to the MV to apply `p_name like '%x%'` | 0.792 → 0.195 |
| M9 | MV `MV_Q10_CUST_RETURNS` (o_custkey, o_orderdate, l_returnflag) | Q10 | narrow MV; CUSTOMER/NATION text columns joined by Oracle | 0.531 → 0.128 |
| M10 | MV `MV_Q12_SHIPMODE` (l_shipmode, l_receiptdate), fixed predicates inside | Q12 | the two CASE sums written exactly as in the query | 0.412 → 0.005 |
| M11 | MV `MV_Q14_PROMO` (l_shipdate) | Q14 | promo and total revenue per day | 0.284 → 0.004 |

Plans in `results/evidence/c10_fixed/plan_Q*.txt`: query rewrite is used by **Q1, Q5, Q6, Q7, Q9, Q10, Q12, Q14, Q18**.

Not improved / side effects (fixed3 vs reference3):
- Q13 +2% (no LINEITEM, `o_comment not like '%w1%w2%'` with random words): nothing to precompute.
- Q20 +41% (0.30 → 0.43), Q2/Q11/Q15/Q16 +10–40% (small absolute values). Possible causes: nested loops through M5 with PART estimated at 1 row (Q20), and buffer cache pressure (more segments share the 1.1 GB cache; in a power test each query runs once, so its blocks are often not in the cache).

### Measures tested and rejected
- **Basic compression of LINEITEM**: −34% blocks, no gain (CPU-bound; decompression costs CPU).
- **Plain index on LINEITEM(l_orderkey)**: replaced by the M4 index with the same leading column.
- **Narrow Q9 index without l_shipdate**: Q20 +124% and the optimizer dropped the Q18 MV.
- **Parallel query**: not available in Oracle Free.

## Maintenance cost (`results/evidence/c10_fixed/maintenance_cost.txt`, `apply_fix_c10.txt`)

| Structure | Size (MB) | Build (s) |
|---|---|---|
| MV_Q1_LINEITEM_AGG | 0.3 | 2.5 |
| MV_Q18_ORDER_QTY + MV_Q18_SUMQTY_IDX | 29 + 34 | 2.4 + 0.6 |
| MV_Q5_NATION_REVENUE | 6 | 3.1 |
| LINEITEM_SK_OK_DATES_IDX | 248 | 6.0 |
| LINEITEM_OK_SK_DATES_IDX | 248 | 5.8 |
| LINEITEM_PK_SK_SHIP_IDX | 304 | 6.5 |
| MV_Q6_DISCOUNT | 46 | 4.2 |
| MV_Q7_NATION_PAIRS | 136 | 8.5 |
| MV_Q9_PART_PROFIT | 96 | 9.8 |
| MV_Q10_CUST_RETURNS | 80 | 6.1 |
| MV_Q12_SHIPMODE | 0.7 | 2.0 |
| MV_Q14_PROMO | 0.2 | 1.8 |
| **Total** | **~1,230 MB** (1.5× LINEITEM's 808 MB; user data is still far below the 12 GB limit) | **~65 s** (+ ~6 s statistics) |

- **Complete refresh of all 9 MVs: 127 s** (Q7 28 s, Q18 27 s, Q9 26 s, Q10 21 s, Q6 15 s; the others under 5 s). An atomic complete refresh = DELETE + INSERT, so it is slower than the build.
- **DML cost of the 3 LINEITEM indexes**: inserting 60,000 rows (1% of LINEITEM) into a copy took 0.23 s with only the PK and 0.87 s with the 3 indexes (**≈3.8×**).
- **Freshness**: `REFRESH COMPLETE ON DEMAND` + `query_rewrite_integrity = ENFORCED`. After any change to the base tables, the MVs are STALE and Oracle stops using them: answers stay correct but performance goes back to the baseline until the next refresh (~2 min). This is acceptable for a replica refreshed by a nightly batch. For fresher data, use FAST refresh with MV logs (extra cost on every insert).

## Methodology notes (worth a paragraph in the report)
- **sql_id changes every run** (HammerDB randomises the parameters). Identify queries by text and compare plans by **plan hash value**.
- TPCH cursors leave the shared pool quickly. Plans were captured *during* a diag run with `work/catch_plans.sql` and split with `work/c10/split_plans.py`.
- **Query rewrite is cost-based.** New indexes made the optimizer drop the Q18 MV twice; the cause was a cardinality misestimate (no histogram). Check the plans of all 22 queries after every change.
- **MV design rule used here**: group by the column of each random filter (dates, nation, ship mode, discount...), keep tables with unpredictable filters (PART for `like '%x%'`) or wide text columns (CUSTOMER) out of the MV and let Oracle join them, and write every aggregate expression exactly as in the query.
- Run-to-run noise is ±10–20% per query, so only compare series measured back to back on a clean database.
- Tools: `work/c10/timeq.sh` (time and gets for single queries), `work/c10/maintenance_cost.sql`.
