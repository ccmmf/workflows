# usage: Rscript make_fixture.R <case> <dir>
a <- commandArgs(TRUE); case <- a[1]; d <- a[2]
for (sub in c("harvest", "planting", "tillage", "phenology")) dir.create(file.path(d, sub), recursive = TRUE, showWarnings = FALSE)
harv <- function(site, date, ra, rb, ta, tb) data.frame(event_type = "harvest", parcel_id = as.integer(site), date = date,
  frac_above_removed_0to1 = ra, frac_below_removed_0to1 = rb, frac_above_to_litter_0to1 = ta, frac_below_to_litter_0to1 = tb)
sites <- c(107465, 285241, 2, 3)
h <- switch(case,
  main = rbind(
    harv(107465, "2016-04-15", 0.274, 0, 0, 0),        # V5.5 routine cut ...
    harv(107465, "2016-04-15", 0, 0, 1, 1),            # ... and stand termination, same day
    harv(107465, "2017-06-26", 0.0996, 0, 0, 0),       # alone on its day
    harv(285241, "2016-11-17", 0.715, 0.9608, 0.285, 0.03922), # V5.5 woody removal, below = 1.00002
    harv(2, "2016-07-01", 0.50004, 0, 0.50006, 0),     # alone, within tol, JSON-4dp would be 0.5 + 0.5001
    harv(2, "2017-04-25", 0.715, 0.9608, 0.285, 0.0392), # read terminating row first ...
    harv(2, "2017-04-25", 0.2061, 0, 0.1335, 0),       # ... partial cut must still be applied first
    harv(3, "2016-12-31", 0.46, 0, 0.54, 1),           # two terminating rows on one day
    harv(3, "2016-12-31", 0.715, 0, 0.285, 1)),
  overpool = rbind(harv(2, "2016-07-01", 0.8, 0, 0.3, 0), harv(107465, "2016-04-15", 0.274, 0, 0, 0)),
  negative = rbind(harv(2, "2016-07-01", 0.5, 0, -0.00005, 0), harv(107465, "2016-04-15", 0.274, 0, 0, 0)),
  manyterm = { n <- 1019; sites <<- seq_len(n); rbind(harv(seq_len(n), "2016-12-31", 0.46, 0, 0.54, 1), harv(seq_len(n), "2016-12-31", 0.715, 0, 0.285, 1)) }
)
write.csv(data.frame(id = sites), file.path(d, "site_info.csv"), row.names = FALSE)
arrow::write_parquet(h, file.path(d, "harvest", "assigned_year=2016_harvest.parquet"))
arrow::write_parquet(data.frame(event_type = "planting", parcel_id = 2L, date = "2016-03-01", crop_code = "F16",
  leaf_c_kg_m2 = 0.01, wood_c_kg_m2 = 0, fine_root_c_kg_m2 = 0.005, coarse_root_c_kg_m2 = 0,
  leaf_n_kg_m2 = 0.0005, wood_n_kg_m2 = 0, fine_root_n_kg_m2 = 0.0002, coarse_root_n_kg_m2 = 0),
  file.path(d, "planting", "assigned_year=2016_planting.parquet"))
arrow::write_parquet(data.frame(event_type = "tillage", parcel_id = 2L, date = "2016-02-01", ndti_pct_change = 10, tillage_eff_0to1 = 0.1),
  file.path(d, "tillage", "assigned_year=2016_tillage.parquet"))
arrow::write_parquet(data.frame(parcel_id = 2L, leafonday = "2016-03-01", leafoffday = "2016-07-01"),
  file.path(d, "phenology", "assigned_year=2016_phenology.parquet"))
