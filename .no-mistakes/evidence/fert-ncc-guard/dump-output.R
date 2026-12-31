# Prints the rows 01c wrote, as a reader of <outdir>/fertilization.parquet sees them.
# Usage: Rscript dump-output.R <outdir>
out <- file.path(commandArgs(trailingOnly = TRUE)[1], "fertilization.parquet")
if (!dir.exists(out)) { cat("(no output written at", out, ")\n"); quit(status = 0) }
cat("partitions:", paste(list.files(out), collapse = " "), "\n")
d <- as.data.frame(arrow::open_dataset(out))
d$event_member_id <- as.character(d$event_member_id)
d <- d[order(d$event_member_id, d$site_id, d$date), ]
for (c in grep("_kg_m2$", names(d), value = TRUE)) d[[c]] <- as.numeric(d[[c]])
rownames(d) <- NULL
print(d)
