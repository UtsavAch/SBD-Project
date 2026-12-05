-- c10_q1_mv.sql · experiência 3 do C10 · hipótese do Q1: vista materializada com query rewrite (versão 2)
--
-- Ideia: o Q1 agrega ~98 % da LINEITEM. Uma vista materializada guarda a agregação já feita.
-- O filtro de data do Q1 muda entre runs (107 dias no plano da baseline, 81 dias numa run fixed),
-- por isso a vista agrupa também por l_shipdate: assim responde a qualquer data, e as médias
-- calculam-se a partir das somas e das contagens.
--
-- Versão 2: a versão 1 falhou com ORA-01031 porque o SYSTEM não conseguiu criar a vista no esquema TPCH.
-- Agora o script dá os privilégios ao TPCH e cria e atualiza a vista como o próprio TPCH
-- (o resto continua como SYSTEM, que é quem pode ver os planos).
--
-- Corre como SYSTEM, dentro do container, na base onde o fix_c10.sql já foi aplicado:
--   echo '@/work/mine/c10_q1_mv.sql' | lab sql > /work/results/evidence/c10_exp/q1_mv_v2.txt
-- Para repetir a experiência na mesma base: drop materialized view tpch.mv_q1; (como SYSTEM)

set lines 220 pages 200 trimspool on timing on feedback on serveroutput off
col filtro_q1 for a40
col staleness for a12
col mview_name for a10
alter session set current_schema = TPCH;
select to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') as momento from dual;

prompt ===== 1. filtros de data do Q1 nas runs anteriores (V$SQL) =====
select regexp_substr(sql_text, 'interval ''[0-9]+'' day') as filtro_q1, count(*) as cursores from v$sql where sql_text like 'select l_returnflag, l_linestatus%' and parsing_schema_name = 'TPCH' group by regexp_substr(sql_text, 'interval ''[0-9]+'' day') order by 1;

prompt ===== 2. ANTES da vista: Q1, 3 execuções =====
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
prompt >>> plano da última execução (ANTES)
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));

prompt ===== 3. privilégios e criação da vista, como TPCH =====
grant create materialized view, create table, query rewrite to tpch;
connect tpch/tpch@oracle:1521/FREEPDB1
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
select count(*) as linhas_na_vista from mv_q1;
select segment_name, round(bytes / 1024 / 1024, 2) as mb, blocks from user_segments where segment_name = 'MV_Q1';
select mview_name, staleness, rewrite_enabled, to_char(last_refresh_date, 'HH24:MI:SS') as ultimo_refresh from user_mviews;

connect system/SbdLab2026@oracle:1521/FREEPDB1
alter session set current_schema = TPCH;

prompt ===== 4. DEPOIS da vista: Q1, 3 execuções =====
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
prompt >>> plano da última execução (DEPOIS)
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));

prompt ===== 5. outras datas do filtro: 60 e 120 dias, uma execução e plano de cada =====
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '60' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));
select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '120' day (3) group by l_returnflag, l_linestatus order by l_returnflag, l_linestatus;
select * from table(dbms_xplan.display_cursor(format => 'TYPICAL'));

prompt ===== 6. correção: resultado com a vista menos resultado sem a vista (0 linhas = igual) =====
select count(*) as so_com_vista from ((select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus) minus (select /*+ no_rewrite */ l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus));
select count(*) as so_sem_vista from ((select /*+ no_rewrite */ l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus) minus (select l_returnflag, l_linestatus, sum(l_quantity) as sum_qty, sum(l_extendedprice) as sum_base_price, sum(l_extendedprice * (1 - l_discount)) as sum_disc_price, sum(l_extendedprice * (1 - l_discount) * (1 + l_tax)) as sum_charge, avg(l_quantity) as avg_qty, avg(l_extendedprice) as avg_price, avg(l_discount) as avg_disc, count(*) as count_order from lineitem where l_shipdate <= date '1998-12-01' - interval '107' day (3) group by l_returnflag, l_linestatus));

prompt ===== 7. custo de manutenção: refresh completo da vista, como TPCH =====
connect tpch/tpch@oracle:1521/FREEPDB1
execute dbms_mview.refresh(list => 'MV_Q1', method => 'C', atomic_refresh => false);
select mview_name, staleness, to_char(last_refresh_date, 'HH24:MI:SS') as ultimo_refresh from user_mviews;
select to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') as momento from dual;
