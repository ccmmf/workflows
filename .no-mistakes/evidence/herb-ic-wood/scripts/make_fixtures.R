# Synthetic, disposable IC caches so the example IC builds run offline.
args <- commandArgs(trailingOnly = TRUE)
w <- args[[1]]
sites <- data.frame(
  field_id = c("9000001", "9000002", "9000003", "9000004"),
  id = c("woodyBigMap", "grassTinyMap", "mixedMap", "laiMissing"),
  lat = c(38.5, 37.2, 36.9, 38.1),
  lon = c(-121.5, -120.8, -120.1, -121.9),
  site.pft = c("grass", "grass", "grass", "grass"),
  name = c("woodyBigMap", "grassTinyMap", "mixedMap", "laiMissing")
)
soil <- data.frame(Site_ID = sites$id, `Total_soilC_0-30cm` = c(5, 4, 6, 5),
  `Std_soilC_0-30cm` = c(0.5, 0.4, 0.6, 0.5), check.names = FALSE)
sm <- data.frame(site.id = sites$id, sm.mean = c(30, 25, 28, 27), sm.uncertainty = c(3, 3, 3, 3))
lai <- data.frame(site_id = sites$id, mean_LAI = c(1.5, 1.5, 1.2, NA), LAI_SD = c(0.3, 0.3, 0.4, NA))
# AGB in Mg/ha: big (no draw hit), tiny (every draw hit), near leaf C (some hit)
agb <- data.frame(site_id = sites$id, AGB_median_Mg_ha = c(50, 0.05, 0.9, 0.4), AGB_sd = c(5, 0.03, 0.4, 0.1))
for (ex in c("fx1b", "fx2a")) {
  d <- file.path(w, ex, "cache"); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  s <- if (ex == "fx1b") sites[, c("id", "lat", "lon", "name", "site.pft")] else sites
  # 1b exercises the hardcoded deciduous SLA; drop the LAI NA site there
  # (pre-existing 1b behaviour gives NA wood, unchanged by the fix)
  write.csv(s, file.path(w, ex, "site_info.csv"), row.names = FALSE)
  write.csv(soil, file.path(d, "soilgrids_soilC_data.csv"), row.names = FALSE)
  write.csv(sm, file.path(d, "sm.csv"), row.names = FALSE)
  write.csv(lai, file.path(d, "LAI_bysite.csv"), row.names = FALSE)
  write.csv(agb, file.path(d, "aboveground_biomass_landtrendr.csv"), row.names = FALSE)
}
pd <- file.path(w, "fx2a", "pfts", "grass"); dir.create(pd, recursive = TRUE, showWarnings = FALSE)
post.distns <- data.frame(distn = c("norm", "norm"), parama = c(20, 45), paramb = c(1, 1), n = c(10, 10),
  row.names = c("SLA", "leafC"))
save(post.distns, file = file.path(pd, "post.distns.Rdata"))
