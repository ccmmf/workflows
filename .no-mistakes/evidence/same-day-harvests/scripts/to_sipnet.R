# usage: Rscript to_sipnet.R <pecan_checkout> <clean_dir> <out_dir>
a <- commandArgs(TRUE); pecan <- a[1]; clean <- a[2]; out <- a[3]
dir.create(out, showWarnings = FALSE)
src <- new.env(); sys.source(file.path(pecan, "modules/data.land/R/event_parquet_to_json.R"), envir = src)
h <- as.data.frame(arrow::read_parquet(file.path(clean, "harvest.parquet")))
cat("== harvest.parquet written by 01b ==\n"); print(h[c("site_id", "date", grep("^frac", names(h), value = TRUE))], digits = 10, row.names = FALSE)
cat("max above sum:", format(max(h$frac_above_removed_0to1 + h$frac_above_to_litter_0to1), digits = 17),
    " max below sum:", format(max(h$frac_below_removed_0to1 + h$frac_below_to_litter_0to1), digits = 17), "\n")
paths <- c(harvest = file.path(clean, "harvest.parquet"))
json <- file.path(out, "events.json")
manifest <- data.frame(ensemble_id = "ens_001", json_path = json, harvest = src$get_event_ensemble_ids(paths)$harvest)
invisible(utils::capture.output(suppressMessages(src$event_parquet_to_json(event_paths = paths, events_ensemble_manifest = manifest))))
schema <- file.path(pecan, "modules/data.land/inst/events_schema_v0.1.2.json")
ok <- jsonvalidate::json_validate(json, schema = schema, engine = "ajv", verbose = TRUE, error = FALSE)
cat("== events.json valid against PEcAn events schema v0.1.2:", isTRUE(ok), "==\n")
if (!isTRUE(ok)) print(attr(ok, "errors"))
j <- jsonlite::fromJSON(json, simplifyVector = FALSE)
for (s in j) for (e in s$events) if (e$event_type == "harvest")
  cat(sprintf("JSON site %s %s: %s\n", s$site_id, e$date, paste(unlist(e[grep("^frac", names(e))]), collapse = " ")))
PEcAn.SIPNET::write.events.SIPNET(json, file.path(out, "sipnet"))
for (f in sort(list.files(file.path(out, "sipnet"), full.names = TRUE))) { cat("==", basename(f), "==\n"); writeLines(readLines(f)) }
