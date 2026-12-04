-- fix_c10.sql: physical design for the C10 power test (TPROC-H, SF1, schema TPCH)
--
-- Applied with:  lab apply /work/mine/fix_c10.sql   (runs as SYSTEM, stops at the first error)
-- Rules: no query is rewritten; only physical structures and statistics are added.
-- The queries reach the materialized views through QUERY REWRITE (query_rewrite_enabled = TRUE,
-- query_rewrite_integrity = ENFORCED, both defaults), so a stale MV is simply not used.
--
-- Evidence that drove each measure: results/evidence/c10_reference/plan_Q*.txt
-- Measures tested and REJECTED (not in this script):
--   * ROW STORE COMPRESS BASIC on LINEITEM: -34% blocks, but no gain in the power test (CPU-bound).
--   * Parallel query: not available in Oracle Free (v$option 'Parallel execution' = FALSE).
--   * Plain index on LINEITEM(l_orderkey): superseded by LINEITEM_OK_SK_DATES_IDX (same leading column).

-- lab apply connects as SYSTEM; an MV in another schema needs privileges granted directly
-- (SYSTEM only has them through the DBA role -> ORA-01031), so work as the owner, TPCH.
connect tpch/tpch@&CONN

set timing on echo on

---------------------------------------------------------------------------------------------
-- M1  Q1 (pricing summary).  Plan: full scan of LINEITEM (~6M rows), filter keeps ~95%,
--     result is 4 rows.  An index cannot help (95% of the rows qualify).
--     MV grouped by l_shipdate: the random date of each run becomes a filter on the MV and
--     Oracle rolls the ~3.8K rows up to the 4 groups. COUNT(col) lets AVG(col) be rewritten.
---------------------------------------------------------------------------------------------
create materialized view tpch.mv_q1_lineitem_agg
  build immediate
  refresh complete on demand
  enable query rewrite
as
select l_shipdate, l_returnflag, l_linestatus,
       sum(l_quantity)                                        as sum_qty,
       sum(l_extendedprice)                                   as sum_base_price,
       sum(l_extendedprice * (1 - l_discount))                as sum_disc_price,
       sum(l_extendedprice * (1 - l_discount) * (1 + l_tax))  as sum_charge,
       sum(l_discount)                                        as sum_disc,
       count(l_quantity)                                      as cnt_qty,
       count(l_extendedprice)                                 as cnt_price,
       count(l_discount)                                      as cnt_disc,
       count(*)                                               as count_order
from   tpch.lineitem
group  by l_shipdate, l_returnflag, l_linestatus;

---------------------------------------------------------------------------------------------
-- M2  Q18 (large-volume customers).  Plan: LINEITEM read twice in full: once for the
--     subquery "group by l_orderkey having sum(l_quantity) > N" (6M rows -> ~1.5M groups),
--     once to join the qualifying orders.  MV = sum(l_quantity) per order (1.5M rows, ~4%
--     of LINEITEM); index on (sum_qty, l_orderkey) so the HAVING filter is a range scan and
--     the rewritten plan is also the cheapest one for the optimizer (without it the optimizer
--     preferred a plan without the MV as soon as other LINEITEM indexes existed).
---------------------------------------------------------------------------------------------
create materialized view tpch.mv_q18_order_qty
  build immediate
  refresh complete on demand
  enable query rewrite
as
select l_orderkey, sum(l_quantity) as sum_qty, count(*) as cnt
from   tpch.lineitem
group  by l_orderkey;

create index tpch.mv_q18_sumqty_idx on tpch.mv_q18_order_qty(sum_qty, l_orderkey);

---------------------------------------------------------------------------------------------
-- M3  Q5 (local supplier volume).  Plan: 6-table join with full scans of LINEITEM and
--     ORDERS, grouped into 25 nations.  The random parameters are a region and a 1-year
--     window of o_orderdate, so the MV keeps o_orderdate, n_name and r_name (~58K rows).
--     The join predicates are exactly the query's, so Oracle can rewrite to the MV.
---------------------------------------------------------------------------------------------
create materialized view tpch.mv_q5_nation_revenue
  build immediate
  refresh complete on demand
  enable query rewrite
