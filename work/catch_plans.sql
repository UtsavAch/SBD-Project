-- catch_plans.sql: capture the execution plans of ALL C10 (TPCH) queries DURING a runh.
-- Why: HammerDB changes the query literals every run (a new sql_id each time) and the
-- cursors leave the shared pool soon after, so "@plan <sql_id>" afterwards fails.
-- This polls V$SQL from inside one session and prints each new TPCH plan as it appears.
--
-- Usage, inside the lab container:
--   ( lab sql < /work/mine/catch_plans.sql > /dev/null 2>&1 ) & sleep 2; lab runh --label diag --runs 1; wait
--   python3 /work/mine/c10/split_plans.py <tag>      # -> results/evidence/<tag>/plan_Qnn_<sql_id>.txt
-- Raw output: /work/results/evidence/c10_catch.txt
set serveroutput on size unlimited lines 250 pages 0 trimspool on feedback off
spool /work/results/evidence/c10_catch.txt
declare
  type t is table of number index by varchar2(30);
  seen t;
  t0 date := sysdate;
  idle number := 0;
begin
  while (sysdate - t0)*86400 < 300 and idle < 200 loop      -- stop 10 s after the last new query
    idle := idle + 1;
    for c in (select sql_id, child_number ch from v$sql
              where parsing_schema_name = 'TPCH' and command_type = 3
                and sql_text not like '%PRODUCT_COMPONENT_VERSION%' and sql_text not like 'SELECT count(*) FROM SUPPLIER%') loop
      if not seen.exists(c.sql_id||'/'||c.ch) then
        seen(c.sql_id||'/'||c.ch) := 1; idle := 0;
        dbms_output.put_line('#### BEGIN '||c.sql_id||' captured '||
                             to_char(sys_extract_utc(systimestamp),'YYYY-MM-DD HH24:MI:SS')||' UTC');
        for r in (select plan_table_output l
                  from table(dbms_xplan.display_cursor(c.sql_id, c.ch, 'TYPICAL +OUTLINE +NOTE'))) loop
          dbms_output.put_line(r.l);
        end loop;
        dbms_output.put_line('#### END');
      end if;
    end loop;
    dbms_session.sleep(0.05);
  end loop;
end;
/
spool off
exit
