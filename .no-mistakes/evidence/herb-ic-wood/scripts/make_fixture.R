# Disposable IC_prep cache + PFT posteriors for an offline 02_ic_build.R run.
site_info <- data.frame(
  field_id = c("9000001", "9000002", "9000003", "9000004"),
  id = c("grass_lowmap", "woody_bigmap", "grass_mixed", "annual_crop"),
  lat = c(38.54, 38.55, 38.56, 38.57),
  lon = c(-121.87, -121.86, -121.85, -121.84),
  site.pft = c("grass", "woody", "grass", "annual"),
  name = ""
)
write.csv(site_info, "site_info.csv", row.names = FALSE)
write.csv(data.frame(Site_ID = site_info$id, Site_Name = "",
  `Total_soilC_0-30cm` = c(4.1, 5.2, 3.9, 4.4),
  `Std_soilC_0-30cm` = c(0.4, 0.5, 0.3, 0.4), check.names = FALSE),
  "IC_prep/soilgrids_soilC_data.csv", row.names = FALSE)
write.csv(data.frame(site.id = site_info$id, sm.mean = c(25, 30, 27, 28),
  sm.uncertainty = c(3, 3, 3, 3)), "IC_prep/sm.csv", row.names = FALSE)
write.csv(data.frame(site_id = site_info$id, mean_LAI = c(1.0, 2.0, 1.0, 1.2),
  mean_SD = c(0.1, 0.2, 0.1, 0.1), check.names = FALSE),
  "IC_prep/LAI_bysite.csv", row.names = FALSE)
# AGB in Mg/ha. grass_lowmap: ~0.0024 kgC/m2 vs leaf ~0.0225 -> every draw hit.
# woody_bigmap: 2.4 kgC/m2 -> no hit. grass_mixed: straddles leaf C.
write.csv(data.frame(site_id = site_info$id,
  AGB_median_Mg_ha = c(0.05, 50, 0.47, 3),
  AGB_sd = c(0.03, 5, 0.25, 1)),
  "IC_prep/aboveground_biomass_landtrendr.csv", row.names = FALSE)
mk <- function(pft, sla, leafc, growth) {
  dir.create(file.path("pfts", pft), showWarnings = FALSE)
  post.distns <- data.frame(distn = c("norm", "norm", "norm"),
    parama = c(sla, leafc, growth), paramb = c(sla / 50, 0.5, 0.0),
    n = 0, row.names = c("SLA", "leafC", "leafGrowth"))
  save(post.distns, file = file.path("pfts", pft, "post.distns.Rdata"))
}
mk("grass", 20, 45, 30)
mk("woody", 12, 48, 80)
mk("annual", 25, 45, 0)
