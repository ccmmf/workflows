#!/usr/bin/env bash
# Drives tools/event_prep/01c-clean-fert-ncc.R end to end with Rscript, the way
# the event_prep step runs it, on disposable fixtures. Each case runs the fixed
# script (HEAD 65cd110) and the pre-fix script (base f0c199f) on the same inputs.
# Usage: drive-01c.sh <worktree> <scratch>
set -u
WT=$1; S=$2; EV=$(cd "$(dirname "$0")" && pwd)
rm -rf "$S"; mkdir -p "$S"
Rscript "$EV/make-fixtures.R" "$S/in" >/dev/null
cp "$WT/tools/event_prep/01c-clean-fert-ncc.R" "$S/head-01c.R"
git -C "$WT" show f0c199f:tools/event_prep/01c-clean-fert-ncc.R > "$S/base-01c.R"

run() { # run <label> <version> <fert_path> <ncc_path>
  local label=$1 ver=$2 fert=$3 ncc=$4 out="$S/out/$1-$2"
  echo "### $label [$ver]  fert_path=${fert#$S/}  ncc_path=${ncc#$S/}"
  Rscript "$S/$ver-01c.R" --site_info_path="$S/in/site_info.csv" \
    --fert_path="$fert" --ncc_path="$ncc" --outdir="$out" > "$S/log" 2>&1
  local rc=$?
  sed 's/^/  | /' "$S/log"
  echo "  exit status: $rc"
  [ $rc -eq 0 ] && Rscript "$EV/dump-output.R" "$out" | sed 's/^/  > /'
  echo
}

I=$S/in
run fert-only-no-ncc-folder  head "$I/fert_ens"   "$I/ncc_missing"
run fert-only-no-ncc-folder  base "$I/fert_ens"   "$I/ncc_missing"
run ncc-only-no-fert-folder  head "$I/fert_missing" "$I/ncc_noens"
run ncc-only-no-fert-folder  base "$I/fert_missing" "$I/ncc_noens"
run fert-only-fake-ncc-path  head "$I/fert_ens"   "/fake/path"
run fert-only-fake-ncc-path  base "$I/fert_ens"   "/fake/path"
run fert-noens-empty-ncc-dir head "$I/fert_noens" "$I/ncc_empty"
run both-fertens-nccnoens    head "$I/fert_ens"   "$I/ncc_noens"
run both-fertens-nccnoens    base "$I/fert_ens"   "$I/ncc_noens"
run both-fertnoens-nccens    head "$I/fert_noens" "$I/ncc_ens"
run both-fertnoens-nccens    base "$I/fert_noens" "$I/ncc_ens"
run neither-missing-folders  head "$I/fert_missing" "$I/ncc_missing"
run neither-empty-ncc-dir    head "$I/fert_missing" "$I/ncc_empty"

echo "### both-inputs output equality, HEAD vs base (cleaning rules unchanged)"
for c in both-fertens-nccnoens both-fertnoens-nccens; do
  Rscript -e '
    a <- commandArgs(TRUE)
    rd <- function(p) { d <- as.data.frame(arrow::open_dataset(file.path(p, "fertilization.parquet")))
      d$event_member_id <- as.character(d$event_member_id); d[order(d$event_member_id, d$site_id, d$date), ] }
    h <- rd(a[1]); b <- rd(a[2]); rownames(h) <- rownames(b) <- NULL
    cat(a[3], ": identical columns =", identical(names(h), names(b)),
        "| identical column types =", identical(lapply(h, class), lapply(b, class)),
        "| identical rows =", isTRUE(all.equal(h, b)),
        "| partitions head =", paste(list.files(file.path(a[1], "fertilization.parquet")), collapse=","),
        "base =", paste(list.files(file.path(a[2], "fertilization.parquet")), collapse=","), "\n")
  ' "$S/out/$c-head" "$S/out/$c-base" "$c"
done
