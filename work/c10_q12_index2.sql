-- c10_q12_index2.sql · experiência 2 do C10 · índice que inclui TODAS as colunas da LINEITEM usadas pelo Q12
--
-- Colunas da LINEITEM no Q12: l_orderkey (join), l_shipmode, l_commitdate, l_receiptdate, l_shipdate (filtros).
-- O índice 1 não tinha l_orderkey. O índice 2 acrescenta-a no fim.
--
-- Corre como SYSTEM, dentro do container:
--   echo '@/work/mine/c10_q12_index2.sql' | lab sql > /work/results/evidence/c10_exp/q12_index2.txt
--
-- Se o drop do índice 1 der erro (porque a base foi reiniciada), ignore-o: o script continua.

set lines 220 pages 200 trimspool on timing on feedback on serveroutput off
alter session set current_schema = TPCH;
select to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') as momento from dual;

prompt ===== a remover o índice 1, para isolar o efeito do índice 2 =====
drop index tpch.lineitem_q12_i1;

prompt ===== a criar o índice 2 =====
create index tpch.lineitem_q12_i2 on tpch.lineitem (l_receiptdate, l_shipmode, l_shipdate, l_commitdate, l_orderkey);
select segment_name, round(bytes / 1024 / 1024, 1) as mb, blocks from dba_segments where owner = 'TPCH' and segment_name in ('LINEITEM', 'LINEITEM_Q12_I2');

prompt ===== Q12 com o índice 2: 5 execuções =====
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
prompt >>> plano da última execução
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));

prompt ===== Q12 com estatísticas de execução =====
select /*+ gather_plan_statistics */ l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
prompt >>> plano com linhas reais e blocos
select * from table(dbms_xplan.display_cursor(format => 'ALLSTATS LAST'));
select to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') as momento from dual;
