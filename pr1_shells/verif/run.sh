#!/bin/bash
# Build and run one or all testbenches with Verilator (>= 5.0, --timing).
#   ./verif/run.sh              run every test
#   ./verif/run.sh tb_xbar      run one test
set -u
cd "$(dirname "$0")/.."
ALL=$(for f in verif/tb/tb_*.sv; do basename $f .sv; done | tr "\n" " ")
TESTS=${1:-$ALL}
CFG=$(ls verif/cfg/*.sv 2>/dev/null)
FAIL=0
for T in $TESTS; do
  OD=build/$T; mkdir -p $OD
  if ! verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style \
        --Mdir $OD --top-module $T -f rtl/files.f $CFG verif/lib/tb_lib.sv verif/tb/$T.sv \
        > $OD/build.log 2>&1; then
    echo "$T: BUILD FAILED (see $OD/build.log)"; FAIL=1; continue
  fi
  timeout 600 $OD/V$T > $OD/sim.log 2>&1
  RES=$(grep -E "^$T:" $OD/sim.log | tail -1)
  echo "${RES:-$T: NO RESULT (see $OD/sim.log)}"
  echo "$RES" | grep -q "PASS" || FAIL=1
done
exit $FAIL
