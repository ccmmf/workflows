#!/bin/bash
# Drives 04_set_up_runs.R --design_from with crafted designs; run from the fixture run dir
set -u
REPO=$1; W=$(pwd)/adv; CTL=$(pwd)/test_design_from/ctl
rm -rf "$W"; mkdir -p "$W"
export R_LIBS=$(pwd)/../rlib
mk_settings() { sed -e "s#>output<#>$W/$1<#; s#>output/#>$W/$1/#g" settings.xml > "$W/settings_$1.xml"; }
setup() { # arm design_from
  mk_settings "$1"
  Rscript "$REPO/workflow/04_set_up_runs.R" --settings "$W/settings_$1.xml" --design_from "$2" > "$W/$1.log" 2>&1
  echo $?
}
msg() { tr -s '[:space:]' ' ' < "$W/$1.log" | grep -o -E "(Cannot reuse design|Output directory|--design_from needs)[^>]*" | head -1 | cut -c1-400; }
bad_design() { # name R-expression modifying d
  mkdir -p "$W/d_$1"; cp "$CTL/samples.Rdata" "$W/d_$1/"
  Rscript -e "d <- read.csv('$CTL/input_design.csv', row.names = 1, check.names = FALSE); $2; write.csv(d, '$W/d_$1/input_design.csv')"
}
report() { # name exit
  local wrote="nothing written"
  [ -e "$W/$1/input_design.csv" ] || [ -e "$W/$1/samples.Rdata" ] && wrote="WROTE FILES: $(ls $W/$1)"
  printf '%-22s exit=%s  %s\n    msg: %s\n' "$1" "$2" "$wrote" "$(msg $1)"
}
echo "== Bad index designs (each should stop, exit!=0, nothing written) =="
bad_design neg_param 'd$param[2] <- -1'
bad_design frac_param 'd$param[3] <- 2.5'
bad_design na_param 'd$param[1] <- NA'
bad_design big_param 'd$param[1] <- 6'
bad_design met_oob 'd$met[1] <- 4'
bad_design ic_zero 'd$poolinitcond[2] <- 0'
bad_design ev_frac 'd$events[4] <- 1.5'
bad_design ev_na 'd$events[5] <- NA'
bad_design short 'd <- d[1:4, ]'
bad_design no_param 'd$param <- NULL'
bad_design no_met 'd$met <- NULL'
for n in neg_param frac_param na_param big_param met_oob ic_zero ev_frac ev_na short no_param no_met; do
  rc=$(setup "$n" "$W/d_$n"); report "$n" "$rc"
done
mkdir -p "$W/d_missing"; cp "$CTL/input_design.csv" "$W/d_missing/"
rc=$(setup missing "$W/d_missing"); report missing "$rc"

echo; echo "== Valid permuted design (indices within range, should pass and be used verbatim) =="
bad_design perm 'd$param <- rev(d$param); d$met <- (d$met %% 3) + 1'
rc=$(setup perm "$W/d_perm"); echo "perm exit=$rc design_identical=$(cmp -s "$W/d_perm/input_design.csv" "$W/perm/input_design.csv" && echo yes || echo no)"

echo; echo "== Different samples.Rdata already in outdir (should stop, leave it unchanged) =="
mk_settings ds; mkdir -p "$W/ds"
Rscript -e "samples <- PEcAn.utils::load_local('$CTL/samples.Rdata'); samples\$ensemble.samples[[1]][1,1] <- samples\$ensemble.samples[[1]][1,1] + 1; e <- list2env(samples); save(list = ls(e), envir = e, file = '$W/ds/samples.Rdata')"
before=$(md5sum < "$W/ds/samples.Rdata")
rc=$(setup ds "$CTL"); after=$(md5sum < "$W/ds/samples.Rdata")
printf 'ds exit=%s samples_unchanged=%s design_written=%s\n    msg: %s\n' "$rc" "$([ "$before" = "$after" ] && echo yes || echo no)" "$([ -e $W/ds/input_design.csv ] && echo yes || echo no)" "$(msg ds)"

echo; echo "== Resume: same --design_from into the same outdir twice =="
rc1=$(setup resume "$CTL"); cp "$W/resume.log" "$W/resume1.log"
rc2=$(setup resume "$CTL")
echo "first exit=$rc1 second exit=$rc2"
echo "second-run conflict message: $(msg resume)"
echo "second-run last error: $(tr -s '[:space:]' ' ' < $W/resume.log | grep -o -E 'Error[^>]{0,200}' | tail -1)"
echo "STATUS after resume:"; cat "$W/resume/STATUS"

echo; echo "== design_from pointing at the outdir itself (fresh copy of ctl) =="
mk_settings self; cp -r "$CTL" "$W/self_src"
# self: outdir == design_from; copy ctl's design+samples only, no STATUS
mkdir -p "$W/self"; cp "$CTL/input_design.csv" "$CTL/samples.Rdata" "$W/self/"
rc=$(setup self "$W/self"); echo "self exit=$rc design_unchanged=$(cmp -s "$CTL/input_design.csv" "$W/self/input_design.csv" && echo yes || echo no) samples_unchanged=$(cmp -s "$CTL/samples.Rdata" "$W/self/samples.Rdata" && echo yes || echo no)"
echo "    msg: $(msg self)"
