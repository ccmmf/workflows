# write a SIPNET events file straight from harvest.parquet at 17 significant digits (full precision)
a <- commandArgs(TRUE); h <- as.data.frame(arrow::read_parquet(a[1])); h <- h[h$site_id == as.integer(a[3]), ]
dir.create(dirname(a[2]), recursive = TRUE, showWarnings = FALSE)
writeLines(sprintf("%s %d harv %.17g %.17g %.17g %.17g", format(h$date, "%Y"), as.integer(format(h$date, "%j")),
  h$frac_above_removed_0to1, h$frac_below_removed_0to1, h$frac_above_to_litter_0to1, h$frac_below_to_litter_0to1), a[2])
cat("parquet rows for site:", nrow(h), " exact double sums > 1: above", sum(h$frac_above_removed_0to1 + h$frac_above_to_litter_0to1 > 1),
    "below", sum(h$frac_below_removed_0to1 + h$frac_below_to_litter_0to1 > 1), " any negative:", any(as.matrix(h[grep("^frac", names(h))]) < 0), "\n")
