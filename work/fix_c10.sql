-- fix_c10.sql · C10 · versão 1 (só a estrutura do Q12)
--
-- Estrutura: índice B-tree na LINEITEM com todas as colunas que o Q12 usa:
-- as 4 dos filtros (l_receiptdate, l_shipmode, l_shipdate, l_commitdate) mais l_orderkey, da junção.
-- Evidência: results/evidence/c10_exp/q12_index1.txt, q12_index1_plans.txt e q12_index2.txt
--   índice sem l_orderkey: o otimizador manteve o TABLE ACCESS FULL (PHV 3706227421)
--   índice com l_orderkey: INDEX RANGE SCAN, custo estimado 36 817 -> 15 113 (PHV 508287479)
--
-- Aplicar numa base nova, logo depois de lab arm c10 (corre como SYSTEM):
--   lab apply /work/mine/fix_c10.sql

whenever sqlerror exit failure
set timing on
set lines 200 pages 100

prompt ===== Q12: índice que cobre as colunas da LINEITEM usadas pela query =====
create index TPCH.LINEITEM_Q12_I2 on TPCH.LINEITEM (L_RECEIPTDATE, L_SHIPMODE, L_SHIPDATE, L_COMMITDATE, L_ORDERKEY);

prompt ===== resultado: estado e tamanho do índice =====
select index_name, status, visibility from dba_indexes where owner = 'TPCH' and index_name = 'LINEITEM_Q12_I2';
select segment_name, round(bytes / 1024 / 1024, 1) as mb, blocks from dba_segments where owner = 'TPCH' and segment_name = 'LINEITEM_Q12_I2';
