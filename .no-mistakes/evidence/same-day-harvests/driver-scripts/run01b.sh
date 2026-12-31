#!/bin/bash
# args: <worktree> <dir>; runs the real 01b script from a different cwd
wt=$1; d=$2
cd /tmp && Rscript "$wt/tools/event_prep/01b-clean-other-events.R" \
  --site_info_path="$d/site_info.csv" --harvest_dir="$d/harvest" --planting_dir="$d/planting" \
  --tillage_dir="$d/tillage" --pheno_dir="$d/phenology" --outdir="$d/clean" 2>&1
echo "EXIT STATUS: $?"
