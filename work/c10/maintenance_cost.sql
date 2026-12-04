-- maintenance_cost.sql: measure the maintenance cost of the C10 structures.
-- Run as TPCH after fix_c10.sql:  lab sql tpch < /work/mine/c10/maintenance_cost.sql
-- 1) size of each structure  2) complete-refresh time of each MV
-- 3) DML cost of the 3 LINEITEM indexes: insert 60,000 rows (1% of LINEITEM) into a copy
--    of LINEITEM, first with only its PK, then with the 3 indexes of the fix. The copy is
--    dropped at the end; the real LINEITEM is not modified.
set timing on lines 200 pages 100 echo on
col segment_name for a28

prompt === 1. Size of the structures
select segment_name, segment_type, round(bytes/1024/1024,1) mb
from   user_segments
where  segment_name like 'MV_Q%' or segment_name like 'LINEITEM_%_IDX' or segment_name = 'LINEITEM'
order  by segment_type, segment_name;

prompt === 2. Complete refresh time of each MV
exec dbms_mview.refresh('MV_Q1_LINEITEM_AGG',   'C')
exec dbms_mview.refresh('MV_Q18_ORDER_QTY',     'C')
exec dbms_mview.refresh('MV_Q5_NATION_REVENUE', 'C')
select mview_name, staleness, last_refresh_type, round(last_refresh_end_time - last_refresh_date, 6)*86400 as refresh_s
from user_mviews;

prompt === 3. DML cost of the LINEITEM indexes (60,000-row insert into a copy)
create table lineitem_dml_test as select * from lineitem where 1 = 0;
alter table lineitem_dml_test add constraint lineitem_dml_test_pk primary key (l_linenumber, l_orderkey);
create table lineitem_dml_src as select * from lineitem where rownum <= 60000;

prompt --- 3a. copy with PK only
insert into lineitem_dml_test select * from lineitem_dml_src;
commit;
truncate table lineitem_dml_test;

create index ldt_sk_ok_dates on lineitem_dml_test(l_suppkey, l_orderkey, l_commitdate, l_receiptdate);
create index ldt_ok_sk_dates on lineitem_dml_test(l_orderkey, l_suppkey, l_commitdate, l_receiptdate);
create index ldt_pk_sk_ship  on lineitem_dml_test(l_partkey, l_suppkey, l_shipdate, l_orderkey, l_quantity, l_extendedprice, l_discount);

prompt --- 3b. copy with PK + the 3 indexes of the fix
insert into lineitem_dml_test select * from lineitem_dml_src;
commit;

drop table lineitem_dml_test purge;
drop table lineitem_dml_src purge;
