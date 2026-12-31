### README restart step, new --rundir
$ ./tools/collect_inventory_restarts_and_samples.R --rundir "/tmp/nm-delta-3n0Z6a/mock/work/nvme/bgat/cblack3/magic/magic-inventory-20260925/output" --out "/tmp/nm-delta-3n0Z6a/mock/work/hdd/bgat/cblack3/magic/restarts-new"
Error: 'collect_restarts' is not an exported object from 'namespace:PEcAn.SIPNET'
Execution halted
[exit status: 1]
archive contents:
samples.Rdata
### README restart step, old --rundir
$ ./tools/collect_inventory_restarts_and_samples.R --rundir "/tmp/nm-delta-3n0Z6a/mock/work/hdd/bgat/cblack3/magic/magic-inventory-20260925" --out "/tmp/nm-delta-3n0Z6a/mock/work/hdd/bgat/cblack3/magic/restarts-old"
2026-12-31 19:18:53.144187 ERROR  [console] : 
   Could not copy sample file from previous run 
   /tmp/nm-delta-3n0Z6a/mock/work/hdd/bgat/cblack3/magic/magic-inventory-20260925/samples.Rdata 
Error: 'collect_restarts' is not an exported object from 'namespace:PEcAn.SIPNET'
Execution halted
[exit status: 1]
archive contents:

### README: external_paths.link_in_place.prev_inventory_dir = <inventory>/output (BAU copy, own run_dir)
-- key external_paths.link_in_place: prepare-projections exit 0
staged prev_inventory_dir: lrwxrwxrwx 1 user user 86 Dec 31 19:18 /tmp/nm-delta-3n0Z6a/mock/work/hdd/bgat/cblack3/magic/readme-link-BAU/run-inventory-output -> /tmp/nm-delta-3n0Z6a/mock/work/nvme/bgat/cblack3/magic/magic-inventory-20260925/output
-- key external_paths.link.in_place: prepare-projections exit 0
staged prev_inventory_dir: ls: cannot access '/tmp/nm-delta-3n0Z6a/mock/work/hdd/bgat/cblack3/magic/readme-linkdot-BAU/run-inventory-output': No such file or directory
