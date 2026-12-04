# C10 – "The report that never ends"

**Physical design for an analytics (OLAP) workload on Oracle**

Course: Sistemas de Bases de Dados (SBD), Track B · Challenge C10 · Workload: TPROC-H (OLAP)

---

## 1. Summary

The analytics team runs a quarterly report of 22 OLAP queries on a database replica, and it is too slow. They asked for **at least 30% less total time, without new hardware**.

Nothing was broken. The OLAP schema had only primary keys and foreign keys, so every query had to read the biggest table, LINEITEM (6 million rows, 808 MB), from start to finish, often to return just a few rows. The problem was the **physical design**.

The fix added **9 materialized views** (pre-computed results that Oracle uses automatically through *query rewrite*) and **5 indexes** (4 on LINEITEM and 1 on a materialized view). No query text was changed.

**Final result**: 5 runs per phase, both on a clean database, back to back:

| | Baseline (`reference3`) | After the fix (`fixed3`) | Change |
|---|---|---|---|
| Mean total time (sum of the 22 query times) | **10.08 s** | **4.18 s** | **−58.6%** |
| Geometric mean of the query times | **0.3469 s** | **0.0913 s** | **−73.7%** |

The target of −30% was met, and so was the "excellent" level of −50%. Even the slowest run after the fix (4.81 s) is below the 50% threshold (5.04 s).

The price is about **1.2 GB of extra storage**, about **2 minutes to refresh** the materialized views after the data changes, and inserts into LINEITEM that are about **3.8× slower** because of the new indexes. Section 12 discusses these costs.

---

## 2. The challenge

**Ticket (BI-118, Analytics):** *"The quarterly report (the 22 OLAP queries) runs on the replica and takes too long. We want to cut the total time by at least 30%, without new hardware."*

**Starting state:** OLAP schema `TPCH`, scale factor 1, about 6 million rows in LINEITEM, with primary keys and foreign keys only. There is no incident to find; the problem is the physical design.

**Objectives (from the statement):**

1. Measure the power test and find the 3 to 5 queries that weigh most in the total time.
2. For each one, diagnose the execution plan and propose a justified physical measure.
3. Measure the gain per query and the maintenance cost of each structure.

**Rules:**

- The workload's queries **may not be rewritten**.
- Physical structures, statistics and session or PDB parameters are allowed, with justification.
- Oracle Free limits: 2 CPU cores, 2 GB of RAM, 12 GB of user data.

**Success criterion:** the total power-test time must be at least 30% below the baseline (50% is excellent), with 5 runs per phase. Report the geometric mean of the query times as well as the total.

---

## 3. Key ideas, in simple words

These are the concepts used in the rest of the report.

**OLTP vs OLAP.** OLTP (challenges C01 to C09) means many tiny transactions, each touching a few rows. OLAP (this challenge) means a few very big queries, each reading millions of rows to compute totals. In OLAP, the main cost is **how much data each query has to read and process**.

**Power test.** The 22 queries run **one after another, once each, in a single stream**. The total time is the sum of the 22 query times. Because each query runs only once, its data is often not in memory yet.

**Geometric mean.** Multiply the 22 query times and take the 22nd root. Unlike the total, one huge query cannot dominate it, so it rewards speeding up small queries too. The statement asks for both numbers.

**Execution plan.** The step-by-step recipe Oracle chooses to run a query. It is read from the most indented line outwards. Important operations here:

- `TABLE ACCESS FULL`: read the whole table.
- `INDEX RANGE SCAN`: use an index to find only some rows.
- `INDEX FAST FULL SCAN`: read the whole index instead of the table. This is useful when the index is smaller and contains all the columns the query needs.
- `HASH JOIN` / `NESTED LOOPS`: two ways to join tables.
- `MAT_VIEW REWRITE ACCESS`: Oracle answers the query from a materialized view.

**B-tree index.** The normal index. It helps when a query needs **a small part** of a table. When a query needs almost all rows, reading the whole table is faster than millions of index lookups.

**Covering index.** An index that contains **every column a query needs**. Oracle can then read the index alone, which is narrower and smaller than the table, and never touch the table.

**Materialized view (MV).** A query result **stored like a table**, for example a join plus a GROUP BY that is already computed.

**Query rewrite.** With `ENABLE QUERY REWRITE`, Oracle checks whether a query can be answered from an MV. If it can, and the MV plan is cheaper, Oracle uses the MV **automatically, without changing the query text**. That is what makes MVs legal under the "no query rewriting" rule.

**Freshness.** An MV is a copy. When the base tables change, it becomes **stale** until it is refreshed. With the default setting `query_rewrite_integrity = ENFORCED`, Oracle **does not use a stale MV**: answers stay correct, but the speed-up disappears until the refresh.

**Optimizer statistics and histograms.** The optimizer chooses plans by *estimated cost*, using statistics about the data (row counts, distinct values, minimum and maximum). A **histogram** describes how values are distributed. Without one, Oracle assumes values are spread evenly between the minimum and maximum, and that can be badly wrong.

**Buffer cache and direct path reads.** The buffer cache is Oracle's memory for data blocks (about 1.1 GB here). Big full table scans often skip the cache and read straight from disk (*direct path reads*). Index fast full scans go through the cache.

---

## 4. Environment and method

### 4.1 Platform

| Item | Value |
|---|---|
| Computer | Apple M1, 16 GB RAM, macOS 27.0.1 |
| Docker | Docker Desktop, server 28.3.2, VM with 8 CPUs and 7.65 GB |
| Database | Oracle AI Database 26ai Free, release 23.26.1 (container `sbd-oracle`); PDB `FREEPDB1`; schema `TPCH` |
| Oracle Free limits | 2 CPU cores (`cpu_count = 2`), SGA about 1.5 GB (buffer cache about 1.1 GB), PGA target 512 MB |
| Workload generator | HammerDB 6.1.1 (TPROC-H) through the `lab` tool, in the `sbd-lab` container on the same host |
| Run parameters | 1 virtual user, 1 query set, degree of parallelism 2, scale factor 1 (the same for every run) |