as
select o_orderdate, n_name, r_name,
       sum(l_extendedprice * (1 - l_discount))   as revenue,
       count(l_extendedprice * (1 - l_discount)) as cnt_rev,
       count(*)                                  as cnt
from   tpch.customer, tpch.orders, tpch.lineitem, tpch.supplier, tpch.nation, tpch.region
where  c_custkey = o_custkey and l_orderkey = o_orderkey and l_suppkey = s_suppkey
and    c_nationkey = s_nationkey and s_nationkey = n_nationkey and n_regionkey = r_regionkey
group  by o_orderdate, n_name, r_name;

---------------------------------------------------------------------------------------------
-- M4  Q21 (suppliers who kept orders waiting).  Plan: MERGE JOIN CARTESIAN of NATION with
--     3M LINEITEM rows, then a second full scan of LINEITEM for the EXISTS/NOT EXISTS.
--     The LINEITEM PK is (l_linenumber, l_orderkey): no index starts with l_orderkey.
--     (a) (l_suppkey, l_orderkey, dates): start from the ~400 suppliers of the nation and
--         read only their line items with an index range scan (no table access).
--     (b) (l_orderkey, l_suppkey, dates): covers the EXISTS/NOT EXISTS on the same order;
--         read as a fast full scan of a 248 MB index instead of the 800 MB table.
---------------------------------------------------------------------------------------------
create index tpch.lineitem_sk_ok_dates_idx
  on tpch.lineitem(l_suppkey, l_orderkey, l_commitdate, l_receiptdate);

create index tpch.lineitem_ok_sk_dates_idx
  on tpch.lineitem(l_orderkey, l_suppkey, l_commitdate, l_receiptdate);

---------------------------------------------------------------------------------------------
-- M5  Q9 (product type profit).  Plan: full scan of LINEITEM joined to PART filtered with
--     p_name like '%color%' (leading wildcard: no index on PART can help).
--     Covering index on the LINEITEM columns the query needs, starting with (l_partkey,
--     l_suppkey) = the join key to PARTSUPP and PART.  l_shipdate is included so that Q20
--     (same join key + l_shipdate filter) is answered from the index alone: without it,
--     Q20 did one LINEITEM table access per row and became slower than the baseline.
--     Side benefit seen in the power test: Q17, Q19, Q8 (joins on l_partkey).
---------------------------------------------------------------------------------------------
create index tpch.lineitem_pk_sk_ship_idx
  on tpch.lineitem(l_partkey, l_suppkey, l_shipdate, l_orderkey, l_quantity, l_extendedprice, l_discount);

---------------------------------------------------------------------------------------------
-- Statistics on the new structures (the optimizer chooses rewrite and indexes by cost)
---------------------------------------------------------------------------------------------
-- MV_Q18: explicit HISTOGRAM on sum_qty.  Order totals are bell-shaped, so without a histogram
-- the optimizer assumes a uniform spread and estimates ~86K orders with sum_qty > 31x (real:
-- a few dozen).  With that estimate the rewritten plan cost 12,422 against 10,547 for the
-- plan without the MV, so Oracle did NOT rewrite and Q18 took ~1.95 s (first "fixed" series).
-- SIZE AUTO alone does not create it on a fresh database: no query has used the column yet.
begin
  dbms_stats.gather_table_stats('TPCH', 'MV_Q1_LINEITEM_AGG',   cascade => true);
  dbms_stats.gather_table_stats('TPCH', 'MV_Q18_ORDER_QTY',     cascade => true,
        method_opt => 'FOR ALL COLUMNS SIZE AUTO FOR COLUMNS SUM_QTY SIZE 254');
  dbms_stats.gather_table_stats('TPCH', 'MV_Q5_NATION_REVENUE', cascade => true);
end;
/

-- Check: every MV must be FRESH and VALID, or ENFORCED rewrite will not use it
select mview_name, staleness, compile_state, rewrite_enabled from dba_mviews where owner = 'TPCH';
select segment_name, segment_type, round(bytes/1024/1024,1) mb
from   dba_segments
where  owner = 'TPCH' and (segment_name like 'MV_Q%' or segment_name like 'LINEITEM_%_IDX')
order  by segment_name;
