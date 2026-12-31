# Same-day harvests: live 01b -> events JSON -> SIPNET main

SIPNET main built from PecanProject/sipnet @ 41b008e ("SIPNET version 2.2.0"), using the russell_1 smoke clim/param.
JSON written by PEcAn develop @ 6dcf0f4 get_event_ensemble_ids + event_parquet_to_json (4 decimals), validated against events_schema_v0.1.2.
01b copies at each commit carry only the one-line #87 tillage fix (colnames -> names); the unmodified 01b stops at the known #87 tillage call after writing harvest.parquet.

| fixture day | main (f0c199f) | prev (15cc2a2) | HEAD (977e8f8) |
|---|---|---|---|
| 107465 2016-04-15 cut 0.274 + termination 0 0 1 1 | SIPNET stops: above 1.274 | 0.274 0 0.726 1, runs | 0.274 0 0.726 1, runs |
| 2 2016-07-01 alone 0.50004 + 0.50006 | JSON 0.5 0.5001, SIPNET stops | JSON 0.5 0.5001, SIPNET stops | 0.5 0 0.5 0, runs |
| 285241 2016-11-17 V5.5 woody 0.03922 (below 1.00002) | 0.0392 in JSON, runs | runs | parquet 0.0392, runs |
| 3 2016-12-31 two terminations | SIPNET stops: above 2.000 | first wins 0.715 0 0.285 1 | first wins 0.715 0 0.285 1, warning |
| fuzz: 1488 near-1 rows, 731 days | n/a | SIPNET stops at 4 dp and full precision | SIPNET exit 0 at 4 dp and full precision; 0 sums > 1 |
| 1019 double terminations warning | n/a | "[... truncated]" with call | count + 5 examples, no call |
| row 0.8 + 0.3 / row with -0.00005 | n/a | n/a | 01b stops, no parquet written |

Files: pipeline-{head,prev,base}.txt, fuzz-near-one-sipnet.txt, 01b-main-fixture-runs.txt, 01b-adversarial-runs.txt, testthat-run.txt, events-head.json
