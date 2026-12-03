-- c10_q12_index1.sql · experiência 1 do C10 · hipótese do Q12 (índice composto na LINEITEM)
--
-- Correr como SYSTEM, dentro do docker (as tabelas são as do esquema TPCH):
--   mkdir -p /work/results/evidence/c10_exp
--   echo '@/work/mine/c10_q12_index1.sql' | lab sql > /work/results/evidence/c10_exp/q12_index1.txt
--
-- O que faz: (1) Q12 três vezes ANTES do índice, com o plano; (2) cria o índice e mede
-- tempo e tamanho; (3) Q12 três vezes DEPOIS, com o plano.
-- Para repetir a experiência: docker compose down / up, lab arm c10 (ou: drop index tpch.lineitem_q12_i1;)

set lines 220 pages 200 trimspool on timing on feedback on serveroutput off
alter session set current_schema = TPCH;
select to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') as momento from dual;

prompt ===== ANTES do índice: Q12, 3 execuções =====
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
prompt ----- plano da última execução (ANTES) -----
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));

prompt ===== A criar o índice =====
create index tpch.lineitem_q12_i1 on tpch.lineitem (l_receiptdate, l_shipmode, l_shipdate, l_commitdate);
select segment_name, round(bytes / 1024 / 1024, 1) as mb, blocks from dba_segments where owner = 'TPCH' and segment_name in ('LINEITEM', 'LINEITEM_Q12_I1');

prompt ===== DEPOIS do índice: Q12, 3 execuções =====
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
select l_shipmode, sum(case when o_orderpriority = '1-URGENT' or o_orderpriority = '2-HIGH' then 1 else 0 end) as high_line_count, sum(case when o_orderpriority <> '1-URGENT' and o_orderpriority <> '2-HIGH' then 1 else 0 end) as low_line_count from orders, lineitem where o_orderkey = l_orderkey and l_shipmode in ('SHIP', 'TRUCK') and l_commitdate < l_receiptdate and l_shipdate < l_commitdate and l_receiptdate >= date '1996-01-01' and l_receiptdate < date '1996-01-01' + interval '1' year group by l_shipmode order by l_shipmode;
prompt ----- plano da última execução (DEPOIS) -----
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));
select to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') as momento from dual;
