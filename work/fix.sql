-- O vosso script de correção. Aplicar com:  lab apply /work/mine/fix.sql
-- Por omissão corre como SYSTEM. Podem mudar de utilizador dentro do script:
--   connect tpcc/tpcc@&CONN
--   connect system/"&SYSPW"@&CONN
-- Tem de correr sem erros numa base de dados acabada de ativar (lab arm cNN).
--
-- C01 · INC-2207 · fix
-- Root cause (see work/diagnosis_log.md, D1–D4): lab arm c01 dropped CUSTOMER_I2
-- and made ORDERS_I2 INVISIBLE. This restores both indexes exactly as they are on
-- a fresh database (results/evidence/c01_fresh/indexes_customer_orders.txt):
--   CUSTOMER_I2 = UNIQUE (C_LAST, C_W_ID, C_D_ID, C_FIRST, C_ID), tablespace USERS, VISIBLE
--   ORDERS_I2   = UNIQUE (O_W_ID, O_D_ID, O_C_ID, O_ID),          tablespace USERS, VISIBLE

-- Stop at the first error, so a failed step is never hidden.
whenever sqlerror exit failure

set serveroutput on

-- 1. Recreate CUSTOMER_I2 (only if it is missing, so the script can run twice).
declare
  n number;
begin
  select count(*) into n from dba_indexes
   where owner = 'TPCC' and index_name = 'CUSTOMER_I2';
  if n = 0 then
    execute immediate 'create unique index TPCC.CUSTOMER_I2
                         on TPCC.CUSTOMER (C_LAST, C_W_ID, C_D_ID, C_FIRST, C_ID)
                         tablespace USERS';
    dbms_output.put_line('CUSTOMER_I2 created');
  else
    dbms_output.put_line('CUSTOMER_I2 already exists, left as is');
  end if;
end;
/

-- 2. Make ORDERS_I2 visible to the optimizer again (harmless if it already is).
alter index TPCC.ORDERS_I2 visible;

-- 3. Index statistics for the new index. TPCC table statistics are LOCKED
--    (stats_tpcc.txt), and with locked table stats CREATE INDEX may not gather
--    index stats. force => true gathers them for this index only; the table
--    statistics stay as they are.
begin
  dbms_stats.gather_index_stats(ownname => 'TPCC', indname => 'CUSTOMER_I2', force => true);
end;
/

-- 4. Show the result, so the apply output itself is evidence.
set lines 200 pages 100
col table_name for a10
col index_name for a12
col column_name for a12
select i.table_name, i.index_name, i.uniqueness, i.visibility, i.status, i.tablespace_name
  from dba_indexes i
 where i.owner = 'TPCC' and i.table_name in ('CUSTOMER','ORDERS')
 order by i.table_name, i.index_name;

select table_name, index_name, column_name, column_position
  from dba_ind_columns
 where table_owner = 'TPCC' and index_name in ('CUSTOMER_I2','ORDERS_I2')
 order by index_name, column_position;
