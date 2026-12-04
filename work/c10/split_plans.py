"""Split the output of catch_plans.sql into one file per TPC-H query.

Usage (inside the lab container): python3 /work/mine/c10/split_plans.py <tag>
Reads /work/results/evidence/c10_catch.txt, writes /work/results/evidence/<tag>/plan_Qnn_<sql_id>.txt
and prints Qnn, sql_id and plan hash value. The query number is found from text fragments
that are unique to each TPC-H query (the literals change every run, these do not).
"""
import os
import re
import sys

MARKERS = [  # (query, fragment of its text), checked in this order
    ("Q1", "sum(l_quantity) as sum_qty"), ("Q2", "s_acctbal, s_name, n_name, p_partkey"),
    ("Q3", "select l_orderkey, sum(l_extendedprice"), ("Q4", "o_orderpriority, count(*) as order_count"),
    ("Q5", "select n_name, sum(l_extendedprice"), ("Q6", "sum(l_extendedprice * l_discount) as revenue"),
    ("Q7", "supp_nation, cust_nation, l_year"), ("Q8", "as mkt_share"), ("Q9", "as sum_profit"),
    ("Q10", "select c_custkey, c_name, sum(l_extendedprice"), ("Q11", "sum(ps_supplycost * ps_availqty) as value"),
    ("Q12", "select l_shipmode"), ("Q13", "c_count, count(*) as custdist"), ("Q14", "as promo_revenue"),
    ("Q15", "total_revenue"), ("Q16", "as supplier_cnt"), ("Q17", "as avg_yearly"),
    ("Q18", "select c_name, c_custkey, o_orderkey"), ("Q19", "from lineitem, part where ( p_partkey"),
    ("Q20", "select s_name, s_address from supplier"), ("Q21", "as numwait"), ("Q22", "as numcust"),
]

tag = sys.argv[1]
src = "/work/results/evidence/c10_catch.txt"
out = f"/work/results/evidence/{tag}"
os.makedirs(out, exist_ok=True)
text = open(src).read()
for m in re.finditer(r"#### BEGIN (\S+) captured (.+?)\n(.*?)#### END", text, re.S):
    sql_id, ts, body = m.groups()
    flat = " ".join(body.split())
    q = next((q for q, frag in MARKERS if frag in flat), None)
    if q is None:
        continue
    phv = re.search(r"Plan hash value: (\d+)", body)
    with open(f"{out}/plan_{q}_{sql_id}.txt", "w") as f:
        f.write(f"# tag:     {tag}\n# query:   {q}\n# time:    {ts}\n"
                f"# command: dbms_xplan.display_cursor('{sql_id}', ..., 'TYPICAL +OUTLINE +NOTE'), "
                f"captured during a lab runh\n\n{body}")
    print(q, sql_id, phv.group(1) if phv else "?")