### 4.2 Measurement procedure

Each phase was measured with the commands from the statement:

```
docker compose down && docker compose up -d --wait     # clean database
lab arm c10                                            # only refreshes the statistics
lab runh --label reference3 --runs 5                   # baseline
lab apply /work/mine/fix_c10.sql                       # physical design
lab runh --label fixed3 --runs 5                       # after the fix
lab summary c10
```

Measurement rules followed:

- **5 runs per phase**. The report gives the mean, standard deviation, minimum and maximum, and the 95% confidence interval (Student t, 4 degrees of freedom, t = 2.776).
- **Clean database**: the final baseline and fixed series were measured right after a reset, back to back, so they share the same machine conditions.
- **Same parameters** in every run (see 4.1).
- **Total time = sum of the 22 per-query times** from `results_olap.csv`. The `total_s` column and `lab summary` round to whole seconds, which is too coarse to judge a 30% or 50% target.
- **Every run is kept** in `results/results_olap.csv`, including diagnostic and test runs (section 4.3).

### 4.3 The series in `results_olap.csv`

| Label | Purpose | Runs | Mean total |
|---|---|---|---|
| `reference` | first baseline (2026-12-03) | 5 | 10.21 s |
| `diag` | runs used only to capture execution plans | 8 | not used |
| `dev`, `dev2`, `dev3`, `dev4`, `dev5` | quick tests while designing the fix | 3 each | not used |
| `reference2` → `fixed` | round 1, **failed**: the Q18 MV was not used (missing histogram, section 9.1) | 5 → 5 | 9.90 → 8.07 s (−18%) |
| `reference2` → `fixed2` | round 1 (measures M1 to M5) | 5 → 5 | 9.90 → 6.69 s (−32.4%) |
| `reference3` → `fixed3` | **final**: round 2 (measures M1 to M11) | 5 → 5 | **10.08 → 4.18 s (−58.6%)** |

The three baselines agree (10.21, 9.90 and 10.08 s), so the baseline is reproducible.

---

## 5. Baseline measurement

### 5.1 Totals

First baseline (`reference`, 5 runs): totals of 11.28, 9.86, 10.10, 10.06 and 9.75 s, mean **10.21 s** (SD 0.62), geometric mean about 0.356 s.

Run 1 was clearly slower (11.28 s). It was the first run after the database started, so its data was not in memory yet (a "cold" run).

### 5.2 The queries that weigh most

Average time over the 5 baseline runs:

| Rank | Query | Mean (s) | SD (s) | Share of the total |
|---|---|---|---|---|
| 1 | Q1 | 1.328 | 0.036 | 13.0% |
| 2 | Q21 | 1.027 | 0.015 | 10.1% |
| 3 | Q18 | 0.831 | 0.022 | 8.1% |
| 4 | Q9 | 0.815 | 0.026 | 8.0% |
| 5 | Q5 | 0.712 | 0.099 | 7.0% |
| 6 | Q3 | 0.698 | 0.115 | 6.8% |

Together the top 5 are about 46% of the total. Q5 and Q3 are practically tied: the difference (0.014 s) is far smaller than their spread (about 0.1 s).

**First conclusion:** the top 5 alone cannot deliver a large gain. To save 30% (about 3 s), they would need to become about 65% faster on average. So the plan also had to look for structures that help many queries at once.

---

## 6. Collecting the evidence (and two surprises)

The plan was to find each query's `sql_id` with `@top_sql` and read its plan with `@plan <sql_id>`. Two problems appeared.

**Surprise 1: the sql_id changes on every run.**

- HammerDB fills each TPC-H query with **random values** on every run. For example, Q1 used `interval '102' day` in one run and `'119' day` in another, and Q21 used `n_name = 'MOROCCO'`.
- The `sql_id` is computed from the exact text, so each run produces new sql_ids. An sql_id noted after one run can never be found again.
- **Consequence:** queries were identified **by their text**, and plans were compared by **plan hash value**, which stays the same as long as the plan does not change. Q1 had plan hash 119192358 in every baseline capture.

**Surprise 2: the cursors leave memory quickly.**

- About 40 minutes after the baseline runs, none of the TPCH queries were left in `V$SQL`.
- Even plans read about a minute after a run were partly gone ("cannot be found").

**Solution:** a small capture script, `work/catch_plans.sql`.

- It runs inside **one** SQL*Plus session **during** a diagnostic run.
- Every 50 ms it checks `V$SQL` for new TPCH queries, and prints each plan immediately with `DBMS_XPLAN.DISPLAY_CURSOR`.
- `work/c10/split_plans.py` splits the output into one file per query (`plan_Qnn_<sql_id>.txt`), recognising each TPC-H query by a fixed fragment of its text.
- Capture runs used the label `diag` and were never mixed with the timed runs, because polling uses CPU on a 2-core database.

A second helper, `work/c10/timeq.sh`, runs a single query 3 times as the TPCH user with `autotrace`. It prints the elapsed times, the logical reads (consistent gets) and the access paths. Its timings matched HammerDB's: Q1 took 1.27 to 1.58 s directly, against 1.33 s in the power test.

---

## 7. Diagnosis

### 7.1 Findings that apply to the whole workload

1. **Every top query reads LINEITEM in full** (`TABLE ACCESS FULL`, about 102,000 blocks). Q18 and Q21 read it **twice**.
2. **The full scans read from disk every time.** Autotrace showed 102,416 consistent gets and **102,405 physical reads** for Q1, even on its third run in a row. Big full scans use *direct path reads*, which skip the buffer cache.
3. **The LINEITEM primary key is `(L_LINENUMBER, L_ORDERKEY)`.** Its first column is the line number, so **no index starts with `l_orderkey`**, and every join or lookup by order number must scan.
4. **Parallel query is not available.** `v$option` shows `Parallel execution = FALSE` in Oracle Free. The DOP = 2 setting of the runs therefore has no effect, and no plan contains `PX` operations.
5. **Available options** (`v$option`): Partitioning, Materialized view rewrite, Bit-mapped indexes, Basic and Advanced Compression, Zone Maps and the In-Memory Column Store (with `inmemory_size = 0`).
6. **Pattern:** most queries read millions of rows and return a handful. Their random parameters are mostly **date windows** or a few low-cardinality values (nation, region, ship mode, discount). This is what made materialized views the main tool.

