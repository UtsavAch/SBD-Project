#!/usr/bin/env bash
# collect.sh — save the diagnostic-kit outputs for one phase into results/evidence/<tag>/
#
# Run INSIDE the work container (docker compose exec lab bash):
#   bash /work/mine/collect.sh c01_baseline           # after a run: static evidence
#   bash /work/mine/collect.sh c01_armed_live --live  # DURING a run (lab run --label diag in another terminal)
#
# Plans for specific queries:   bash /work/mine/collect.sh c01_armed --plan <sql_id> [--plan <sql_id> ...]
#
# Every file starts with a header (UTC time, tag, command) so it can be cited in the report.
set -uo pipefail

TAG="${1:?usage: collect.sh <tag> [--live] [--plan <sql_id>]...}"; shift
LIVE=0; PLANS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --live) LIVE=1 ;;
    --plan) PLANS+=("$2"); shift ;;
    *) echo "unknown option: $1"; exit 1 ;;
  esac
  shift
done

OUT="/work/results/evidence/${TAG}"
mkdir -p "$OUT"

run() {   # run <file-name> <sqlplus command>
  local name="$1" cmd="$2" f="$OUT/$1.txt"
  {
    echo "# tag:     $TAG"
    echo "# time:    $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
    echo "# command: $cmd"
    echo
    echo "$cmd" | lab sql 2>&1 | sed -n '/^SQL> /,$p'
  } > "$f"
  echo "  saved $f"
}

echo "Collecting evidence '$TAG' into $OUT"

# Static evidence: meaningful after (or between) runs.
run top_sql_ela   '@top_sql ela'
run top_sql_gets  '@top_sql gets'
run top_sql_execs '@top_sql execs'
run top_sql_cpu   '@top_sql cpu'
run ash_10min     '@ash 10'
run stats_tpcc    '@stats TPCC'
run parse         '@parse'
run changes_2d    '@changes 2'

# Live evidence: only useful while the workload is running.
if [ "$LIVE" = 1 ]; then
  run waits_30s '@waits 30'
  run sessions  '@sessions'
  run locks     '@locks'
fi

for id in "${PLANS[@]}"; do
  run "plan_${id}" "@plan ${id}"
done

echo "Done."
