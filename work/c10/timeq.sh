#!/usr/bin/env bash
# timeq.sh: time C10 queries directly (outside HammerDB) for quick before/after tests.
# Run inside the lab container:  bash /work/mine/c10/timeq.sh Q1 Q18 ...
# Prints, per query, 3 elapsed times and the consistent gets of the last run, plus the plan.
cd /work/mine/c10
for q in "$@"; do
  {
    echo "set timing on autotrace traceonly explain statistics lines 200 pages 200"
    for i in 1 2 3; do cat "$q.sql" | sed 's/$/;/'; done
  } | lab sql tpch 2>&1 > "/tmp/$q.out"
  t=$(grep -o "Elapsed: [0-9:.]*" "/tmp/$q.out" | awk '{print $2}' | tr '\n' ' ')
  g=$(grep "consistent gets" "/tmp/$q.out" | tail -1 | awk '{print $1}')
  ops=$(grep -E "^\|\*? *[0-9]+ \|" "/tmp/$q.out" | head -40 | grep -o -E "(MAT_VIEW REWRITE ACCESS [A-Z]+|TABLE ACCESS [A-Z]+|INDEX [A-Z ]+SCAN|BITMAP [A-Z ]+) *\| [A-Z0-9_$]+" | sed 's/  */ /g' | sort | uniq | tr '\n' ';')
  echo "$q  times: $t  gets: $g  access: $ops"
done