### 7.2 Q1: pricing summary report (1.33 s)

```
| 0 | SELECT STATEMENT   |          |       |       | 28016 |
| 1 |  SORT GROUP BY     |          |     5 |   135 | 28016 |
|*2 |   TABLE ACCESS FULL| LINEITEM | 5723K |  147M | 27922 |
   2 - filter("L_SHIPDATE"<=TO_DATE(' 1998-08-04 ...'))
```

- Oracle reads all 6 million rows. The filter (`l_shipdate <= 1998-12-01 minus N days`) **keeps about 95%** of them.
- The rows are then grouped into **4 rows** (return flag × line status).
- The full scan is over 99% of the cost (27,922 out of 28,016).
- **An index on `l_shipdate` would not help.** With 95% of the rows qualifying, millions of single-row lookups would be slower than one sequential scan.
- **Diagnosis:** a huge scan for a tiny, always identically grouped result. This is a textbook case for a **pre-aggregated materialized view**.

### 7.3 Q21: suppliers who kept orders waiting (1.03 s)

```
|*13 | MERGE JOIN CARTESIAN |          | 3042K |
|*14 |  TABLE ACCESS FULL   | NATION   |     1 |
|*16 |  TABLE ACCESS FULL   | LINEITEM | 3042K |   (l1: receipt > commit)
| 17 | TABLE ACCESS FULL    | LINEITEM | 6002K |   (l3: NOT EXISTS check)
```

- Oracle filters LINEITEM on `l_receiptdate > l_commitdate` (about 3 million rows).
- It then combines these 3 million rows with the one matching nation through a **Cartesian product**, and only later joins SUPPLIER, which is where the nation actually filters the rows.
- It reads LINEITEM a **second time** for the `EXISTS` / `NOT EXISTS` checks.
- **Diagnosis:** Oracle cannot start from the selective side, "the about 400 suppliers of this nation", because no index on LINEITEM starts with `l_suppkey`. It also cannot check "other suppliers on the same order" without scanning, because no index starts with `l_orderkey`.

### 7.4 Q18: large-volume customers (0.83 s)

```
| 9 | HASH GROUP BY       |          |     1 |   (subquery: having sum(l_quantity) > 314)
|10 |  TABLE ACCESS FULL  | LINEITEM | 6002K |
|15 | TABLE ACCESS FULL   | LINEITEM | 6002K |   (outer join to the qualifying orders)
```

- The subquery `select l_orderkey from lineitem group by l_orderkey having sum(l_quantity) > N` groups **6 million rows into 1.5 million orders** to keep only a few dozen.
- Then LINEITEM is read **again** to join those orders.
- **Diagnosis:** the expensive part, the quantity per order, is the same every run; only the limit `N` changes. It can be pre-computed once.

### 7.5 Q9: product type profit (0.82 s)

```
|*10 | TABLE ACCESS FULL | PART     | 10000 |   p_name like '%blush%'
| 11 | TABLE ACCESS FULL | LINEITEM | 6002K |
|  8 | TABLE ACCESS FULL | PARTSUPP |  800K |
| 12 | TABLE ACCESS FULL | ORDERS   | 1500K |
```

- This is a 6-table join with full scans of LINEITEM, PARTSUPP and ORDERS.
- The only filter is `p_name like '%color%'`. Because the pattern **starts with a wildcard**, no index on PART can help.
- **Diagnosis:** the filter cannot be pre-computed, because the colour is random. But the rest of the join and the profit expression can be, if PART is left out of the pre-computed part.

### 7.6 Q5: local supplier volume (0.71 s)

- This is a 6-table join (CUSTOMER, ORDERS, LINEITEM, SUPPLIER, NATION, REGION) with full scans of LINEITEM and ORDERS.
- The result is grouped into at most 25 rows, one per nation.
- The random parameters are one region and a one-year window of `o_orderdate`.
- **Diagnosis:** a join MV grouped by order date, nation and region would let Oracle answer any region and year from a small table.

---

## 8. The plan

From the diagnosis, the strategy was:

1. **Pre-compute with materialized views wherever the result is small and the random part of the query is a filter.** Group the MV by **the column of the random filter**, so that whatever value HammerDB picks becomes a filter on the small MV, and Oracle adds the matching rows up.
2. **Add indexes where Oracle needs to start from a selective side or check rows by order or part number.** Make them **covering** (include every column the query needs), so Oracle reads only the index.
3. **Do not change any query.** Rely on query rewrite, and check in the plans that Oracle really uses each structure.
4. **After every change, run the full power test**, not just the target query, because a new structure can change the plans of other queries.
5. **Measure the cost** of each structure: size, build time, refresh time and DML overhead.

Rules used to design every MV, so that query rewrite works:

- `ENABLE QUERY REWRITE` in the definition.
- Every aggregate written **exactly** as in the query (for example `sum(l_extendedprice * (1 - l_discount))`), because rewrite matches expressions.
- `COUNT(column)` next to every `SUM(column)`, so that Oracle can compute `AVG` and roll up safely.
- Tables with unpredictable filters (PART with `like '%x%'`) or wide text columns (CUSTOMER) are **left out** of the MV. The MV keeps their key, and Oracle joins them back.
- Statistics are gathered on every MV, because the optimizer chooses rewrite **by cost**.

The fix was built in two rounds. Round 1 (M1 to M5) targeted the top 5 queries. Round 2 (M6 to M11) went after the next set of queries to reach 50%.

---

