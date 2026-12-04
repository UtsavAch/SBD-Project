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
-- Round 2 (towards 50%).  After M1-M5 the power test was 6.69 s (-32%).  Remaining time was in
-- queries that scan LINEITEM to return a tiny result, each with a random date window.
-- Same idea as M1: aggregate MV grouped by the column of the random filter, so the window
-- becomes a filter on the MV.  Every SUM expression is written exactly as in the query, so
-- that Oracle can match it (query rewrite matches expressions, it does not re-derive them).
---------------------------------------------------------------------------------------------

-- M6  Q6 (forecasting revenue change): random year, discount band and quantity limit.
--     All three filter columns are kept as grouping columns (~1.5M rows vs 6M, 46 MB).
create materialized view tpch.mv_q6_discount
  build immediate refresh complete on demand enable query rewrite
as
select l_shipdate, l_discount, l_quantity,
       sum(l_extendedprice * l_discount)   as revenue,
       count(l_extendedprice * l_discount) as cnt_rev,
       count(*)                            as cnt
from   tpch.lineitem
group  by l_shipdate, l_discount, l_quantity;

-- M7  Q7 (volume shipping): random pair of nations; the query groups by extract(year from
--     l_shipdate), which Oracle derives from the l_shipdate grouping column of the MV.
create materialized view tpch.mv_q7_nation_pairs
  build immediate refresh complete on demand enable query rewrite
as
select n1.n_name as supp_nation, n2.n_name as cust_nation, l_shipdate,
       sum(l_extendedprice * (1 - l_discount))   as volume,
       count(l_extendedprice * (1 - l_discount)) as cnt_vol,
       count(*)                                  as cnt
from   tpch.supplier, tpch.lineitem, tpch.orders, tpch.customer, tpch.nation n1, tpch.nation n2
where  s_suppkey = l_suppkey and o_orderkey = l_orderkey and c_custkey = o_custkey
and    s_nationkey = n1.n_nationkey and c_nationkey = n2.n_nationkey
group  by n1.n_name, n2.n_name, l_shipdate;

-- M8  Q9 (product type profit): p_name like '%color%' cannot be precomputed, so PART is NOT in
--     the MV: the MV keeps l_partkey and Oracle joins PART to it (query delta join) to apply the
--     filter.  The other 4 joins and the profit expression are precomputed (1.6M rows, 96 MB).
create materialized view tpch.mv_q9_part_profit
  build immediate refresh complete on demand enable query rewrite
as
select l_partkey, n_name, extract(year from o_orderdate) as o_year,
       sum(l_extendedprice * (1 - l_discount) - ps_supplycost * l_quantity)   as amount,
       count(l_extendedprice * (1 - l_discount) - ps_supplycost * l_quantity) as cnt_amt,
       count(*)                                                                as cnt
from   tpch.supplier, tpch.lineitem, tpch.partsupp, tpch.orders, tpch.nation
where  s_suppkey = l_suppkey and ps_suppkey = l_suppkey and ps_partkey = l_partkey
and    o_orderkey = l_orderkey and s_nationkey = n_nationkey
group  by l_partkey, n_name, extract(year from o_orderdate);

-- M9  Q10 (returned item reporting): random quarter of o_orderdate, l_returnflag = 'R'.
--     Narrow MV per (customer, order date, flag); CUSTOMER and NATION (wide text columns) are
--     joined to it by Oracle, not stored in it (80 MB instead of several hundred).
create materialized view tpch.mv_q10_cust_returns
  build immediate refresh complete on demand enable query rewrite
as
select o_custkey, o_orderdate, l_returnflag,
       sum(l_extendedprice * (1 - l_discount))   as revenue,
       count(l_extendedprice * (1 - l_discount)) as cnt_rev,
       count(*)                                  as cnt
from   tpch.orders, tpch.lineitem
where  l_orderkey = o_orderkey
group  by o_custkey, o_orderdate, l_returnflag;

-- M10 Q12 (shipping modes): the two fixed column-to-column predicates are inside the MV
--     (they are identical in every run); random ship modes and receipt year are grouping
--     columns (~18K rows, 0.7 MB).
create materialized view tpch.mv_q12_shipmode
  build immediate refresh complete on demand enable query rewrite
as
select l_shipmode, l_receiptdate,
       sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end)   as high_line_count,
       sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count,
       count(*)                                                                                     as cnt
from   tpch.orders, tpch.lineitem
where  o_orderkey = l_orderkey and l_commitdate < l_receiptdate and l_shipdate < l_commitdate
group  by l_shipmode, l_receiptdate;

-- M11 Q14 (promotion effect): random month of l_shipdate; one row per ship date (~2.5K rows).
create materialized view tpch.mv_q14_promo
  build immediate refresh complete on demand enable query rewrite
as
select l_shipdate,
       sum(case when p_type like 'PROMO%' then l_extendedprice * (1 - l_discount) else 0 end)   as promo_rev,
       sum(l_extendedprice * (1 - l_discount))                                                  as rev,
       count(case when p_type like 'PROMO%' then l_extendedprice * (1 - l_discount) else 0 end) as cnt_promo,
       count(l_extendedprice * (1 - l_discount))                                                as cnt_rev,
       count(*)                                                                                 as cnt
from   tpch.lineitem, tpch.part
where  l_partkey = p_partkey
group  by l_shipdate;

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
  dbms_stats.gather_table_stats('TPCH', 'MV_Q6_DISCOUNT',       cascade => true);
  dbms_stats.gather_table_stats('TPCH', 'MV_Q7_NATION_PAIRS',   cascade => true);
  dbms_stats.gather_table_stats('TPCH', 'MV_Q9_PART_PROFIT',    cascade => true);
  dbms_stats.gather_table_stats('TPCH', 'MV_Q10_CUST_RETURNS',  cascade => true);
  dbms_stats.gather_table_stats('TPCH', 'MV_Q12_SHIPMODE',      cascade => true);
  dbms_stats.gather_table_stats('TPCH', 'MV_Q14_PROMO',         cascade => true);
end;
/

-- Check: every MV must be FRESH and VALID, or ENFORCED rewrite will not use it
select mview_name, staleness, compile_state, rewrite_enabled from dba_mviews where owner = 'TPCH';
select segment_name, segment_type, round(bytes/1024/1024,1) mb
from   dba_segments
where  owner = 'TPCH' and (segment_name like 'MV_Q%' or segment_name like 'LINEITEM_%_IDX')
order  by segment_name;
