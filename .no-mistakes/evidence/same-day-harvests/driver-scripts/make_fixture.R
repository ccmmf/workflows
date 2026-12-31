# Build a disposable 01b input tree. args: <dir> <case>
a <- commandArgs(trailingOnly = TRUE); d <- a[1]; case <- a[2]
for (sub in c("harvest", "planting", "tillage", "phenology")) dir.create(file.path(d, sub), recursive = TRUE, showWarnings = FALSE)
write.csv(data.frame(id = c(107465, 15499, 285241, 2)), file.path(d, "site_info.csv"), row.names = FALSE)
harv <- function(site, date, ra, rb, ta, tb) data.frame(event_type = "harvest", parcel_id = as.integer(site), date = date,
  frac_above_removed_0to1 = ra, frac_below_removed_0to1 = rb, frac_above_to_litter_0to1 = ta, frac_below_to_litter_0to1 = tb)
wp <- function(x, name) arrow::write_parquet(x, file.path(d, "harvest", name))
cut  <- harv(107465, "2016-04-15", 0.274, 0, 0, 0)
term <- harv(107465, "2016-04-15", 0, 0, 1, 1)
other <- rbind(harv(107465, "2017-06-26", 0.0996, 0, 0, 0), harv(15499, "2016-04-15", 0.274, 0, 0, 0),
               harv(3, "2016-04-15", 0, 0, 1, 1))  # site 3 not in site_info
woody <- harv(285241, "2016-11-17", 0.715, 0.9608, 0.285, 0.03922)  # V5.5 woody removal, below sums to 1.00002
woody_cut <- harv(285241, "2017-11-17", 0.2061, 0, 0.1335, 0)
woody2 <- harv(285241, "2017-11-17", 0.715, 0.9608, 0.285, 0.03922)
switch(case,
  forward = { wp(rbind(cut, term, other), "assigned_year=2016_harvest.parquet"); wp(rbind(woody, woody_cut, woody2), "assigned_year=2017_harvest.parquet") },
  reversed = { wp(rbind(woody2, woody_cut, woody), "assigned_year=2016_harvest.parquet"); wp(rbind(other[3:1, ], term, cut), "assigned_year=2017_harvest.parquet") },
  over_tol = { wp(rbind(cut, harv(2, "2016-05-01", 0.5, 0, 0.5002, 0)), "h.parquet") },
  negative = { wp(rbind(cut, harv(2, "2016-05-01", 0.5, 0, -0.00005, 0)), "h.parquet") },
  missing  = { wp(rbind(cut, harv(2, "2016-05-01", NA, 0, 0, 0)), "h.parquet") }
)
arrow::write_parquet(data.frame(event_type = "planting", parcel_id = 2L, date = "2016-03-01", crop_code = "F16",
  leaf_c_kg_m2 = 0.01, wood_c_kg_m2 = 0, fine_root_c_kg_m2 = 0.005, coarse_root_c_kg_m2 = 0,
  leaf_n_kg_m2 = 0.0005, wood_n_kg_m2 = 0, fine_root_n_kg_m2 = 0.0002, coarse_root_n_kg_m2 = 0), file.path(d, "planting", "p.parquet"))
# tillage_eff_0to1 supplied, so 01b does not need PEcAn.data.land::ndti_to_sipnet_tillage (absent locally)
arrow::write_parquet(data.frame(event_type = "tillage", parcel_id = 2L, date = "2016-02-01", ndti_pct_change = 10, tillage_eff_0to1 = 0.1), file.path(d, "tillage", "t.parquet"))
arrow::write_parquet(data.frame(parcel_id = 2L, leafonday = "2016-03-01", leafoffday = "2016-07-01"), file.path(d, "phenology", "ph.parquet"))