## 9. The fixes, round 1: the top 5 queries (M1 to M5)

All the SQL is in `work/fix_c10.sql`, with a comment explaining each structure.

### M1: materialized view for Q1

```sql
create materialized view tpch.mv_q1_lineitem_agg
  build immediate refresh complete on demand enable query rewrite
as
select l_shipdate, l_returnflag, l_linestatus,
       sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price,
       sum(l_extendedprice * (1 - l_discount)) as sum_disc_price,
       sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge,
       sum(l_discount) as sum_disc,
       count(l_quantity) as cnt_qty, count(l_extendedprice) as cnt_price,
       count(l_discount) as cnt_disc, count(*) as count_order
from tpch.lineitem
group by l_shipdate, l_returnflag, l_linestatus;
```

- **Why group by `l_shipdate`?** The date limit changes every run. An MV built for one fixed date would not match the next run. With one row per day, Oracle keeps the days up to the requested date and rolls them up into the 4 groups.
- **Why the `COUNT` columns?** Q1 asks for averages. Oracle computes `AVG(x)` as `SUM(x) / COUNT(x)`, so the MV must store both.
- **Size:** 3,815 rows (0.3 MB) instead of 6 million.
- **Result:** Q1 dropped from **1.33 s to 0.004 s**, and logical reads from 102,416 to 37. The plan changed from `TABLE ACCESS FULL LINEITEM` to `MAT_VIEW REWRITE ACCESS FULL MV_Q1_LINEITEM_AGG`.

### M2: materialized view, index and histogram for Q18

```sql
create materialized view tpch.mv_q18_order_qty
  build immediate refresh complete on demand enable query rewrite
as select l_orderkey, sum(l_quantity) as sum_qty, count(*) as cnt
   from tpch.lineitem group by l_orderkey;

create index tpch.mv_q18_sumqty_idx on tpch.mv_q18_order_qty(sum_qty, l_orderkey);

-- statistics with an explicit histogram on sum_qty
dbms_stats.gather_table_stats('TPCH','MV_Q18_ORDER_QTY', cascade => true,
     method_opt => 'FOR ALL COLUMNS SIZE AUTO FOR COLUMNS SUM_QTY SIZE 254');
```

- **The MV** stores each order's total quantity: 1.5 million rows (29 MB) instead of 6 million. Oracle used it for **both** parts of Q18, the subquery and the outer `sum(l_quantity)`.
- **The index on `sum_qty`** turns `having sum(l_quantity) > N` into a small range scan.
- **The histogram** was the hardest part, explained in section 9.1.
- **Result:** Q18 dropped from **0.82 s to 0.07 s**.

#### 9.1 Why Q18 needed a histogram: the optimizer stopped using the MV, twice

1. **First time.** After the M5 index existed, Q18 became *slower* than the baseline (about 1.95 s). The plan showed that Oracle **no longer used the MV**. It grouped 6 million rows through an index fast full scan instead (estimated cost 8,712). The MV plan was estimated at 13,175, so Oracle chose the cheaper-looking plan.
2. **The cause.** For `sum_qty > 314`, Oracle estimated **85,843 orders**, when only a few dozen qualify. Order totals follow a bell curve. Without a histogram, Oracle assumes the values are spread evenly between the minimum and maximum, and that gives a far too high estimate. A high estimate makes the MV plan look expensive.
3. **Why it worked during testing.** In the test database, earlier test queries had already filtered on `sum_qty`. Oracle's automatic statistics (`SIZE AUTO`) only create a histogram on columns that have been **used in filters**, so a histogram had been created by accident.
4. **Second time.** On a clean database there is no such usage history, so no histogram. The first formal fixed series (`fixed`) therefore lost the Q18 gain: Q18 took 1.95 s and the total was only −18%.
5. **The fix.** Gather the MV statistics with an **explicit histogram on `sum_qty`**. The MV plan then costs **7,240**, less than the 10,547 of the plan without it, and Oracle chooses it on its own on a fresh database.

**Lesson:** query rewrite is a cost-based decision, and a single bad cardinality estimate can silently cancel a materialized view.

### M3: join materialized view for Q5

```sql
create materialized view tpch.mv_q5_nation_revenue
  build immediate refresh complete on demand enable query rewrite
as
select o_orderdate, n_name, r_name,
       sum(l_extendedprice * (1 - l_discount)) as revenue,
       count(l_extendedprice * (1 - l_discount)) as cnt_rev, count(*) as cnt
from tpch.customer, tpch.orders, tpch.lineitem, tpch.supplier, tpch.nation, tpch.region
where c_custkey = o_custkey and l_orderkey = o_orderkey and l_suppkey = s_suppkey
and c_nationkey = s_nationkey and s_nationkey = n_nationkey and n_regionkey = r_regionkey
group by o_orderdate, n_name, r_name;
```

- The join predicates are **exactly** the query's, so Oracle can match them.
- The random region and year become filters on `r_name` and `o_orderdate`.
- **Size:** 58,532 rows (6 MB).
- **Result:** Q5 dropped from **0.72 s to 0.06 s**, and logical reads from 128,652 to about 650.

### M4: two indexes for Q21

```sql
create index tpch.lineitem_sk_ok_dates_idx
  on tpch.lineitem(l_suppkey, l_orderkey, l_commitdate, l_receiptdate);
create index tpch.lineitem_ok_sk_dates_idx
  on tpch.lineitem(l_orderkey, l_suppkey, l_commitdate, l_receiptdate);
```

Both indexes contain every LINEITEM column Q21 uses, so the table itself is not read.

- **`(l_suppkey, ...)`** lets Oracle start from NATION, find the about 400 suppliers of the chosen nation, and fetch only their line items with an `INDEX RANGE SCAN` (`NESTED LOOPS`). The `MERGE JOIN CARTESIAN` of 3 million rows **disappeared** from the plan.
- **`(l_orderkey, ...)`** answers the `EXISTS` / `NOT EXISTS` checks on the same order. It is read as an `INDEX FAST FULL SCAN` of 248 MB instead of the 808 MB table.

