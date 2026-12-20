#!/bin/sh
# scripts/coverage.sh: RTL line coverage over the full simulation suite.
#
# Builds every sim testbench with verilator --binary --coverage-line,
# runs them, merges the coverage databases, and reports per-module RTL
# line coverage.  Exits 1 if any RTL coverage point is uncovered.
#
# Scope: the RTL files in the TB table below (the JTAGG debug port, the
# BRAM ILA, and the integrated wrapper).  Testbench files are excluded
# from the metric.  Unreachable-by-design lines are waived in the RTL
# with verilator coverage_off/coverage_on pragmas.
#
# Usage:  sh scripts/coverage.sh [COV_DIR]
#         (COV_DIR defaults to out/coverage)
#
# Requires: verilator >= 5.0 (--binary --timing --coverage-line).

set -u

COV_DIR=${1:-out/coverage}
mkdir -p "$COV_DIR"
COV_DIR=$(cd "$COV_DIR" && pwd)   # absolute: the run dirs cd away
IVFLAGS="-g2012 -DSIM -I tb"
RTL="rtl/ecp5_jtagg_debug.v rtl/datapath_ila_bram.v rtl/ecp5_jtagg_ila.v"

# name|top|files...
TB_TABLE="
debug|tb_ecp5_jtagg_debug|tb/tb_ecp5_jtagg_debug.v $RTL
ila|tb_ecp5_jtagg_ila|tb/tb_ecp5_jtagg_ila.v $RTL
ila_rand|tb_ecp5_jtagg_ila_rand|tb/tb_ecp5_jtagg_ila_rand.v $RTL
ila_bram|tb_datapath_ila_bram|tb/tb_datapath_ila_bram.v rtl/datapath_ila_bram.v
ila_params|tb_datapath_ila_bram_params|tb/tb_datapath_ila_bram_params.v rtl/datapath_ila_bram.v
ila_rand|tb_datapath_ila_bram_rand|tb/tb_datapath_ila_bram_rand.v rtl/datapath_ila_bram.v
"

rm -rf "$COV_DIR"
mkdir -p "$COV_DIR"

echo "== compile + run (verilator --coverage-line) =="
echo "$TB_TABLE" | while IFS='|' read -r name top files; do
  [ -z "$name" ] && continue
  obj="$COV_DIR/obj_$name"
  # shellcheck disable=SC2086
  if ! verilator --binary --timing --coverage-line +define+SIM -Wno-fatal \
        -Itb --top-module "$top" --Mdir "$obj" $files > "$COV_DIR/$name.cerr" 2>&1; then
    echo "COMPILE FAIL $name:"
    grep -m2 '%Error' "$COV_DIR/$name.cerr"
    exit 1
  fi
  mkdir -p "$COV_DIR/run/$name"
  (cd "$COV_DIR/run/$name" && "$obj/V$top" > run.log 2>&1) \
    || echo "RUN FAIL $name (see $COV_DIR/run/$name/run.log)"
  echo "ok    $name"
done
n_bins=$(ls "$COV_DIR"/obj_*/V* 2>/dev/null | wc -l | tr -d ' ')
echo "binaries: $n_bins"

echo "== merge + annotate =="
verilator_coverage --write "$COV_DIR/merged.dat" "$COV_DIR"/run/*/coverage.dat
verilator_coverage --annotate "$COV_DIR/annotated" "$COV_DIR/merged.dat" > /dev/null

echo "== per-module RTL line coverage =="
python3 - "$COV_DIR/annotated" << 'PYEOF'
import re, sys
from pathlib import Path

d = Path(sys.argv[1])
rows = []
for f in sorted(d.glob('*.v')):
    if f.name.startswith('tb_'):
        continue                     # TB files: not the metric
    tot = unc = 0
    for line in f.read_text().splitlines():
        m = re.match(r'^([~%])(\d{6})\s', line)
        if m:
            tot += 1
            if m.group(2) == '000000':
                unc += 1
    if tot:
        rows.append((tot - unc, tot, 100.0 * (tot - unc) / tot, f.name))

rows.sort(key=lambda r: r[1])
ta = tb = 0
gaps = []
for c, t, p, n in rows:
    flag = '' if t == c else '   <-- GAP'
    print("%-26s %6d %6d %6.1f%%%s" % (n, c, t, p, flag))
    if t != c:
        gaps.append((n, t - c))
    ta += c
    tb += t
print("%-26s %6d %6d %6.1f%%" % ("RTL TOTAL", ta, tb, 100.0 * ta / tb))
if gaps:
    print("UNCOVERED:")
    for n, u in gaps:
        print("  %s: %d points" % (n, u))
    sys.exit(1)
print("COVERAGE: 100%")
PYEOF
cov_rc=$?
if [ "$cov_rc" -ne 0 ]; then
  echo "coverage: FAIL (see the uncovered points above;"
  echo "  the annotated sources are in $COV_DIR/annotated)"
  exit 1
fi
echo "coverage: PASS (report: $COV_DIR/annotated)"
