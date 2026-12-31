# Local rerun of the Delta configs through magic-ensemble

How it ran: `git archive` copies of HEAD (f29ba76) and of the imported #73 state (fca5142) under a temp dir, with mikefarah/yq 4.55.1 downloaded into the workspace. The real `magic-ensemble`, `00_stage_external_inputs.sh`, template patching and `tools/install_sipnet.sh` (SIPNET v2.2.0 built from GitHub as 3ccc41c) all ran. `Rscript` and `srun` were replaced by the logger stand-ins in `harness/`, so no R step or model ran. Delta `/work/...` paths were remapped into a mock tree. Demo inputs were mocked at the copy's root.

| Scenario | Evidence |
|---|---|
| Fixed tree: all 12 config/command pairs exit 0 | `after-*.txt` |
| The imported inventory header command `prepare-example-3a` is rejected | `before-inventory-prepare-example-3a.txt` |
| SSP585: fixed config gets the sbatch host and srun flags identical to BAU; the imported config was GNU parallel and unwrapped | `ssp585-before-vs-after.txt`, `before-SSP585-*.txt` |
| Demos: the imported configs stop at the dispatch check; the fixed ones run unwrapped to the end | `before-demo-*-prepare-*.txt`, `after-demo-*.txt` |
| Demo SIPNET: the imported link to ~ breaks staging; the fixed configs build v2.2.0 | `before-demo-inventory-unpinned-sipnet.txt`, `after-demo-inventory-prepare-example-3.txt` |
| Demo param_template is staged, and build-xml's `--sipnet_parameter_file` exists | `after-demo-*-prepare-*.txt` (logger section) |
| README restart `--rundir .../output` collects samples.Rdata; `link_in_place` stages prev_inventory_dir and `link.in_place` does not | `readme-restart-and-link_in_place.txt` |