A first try with a plain index on `l_orderkey` helped only a little. It was replaced by the second index above, which has the same leading column.

**Result:** logical reads dropped from 227,919 to 56,021. In direct tests Q21 went from about 1.03 s to about 0.5 s. In the power test it went from **1.035 s to 0.836 s** (−19%), and it varied more between runs (SD 0.14 s).

### M5: one covering index on the part key (Q9, and others)

```sql
create index tpch.lineitem_pk_sk_ship_idx
  on tpch.lineitem(l_partkey, l_suppkey, l_shipdate, l_orderkey,
                   l_quantity, l_extendedprice, l_discount);
```

- This index starts with the join key to PART and PARTSUPP, and contains every LINEITEM column needed by Q9, Q17, Q19, Q20 and Q8.
- **Effect on Q9:** small. Q9 must still read most of LINEITEM, but now from the 304 MB index instead of the 808 MB table (logical reads 146,096 → about 82,000).
- **Effect on other queries:** large. In the power test: **Q17 0.26 → 0.02 s, Q19 0.40 → 0.09 s, Q8 0.36 → 0.13 s, Q3 0.68 → 0.40 s**.
- **Why `l_shipdate` is in it:** the first version did not include `l_shipdate`, and **Q20 became +124% slower**. Oracle estimated that only 1 part matches `p_name like 'forest%'` (really about 2,000), chose nested loops through the index, and then needed one LINEITEM table access per row to read `l_shipdate`. With `l_shipdate` in the index, Q20 is answered from the index alone.

### 9.2 Measures tested and rejected

| Measure | What happened | Decision |
|---|---|---|
| Basic compression of LINEITEM (`move online row store compress basic`) | 102,917 → 68,141 blocks (−34%), all MVs stayed FRESH, but the power test did **not** improve (6.1 to 7.8 s, against 6.3 to 6.9 s without it). The database is CPU-bound, and decompressing costs CPU. | Rejected |
| Plain index on `LINEITEM(l_orderkey)` | Q18 −25%, Q21 unchanged | Replaced by the M4 index with the same leading column |
| Narrow Q9 index without `l_shipdate` | Q20 +124%, and Oracle stopped using the Q18 MV | Replaced by M5 |
| Parallel query | Not available in Oracle Free (`v$option`) | Not possible |

### 9.3 A permission problem when applying the script

The first `lab apply` failed with `ORA-01031: insufficient privileges`.

- `lab apply` connects as SYSTEM. Creating an MV **in another user's schema** requires privileges granted **directly**, and SYSTEM only has them through the DBA role.
- The script stops at the first error, so nothing had been created.
- **Fix:** the script starts with `connect tpch/tpch@&CONN` and creates everything as the owner, TPCH.

### 9.4 Result of round 1

`reference2` → `fixed2` (clean database, 5 + 5 runs): mean total **9.90 → 6.69 s (−32.4%)**, geometric mean **0.3375 → 0.1784 s (−47%)**.

This met the 30% target, but with a margin of only 0.24 s. The first fixed run was cold (8.48 s), and the 95% confidence interval was wide (±1.30 s). That led to round 2.

---

## 10. The fixes, round 2: towards 50% (M6 to M11)

After round 1, about 1.7 s more had to be removed. The largest remaining times were again queries that **scan LINEITEM to produce a tiny result with a random filter**. The same MV rule was applied to each of them.

| # | MV | Query | Grouped by | Rows / size | Why it works |
|---|---|---|---|---|---|
| M6 | `MV_Q6_DISCOUNT` | Q6 | `l_shipdate, l_discount, l_quantity` | about 1.5M / 46 MB | All three random filters (year, discount band, quantity limit) are columns of the MV. |
| M7 | `MV_Q7_NATION_PAIRS` | Q7 | supplier nation, customer nation, `l_shipdate` | 136 MB | The random pair of nations becomes a filter. Oracle derives `extract(year from l_shipdate)` from the date column. |
| M8 | `MV_Q9_PART_PROFIT` | Q9 | `l_partkey, n_name, extract(year from o_orderdate)` | 1.6M / 96 MB | PART is **not** in the MV. Oracle joins PART to it to apply `p_name like '%x%'`. The other 4 joins and the profit expression are pre-computed. |
| M9 | `MV_Q10_CUST_RETURNS` | Q10 | `o_custkey, o_orderdate, l_returnflag` | 80 MB | A narrow MV. The wide CUSTOMER and NATION text columns are joined by Oracle, not stored in it. |
| M10 | `MV_Q12_SHIPMODE` | Q12 | `l_shipmode, l_receiptdate` | about 18K / 0.7 MB | The two fixed predicates (`commit < receipt`, `ship < commit`) are inside the MV. The two CASE sums are written exactly as in the query. |
| M11 | `MV_Q14_PROMO` | Q14 | `l_shipdate` | about 2.5K / 0.2 MB | Promo and total revenue per day. Q14's ratio is computed from the two sums. |

Results in direct tests:

| Query | Before | After |
|---|---|---|
| Q6 | 0.25 s | 0.04 s |
| Q7 | 0.35 s | 0.07 s |
| Q9 | about 0.6 s | 0.10 s |
| Q10 | 0.50 s | 0.08 s |
| Q12 | 0.65 s | 0.005 s |
| Q14 | 0.23 s | 0.004 s |

Every one of them used its MV (`MAT_VIEW REWRITE ACCESS FULL`).

Intermediate full tests: with M6, M7, M9, M10 and M11 the mean total was 5.45 s (`dev4`, −45%). Adding M8 brought it to 4.56 s (`dev5`, −54%).

---

## 11. Final results

### 11.1 Totals and the success criterion

Clean database, 5 + 5 runs, measured on 2026-12-04 between 18:03 and 18:06.

