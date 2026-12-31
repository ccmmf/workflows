# args: <harvest.parquet> <outdir> ; JSON at jsonlite default 4 digits (as event_parquet_to_json writes), then real write.events.SIPNET
a <- commandArgs(trailingOnly = TRUE)
h <- as.data.frame(arrow::read_parquet(a[1])); h <- h[h$site_id == 107465, ]
cols <- c("frac_above_removed_0to1","frac_below_removed_0to1","frac_above_to_litter_0to1","frac_below_to_litter_0to1")
ev <- lapply(seq_len(nrow(h)), function(i) c(list(event_type = "harvest", date = format(h$date[i])), as.list(h[i, cols])))
dir.create(a[2], showWarnings = FALSE, recursive = TRUE)
json <- file.path(a[2], "events.json")
jsonlite::write_json(list(list(pecan_events_version = "0.1.0", site_id = "107465", events = ev)), json, auto_unbox = TRUE)
suppressWarnings(suppressMessages(PEcAn.SIPNET::write.events.SIPNET(json, a[2])))
cat(readLines(file.path(a[2], "events-107465.in")), sep = "\n")
