-- fix_c10.sql · C10 · versão 2 (Q12: índice; Q1: vista materializada com query rewrite)
--
-- Estrutura 1 (Q12): índice B-tree na LINEITEM com as 5 colunas que o Q12 usa
--   (4 dos filtros mais l_orderkey, da junção).
--   Evidência: results/evidence/c10_exp/q12_index1.txt, q12_index1_plans.txt, q12_index2.txt
--   índice sem l_orderkey: o otimizador manteve o TABLE ACCESS FULL (PHV 3706227421)
--   índice com l_orderkey: INDEX RANGE SCAN, custo estimado 36 817 -> 15 113 (PHV 508287479)
--
-- Estrutura 2 (Q1): vista materializada agrupada por l_returnflag, l_linestatus e l_shipdate,
--   com somas e contagens, para responder a qualquer data do filtro e calcular as médias.
--   Evidência: results/evidence/c10_exp/q1_mv_v2.txt
--   MAT_VIEW REWRITE ACCESS FULL, custo estimado 28 108 -> 14, resultado igual ao da query sem a vista.
--   Pré-requisito: o TPCH precisa dos privilégios create materialized view, create table e query rewrite.
--
-- Aplicar numa base nova, logo depois de lab arm c10 (começa como SYSTEM):
--   lab apply /work/mine/fix_c10.sql

whenever sqlerror exit failure
set timing on
set lines 200 pages 100

prompt ===== Q12: índice que cobre as colunas da LINEITEM usadas pela query =====
create index TPCH.LINEITEM_Q12_I2 on TPCH.LINEITEM (L_RECEIPTDATE, L_SHIPMODE, L_SHIPDATE, L_COMMITDATE, L_ORDERKEY);

prompt ===== Q12: estado e tamanho do índice =====
select index_name, status, visibility from dba_indexes where owner = 'TPCH' and index_name = 'LINEITEM_Q12_I2';
select segment_name, round(bytes / 1024 / 1024, 1) as mb, blocks from dba_segments where owner = 'TPCH' and segment_name = 'LINEITEM_Q12_I2';

prompt ===== Q1: privilégios para o TPCH criar a vista e usar o query rewrite =====
grant create materialized view, create table, query rewrite to tpch;

connect tpch/tpch@oracle:1521/FREEPDB1

prompt ===== Q1: vista materializada com query rewrite =====
create materialized view mv_q1
  build immediate
  refresh complete on demand
  enable query rewrite
as
select l_returnflag, l_linestatus, l_shipdate,
       sum(l_quantity) as sum_qty,
       sum(l_extendedprice) as sum_base_price,
       sum(l_extendedprice * (1 - l_discount)) as sum_disc_price,
       sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge,
       sum(l_discount) as sum_disc,
       count(l_quantity) as cnt_qty,
       count(l_extendedprice) as cnt_price,
       count(l_discount) as cnt_disc,
       count(*) as count_order
  from lineitem
 group by l_returnflag, l_linestatus, l_shipdate;

execute dbms_stats.gather_table_stats(user, 'MV_Q1');

prompt ===== Q1: estado e tamanho da vista =====
select mview_name, staleness, rewrite_enabled from user_mviews;
select count(*) as linhas_na_vista from mv_q1;
select segment_name, round(bytes / 1024 / 1024, 2) as mb, blocks from user_segments where segment_name = 'MV_Q1';
