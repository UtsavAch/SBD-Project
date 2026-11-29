-- c10_queries.sql
-- C10: lista os cursores do V$SQL agrupados por consulta e por plano.
--
-- Porque: o HammerDB usa valores literais diferentes em cada run, por isso a mesma
-- consulta (Qn) aparece com varios sql_id. Com literais diferentes o texto muda, mas a
-- FORCE_MATCHING_SIGNATURE e a mesma. Se o plano de uma consulta mudou entre runs,
-- aparecem duas linhas (PHV diferente).
--
-- Corre como SYSTEM, dentro do container:
--   echo '@/work/mine/c10_queries.sql' | lab sql > /work/results/evidence/c10_reference/queries_by_signature.txt

set lines 250 pages 200 trimspool on feedback on
col phv            for 9999999999
col ela_ms_exec    for 999990
col gets_exec      for 99999990
col reads_exec     for 99999990
col sql_text_start for a72

select plan_hash_value                                    phv,
       count(distinct sql_id)                             n_sql_id,
       min(sql_id)                                        one_sql_id,
       sum(executions)                                    execs,
       round(sum(elapsed_time) / sum(executions) / 1000)  ela_ms_exec,
       round(sum(buffer_gets)  / sum(executions))         gets_exec,
       round(sum(disk_reads)   / sum(executions))         reads_exec,
       substr(min(sql_text), 1, 72)                       sql_text_start
  from v$sql
 where parsing_schema_name not in ('SYS', 'SYSTEM')
   and executions > 0
 group by force_matching_signature, plan_hash_value
 order by sum(elapsed_time) / sum(executions) desc;