| Phase | Run 1 | Run 2 | Run 3 | Run 4 | Run 5 | Mean | SD | Min | Max | 95% CI |
|---|---|---|---|---|---|---|---|---|---|---|
| `reference3` | 10.96 | 10.14 | 9.89 | 9.71 | 9.70 | **10.08** | 0.53 | 9.70 | 10.96 | ±0.65 |
| `fixed3` | 4.81 | 3.94 | 3.89 | 4.42 | 3.83 | **4.18** | 0.43 | 3.83 | 4.81 | ±0.53 |

| Geometric mean per run | Run 1 | Run 2 | Run 3 | Run 4 | Run 5 | Mean |
|---|---|---|---|---|---|---|
| `reference3` | 0.3824 | 0.3572 | 0.3398 | 0.3292 | 0.3262 | **0.3469** |
| `fixed3` | 0.1071 | 0.0898 | 0.0835 | 0.0979 | 0.0781 | **0.0913** |

- **Total time: −58.6%.** The 30% threshold is 7.06 s and the 50% threshold is 5.04 s. The mean (4.18 s), **every** fixed run (maximum 4.81 s) and the upper end of the confidence interval (4.71 s, about −53%) are all below the 50% threshold.
- **Geometric mean: −73.7%.**
- **Difference against spread:** the difference (5.90 s) is more than 10 times larger than either phase's standard deviation, and the two series do not overlap.
- **Trend within a series:** in both phases run 1 is the slowest (cold data), with no further trend from run 2 to run 5.
- **Conclusion: the target is met, including the "excellent" level.**

### 11.2 Per-query results (mean of 5 runs, seconds)

| Query | Baseline | SD | Fixed | SD | Change | Structure that helped |
|---|---|---|---|---|---|---|
| Q1 | 1.332 | 0.025 | 0.004 | 0.002 | −100% | M1 (MV) |
| Q2 | 0.054 | 0.026 | 0.075 | 0.030 | +41% | (none) |
| Q3 | 0.684 | 0.133 | 0.398 | 0.021 | −42% | M5 (index fast full scan) |
| Q4 | 0.397 | 0.017 | 0.320 | 0.031 | −19% | probably M4 (its `EXISTS` on the order key) |
| Q5 | 0.716 | 0.063 | 0.057 | 0.016 | −92% | M3 (MV) |
| Q6 | 0.211 | 0.026 | 0.078 | 0.020 | −63% | M6 (MV) |
| Q7 | 0.376 | 0.006 | 0.122 | 0.016 | −68% | M7 (MV) |
| Q8 | 0.357 | 0.009 | 0.125 | 0.020 | −65% | M5 (index) |
| Q9 | 0.792 | 0.060 | 0.195 | 0.016 | −75% | M8 (MV) |
| Q10 | 0.531 | 0.027 | 0.128 | 0.033 | −76% | M9 (MV) |
| Q11 | 0.089 | 0.004 | 0.110 | 0.011 | +24% | (none) |
| Q12 | 0.412 | 0.096 | 0.005 | 0.001 | −99% | M10 (MV) |
| Q13 | 0.489 | 0.022 | 0.500 | 0.012 | +2% | (none) |
| Q14 | 0.284 | 0.055 | 0.004 | 0.001 | −98% | M11 (MV) |
| Q15 | 0.221 | 0.015 | 0.256 | 0.027 | +16% | (none) |
| Q16 | 0.260 | 0.005 | 0.289 | 0.020 | +11% | (none) |
| Q17 | 0.255 | 0.018 | 0.018 | 0.002 | −93% | M5 (index) |
| Q18 | 0.821 | 0.037 | 0.070 | 0.022 | −91% | M2 (MV + index + histogram) |
| Q19 | 0.395 | 0.007 | 0.085 | 0.006 | −79% | M5 (index) |
| Q20 | 0.301 | 0.022 | 0.426 | 0.065 | +41% | (side effect, see 11.4) |
| Q21 | 1.035 | 0.022 | 0.836 | 0.140 | −19% | M4 (2 indexes) |
| Q22 | 0.070 | 0.001 | 0.076 | 0.006 | +8% | (none) |
| **Total** | **10.08** | | **4.18** | | **−58.6%** | |

### 11.3 What changed in the plans

Plans before: `results/evidence/c10_reference/`. Plans after: `results/evidence/c10_fixed/`.

| Query | Before (main access) | After (main access) |
|---|---|---|
| Q1 | `TABLE ACCESS FULL LINEITEM` (6M rows) | `MAT_VIEW REWRITE ACCESS FULL MV_Q1_LINEITEM_AGG` (3.8K rows) |
| Q5 | full scans of LINEITEM and ORDERS, 6-table join | `MAT_VIEW REWRITE ACCESS FULL MV_Q5_NATION_REVENUE` |
| Q18 | 2 × `TABLE ACCESS FULL LINEITEM` + `HASH GROUP BY` of 6M rows | `INDEX RANGE SCAN MV_Q18_SUMQTY_IDX` + MV, joined to ORDERS by primary key |
| Q21 | `MERGE JOIN CARTESIAN` NATION × 3M rows + 2 full scans of LINEITEM | NATION → SUPPLIER → `INDEX RANGE SCAN LINEITEM_SK_OK_DATES_IDX` (nested loops) + `INDEX FAST FULL SCAN LINEITEM_OK_SK_DATES_IDX` |
| Q9 | full scans of LINEITEM, PARTSUPP, ORDERS, PART | PART (filtered) joined to `MAT_VIEW REWRITE ACCESS FULL MV_Q9_PART_PROFIT` |
| Q6, Q7, Q10, Q12, Q14 | full scan of LINEITEM (+ joins) | `MAT_VIEW REWRITE ACCESS FULL` of their MVs |
| Q17, Q19, Q8, Q20 | full scan of LINEITEM | range scans / fast full scans of `LINEITEM_PK_SK_SHIP_IDX` |

In total, **query rewrite is used by 9 of the 22 queries**: Q1, Q5, Q6, Q7, Q9, Q10, Q12, Q14 and Q18.

