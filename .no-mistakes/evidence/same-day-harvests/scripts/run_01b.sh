#!/bin/bash
# usage: run_01b.sh <event_prep_dir> <fixture_dir>  -> runs 01b from another cwd, prints log, exit code
ep=$1; d=$2; cd /tmp
Rscript $ep/01b-clean-other-events.R --site_info_path=$d/site_info.csv --harvest_dir=$d/harvest --planting_dir=$d/planting \
  --tillage_dir=$d/tillage --pheno_dir=$d/phenology --outdir=$d/clean 2>&1
echo "01b exit status: $?"
