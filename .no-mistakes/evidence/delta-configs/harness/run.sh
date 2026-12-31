#!/usr/bin/env bash
# usage: run.sh <tree: after|before> <label> <command> <config path>
W=/tmp/nm-delta-3n0Z6a; T="$1"; L="$2"; C="$3"; CFG="$4"
export FAKE_LOG="$W/logs/$T-$L.calls.log"; : > "$FAKE_LOG"
export PATH="$W/tools/bin:$W/fakebin:/usr/local/bin:/usr/bin:/bin"
cd "$W/$T"
echo "\$ ./magic-ensemble $C --config $CFG"
./magic-ensemble "$C" --config "$CFG"; rc=$?
echo "[exit status: $rc]"
echo "--- logger record of step invocations (Rscript/srun stand-ins) ---"
cat "$FAKE_LOG"
exit $rc