### 11.4 What did not improve, and why

- **Q13** (+2%) does not read LINEITEM. Its filter `o_comment not like '%word1%word2%'` uses random words, so there is nothing to pre-compute.
- **Q20** (+41%, 0.30 → 0.43 s) now uses nested loops through the M5 index. Oracle estimates very few matching parts for `p_name like 'xxx%'`, while the real number is about 2,000, so the nested-loops plan does more work than the optimizer expects. In direct tests Q20 was fast (0.07 s) with some parameter values, so the effect depends on the random part name.
- **Q2, Q11, Q15, Q16, Q22** are 8% to 41% slower, but they are small (0.05 to 0.3 s), so this is +0.1 s in total. A likely cause is **buffer cache pressure**: more segments now share the 1.1 GB cache, and since each query runs only once per power test, its blocks have often been pushed out by the time it runs.
- **A related observation.** In round 1, Q6 and Q14 switched from a full table scan to an `INDEX FAST FULL SCAN` of the M5 index. That read fewer blocks but was *slower*, because the index scan goes through the buffer cache while the table scan reads directly from disk. Round 2 removed the problem, since Q6 and Q14 now use MVs.
- **Machine noise.** Single queries vary by ±10% to 20% between runs on this laptop. A test with the indexes made `INVISIBLE` showed that Q10 and Q12 were just as slow with or without the indexes in one session, which shows how much the machine state matters. That is why only series measured back to back on a clean database are compared.

---

## 12. Maintenance cost

Measured with `work/c10/maintenance_cost.sql`. The output is in `results/evidence/c10_fixed/maintenance_cost.txt` and the build times in `apply_fix_c10.txt`.

### 12.1 Space and build time

| Structure | Type | Size (MB) | Build (s) |
|---|---|---|---|
| MV_Q1_LINEITEM_AGG | MV | 0.3 | 2.5 |
| MV_Q18_ORDER_QTY | MV | 29 | 2.4 |
| MV_Q18_SUMQTY_IDX | index on MV | 34 | 0.6 |
| MV_Q5_NATION_REVENUE | MV | 6 | 3.1 |
| LINEITEM_SK_OK_DATES_IDX | index | 248 | 6.0 |
| LINEITEM_OK_SK_DATES_IDX | index | 248 | 5.8 |
| LINEITEM_PK_SK_SHIP_IDX | index | 304 | 6.5 |
| MV_Q6_DISCOUNT | MV | 46 | 4.2 |
| MV_Q7_NATION_PAIRS | MV | 136 | 8.5 |
| MV_Q9_PART_PROFIT | MV | 96 | 9.8 |
| MV_Q10_CUST_RETURNS | MV | 80 | 6.1 |
| MV_Q12_SHIPMODE | MV | 0.7 | 2.0 |
| MV_Q14_PROMO | MV | 0.2 | 1.8 |
| **Total** | | **about 1,230 MB** | **about 65 s** (+ about 6 s of statistics) |

- For comparison, LINEITEM itself is 808 MB. The new structures add about 1.5 times its size.
- The whole TPCH schema was about 1.35 GB before the fix. User data stays far below the 12 GB limit of Oracle Free.
- The indexes are 65% of the extra space but give a smaller part of the gain. The MVs give most of the gain for about 400 MB.

### 12.2 Refresh time of the materialized views

Complete refresh of all 9 MVs: **127 s**.

| MV | Refresh (s) |
|---|---|
| MV_Q7_NATION_PAIRS | 28.0 |
| MV_Q18_ORDER_QTY | 27.0 |
| MV_Q9_PART_PROFIT | 26.0 |
| MV_Q10_CUST_RETURNS | 21.0 |
| MV_Q6_DISCOUNT | 15.0 |
| MV_Q5_NATION_REVENUE | 4.0 |
| MV_Q1_LINEITEM_AGG | 2.0 |
| MV_Q12_SHIPMODE | 2.0 |
| MV_Q14_PROMO | 1.0 |

A refresh takes longer than the first build. By default, a complete refresh is *atomic*: it deletes all rows and inserts them again, maintaining any index, so that readers always see a consistent MV.

### 12.3 Cost for inserts (DML)

60,000 rows (1% of LINEITEM) were inserted into a copy of LINEITEM, which was then dropped, so the real table was not touched:

- with only the primary key: **0.23 s**;
- with the 3 new LINEITEM indexes: **0.87 s**, about **3.8× slower**.

This test is optimistic: the copy's indexes were small, and on the real 6-million-row table each index insert would cost more. The MVs add no cost to inserts, because they are refreshed on demand, but every change to the base tables makes them stale.

### 12.4 Freshness

- The MVs are `REFRESH COMPLETE ON DEMAND`, with `query_rewrite_integrity = ENFORCED` (the default).
- After **any** change to the base tables, they become STALE, and Oracle **stops using them**. The answers stay correct, but query times go back to the baseline until someone runs `DBMS_MVIEW.REFRESH`, which takes about 2 minutes.
- For a **replica** used for a quarterly report and refreshed by a batch job, this is acceptable. The data is loaded, the MVs are refreshed once, and the report then runs many times on fresh MVs.
- If fresher data were needed, the options are:
  - **FAST refresh with MV logs**: only the changes are applied, but every insert into the base tables also writes to a log.
  - **`query_rewrite_integrity = STALE_TOLERATED`**: Oracle keeps using stale MVs and may return slightly old answers.

---

## 13. Answers to the report questions

**1. Bitmap index or B+-tree on low-cardinality columns: when does each win?**

