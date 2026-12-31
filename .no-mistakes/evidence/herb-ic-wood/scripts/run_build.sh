#!/usr/bin/env bash
# usage: run_build.sh <repo_root> <example: 1b|2a> <run_name> [cwd]
# Mirrors magic-ensemble run_script: (cd "$REPO_ROOT" && Rscript "$REPO_ROOT/<script>" <flags>)
set -euo pipefail
W=/tmp/nm-icwood-JHFz
root="$1"; ex="$2"; name="$3"; cwd="${4:-$root}"
case "$ex" in 1b) script="examples/1b_statewide_woody/02_ic_build.R" ;; 2a) script="examples/2a_grass/02_ic_build.R" ;; esac
out="$W/runs/$name"; rm -rf "$out"; mkdir -p "$out"
cp -r "$W/fx$ex/cache" "$out/cache"
cd "$cwd"
Rscript "$root/$script" \
  --site_info_path "$W/fx$ex/site_info.csv" \
  --field_shape_path "$W/does_not_exist.gdb" \
  --pft_dir "$W/fx2a/pfts" \
  --data_dir "$out/cache" \
  --landtrendr_raw_files "$W/none_median.tif,$W/none_stdv.tif" \
  --ic_ensemble_size 20 \
  --run_start_date 2016-01-01 --run_LAI_date 2016-07-01 \
  --params_read_from_pft SLA,leafC \
  --additional_params "varname=wood_carbon_fraction,distn=norm,parama=0.48,paramb=0.005" \
  --ic_outdir "$out/IC_files" > "$out/log.txt" 2>&1
echo "exit=$? $name"
