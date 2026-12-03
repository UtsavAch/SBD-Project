-- c10_q12_plans.sql · estatísticas e planos dos cursores do Q12 que estão no V$SQL
--
-- Correr como SYSTEM, logo a seguir à experiência 1. A base tem de continuar a correr:
-- o V$SQL perde-se num reinício.
--   echo '@/work/mine/c10_q12_plans.sql' | lab sql > /work/results/evidence/c10_exp/q12_index1_plans.txt

set lines 220 pages 200 trimspool on feedback on verify off timing off
col child        for 99
col phv          for 9999999999
col ela_ms_exec  for 999990
col gets_exec    for 99999990
col reads_exec   for 99999990
col qid new_value qid noprint

prompt ===== cursores do Q12 (um por plano) =====
select sql_id,
       child_number                                         as child,
       plan_hash_value                                      as phv,
       executions                                           as execs,
       round(elapsed_time / 1000 / nullif(executions, 0))   as ela_ms_exec,
       round(buffer_gets  / nullif(executions, 0))          as gets_exec,
       round(disk_reads   / nullif(executions, 0))          as reads_exec,
       invalidations,
       to_char(last_active_time, 'HH24:MI:SS')              as last_active
  from v$sql
 where sql_text like 'select l_shipmode, sum(case when o_orderpriority%'
 order by sql_id, child_number;

select sql_id as qid from v$sql
 where sql_text like 'select l_shipmode, sum(case when o_orderpriority%' and rownum = 1;

prompt ===== planos de todos os cursores deste sql_id =====
select * from table(dbms_xplan.display_cursor('&qid', null, 'TYPICAL'));