- A **bitmap index** stores one bit-string per distinct value. It wins on **low-cardinality** columns in **read-mostly** data, especially when several conditions are combined with AND/OR (Oracle combines the bitmaps cheaply) or when counting rows. It loses badly under **concurrent DML**, because one change locks a whole range of rows covered by a bitmap piece. That is why it suits a reporting replica, not an OLTP system.
- A **B+-tree** wins for **selective** lookups (few rows), unique keys, ranges on high-cardinality columns, and any table with concurrent updates.
- **In this workload** the low-cardinality filters (`l_returnflag`, `l_shipmode`, `c_mktsegment`, `o_orderstatus`) each keep **a large part** of the table (one third, two sevenths, one fifth...). Fetching that many rows one by one through any index would be slower than a full scan or, better, an MV. So no bitmap index was used. This was a design decision; bitmap indexes were not tested.

**2. Materialized views with query rewrite: data freshness against performance.**

- MVs gave most of the gain: 9 queries, from −63% to −100% each.
- The price is freshness. Section 12.4 explains the details; in short:
  - The MVs are copies, stale after any change to the base data, and need about 2 minutes to refresh.
  - With `ENFORCED` integrity, Oracle never gives a stale answer; it just loses the speed-up until the refresh.
- For a replica loaded in batches, this is a very good trade: refresh once after loading, then run the report fast.
- For live data, you would need FAST refresh (a cost on every DML) or accept stale answers.
- This challenge also showed a second, less obvious cost: **rewrite is cost-based and fragile**. Q18 lost its MV twice, once because a new index made another plan look cheaper and once because of a missing histogram. Every MV needs good statistics and a check of the plan.

**3. Partitioning and partition pruning: are they available in the Free edition?**

- **Yes.** In this Oracle AI Database 26ai Free release, `v$option` shows `Partitioning = TRUE`.
- Range-partitioning LINEITEM by `l_shipdate` (for example by month) would let date-window queries (Q6, Q14, Q12, Q7) read only the partitions they need (**partition pruning**).
- It was **not used**, for two reasons:
  - Those queries were already answered by small MVs, which is a bigger gain than reading fewer partitions.
  - Partitioning does not help queries that read the whole table, such as Q1, Q9, Q18 and Q21, which were the heaviest.
- It would require rebuilding LINEITEM. It remains a good option if the MVs are not acceptable, for example because the data changes too often.

**4. Which part of the gain would a columnar store explain better?**

- The gain has two sources.
  - **(a) Pre-computation** (the MVs): about 4.8 s of the 5.9 s saved.
  - **(b) Reading less data per row**: the covering indexes M4 and M5, which let Oracle read 248 to 304 MB of narrow index entries instead of the 808 MB table rows (Q3, Q8, Q17, Q19, Q21).
- A **columnar store** (in Oracle, the In-Memory Column Store, which `v$option` lists as available, but with `inmemory_size = 0` and no memory to spare under the 2 GB limit) explains part (b) much better. It stores each column separately and compressed, so a scan reads only the columns the query uses. Then it filters and aggregates them very fast (vectorised processing).
  - It would speed up **every** full scan, including Q13, Q20 and Q21, which our design could not fix, **without designing anything per query** and without stale data.
- It would not fully replace part (a). Q1 on a columnar store still scans 6 million values per column, while the MV reads 3,815 rows. And joins like Q5, Q9 and Q18 still have to be computed at query time.
- A columnar store is therefore the general solution for "scan less data", while MVs remain the best solution for "known reports, computed once".

---

## 14. Limitations and threats to validity

- **The design is tailored to these 22 queries.** Each MV matches one known query shape. A new or changed report query would get little benefit. This works here because the quarterly report is fixed.
- **Laptop noise.** Docker Desktop on a laptop varies by ±10% to 20% per query. This was handled with clean-database series measured back to back, 5 runs per phase, and a confidence interval, but single-query differences under about 20% should not be over-interpreted.
- **Cold first run.** In every series, run 1 is slower. It was kept, as the rules require, and it is included in all the results above.
- **Only one HammerDB measurement.** `lab runh` gives per-query times from HammerDB and takes no AWR snapshots, so there is no second, independent AWR measurement for C10 as there is for the OLTP challenges.
- **Optimistic DML test.** The insert-cost test used an empty copy of LINEITEM (section 12.3).
- **No bitmap or partitioning tests.** They were discussed (section 13) but not measured.

---

## 15. How to reproduce

```
# on the host, in the kit folder
docker compose down && docker compose up -d --wait
docker compose exec lab bash

# in the lab container
lab arm c10
lab runh --label reference --runs 5
lab apply /work/mine/fix_c10.sql
lab runh --label fixed --runs 5
lab summary c10

# optional: plans during a run, and maintenance cost
( lab sql < /work/mine/catch_plans.sql > /dev/null 2>&1 ) & sleep 2; lab runh --label diag --runs 1; wait
python3 /work/mine/c10/split_plans.py c10_fixed
lab sql tpch < /work/mine/c10/maintenance_cost.sql
```

---

## 16. Files

| File | Content |
|---|---|
| `work/fix_c10.sql` | the physical design (M1 to M11), with comments explaining each structure |
| `work/catch_plans.sql`, `work/c10/split_plans.py` | capture of execution plans during a run |
| `work/c10/timeq.sh`, `work/c10/Q*.sql` | timing of single queries (autotrace) |
| `work/c10/maintenance_cost.sql` | sizes, MV refresh times, DML cost |
| `work/c10_progress.md` | working notes |
| `results/results_olap.csv`, `results/*_olap_run*.json/.log` | all runs (unedited) |
| `results/evidence/c10_reference/` | baseline plans, `@top_sql`, statistics, `sql_id_map.txt` |
| `results/evidence/c10_dev/` | plans during the design tests (round 1) |
| `results/evidence/c10_fixed/` | plans after the fix, `apply_fix_c10.txt` (plus earlier versions), `maintenance_cost.txt` (plus round 1) |

---

## 17. Use of AI tools

This challenge was done with substantial help from an AI assistant (Claude Code).

- The assistant explained the concepts, captured the execution plans, proposed and tested the physical structures, ran the measurements, and drafted this report.
- The student checked the work and interpreted the results.

In line with section 7 of the statement, the diagnosis and the design of the fix should be read as analysis done with AI assistance.
