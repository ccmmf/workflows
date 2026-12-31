# seeded near-1 harvest rows: 1-3 per day on every day of 2016-2017 at site 2, each row valid alone (sum <= 1 + 9.5e-5)
d <- commandArgs(TRUE)[1]; Rscript_fx <- commandArgs(TRUE)[2]
system2("Rscript", c(Rscript_fx, "main", d)) # planting/tillage/phenology/site_info scaffolding
set.seed(2026)
days <- seq(as.Date("2016-01-01"), as.Date("2017-12-31"), by = "day")
rows <- do.call(rbind, lapply(days, function(day) {
  k <- sample(1:3, 1)
  do.call(rbind, lapply(seq_len(k), function(i) {
    tot <- ifelse(stats::runif(2) < 0.6, 1 + stats::runif(2, -1e-4, 9e-5), stats::runif(2))
    r <- round(stats::runif(2, 0, tot), 5); t <- pmax(0, round(tot - r, 5))
    data.frame(event_type = "harvest", parcel_id = 2L, date = format(day),
      frac_above_removed_0to1 = r[1], frac_below_removed_0to1 = r[2], frac_above_to_litter_0to1 = t[1], frac_below_to_litter_0to1 = t[2])
  }))
}))
cat("fuzz input rows:", nrow(rows), " days:", length(days), " rows summing > 1 at full precision: above",
    sum(rows[[4]] + rows[[6]] > 1), "below", sum(rows[[5]] + rows[[7]] > 1), "\n")
arrow::write_parquet(rows, file.path(d, "harvest", "assigned_year=2016_harvest.parquet"))
