#!/bin/bash
# usage: run_sipnet.sh <events_dir> <run_root>: run SIPNET main (russell_1 smoke clim/param) on every events-*.in
W=$(cat /tmp/nm-sdh-path); ev=$1; root=$2; mkdir -p $root
for f in $ev/events-*.in; do site=$(basename $f .in); r=$root/$site; rm -rf $r; cp -r $W/sipnet/tests/smoke/russell_1 $r; rm -f $r/*.out $r/*.config
  cp $f $r/events.in; ( cd $r && $W/sipnet/sipnet -i sipnet.in > run.log 2>&1; echo "SIPNET main exit status for $site: $?" )
  grep -i "error\|invalid\|add to 1" $r/run.log | head -3
  [ -f $r/events.out ] && grep -h harv $r/events.out | head -4 | sed "s/^/  events.out: /"
done
