# Build a disposable IC-build fixture: cached input CSVs + PFT posteriors.
# Usage: Rscript make_fixture.R <root> <mode>   mode = mixed | none
args <- commandArgs(trailingOnly = TRUE)
root <- args[[1]]; mode <- args[[2]]
dir.create(file.path(root, "data"), recursive = TRUE, showWarnings = FALSE)
sites <- data.frame(
  id = c("siteA", "siteB", "siteC", "siteD"),
  field_id = c("siteA", "siteB", "siteC", "siteD"),
  lat = c(38.5, 38.6, 38.7, 38.8),
  lon = c(-121.5, -121.6, -121.7, -121.8),
  site.pft = c("woody", "grass", "grass", "annual")
)
write.csv(sites, file.path(root, "site_info.csv"), row.names = FALSE)
write.csv(data.frame(Site_ID = sites$id, Site_Name = "",
  `Total_soilC_0-30cm` = 5, `Std_soilC_0-30cm` = 0.5, check.names = FALSE),
  file.path(root, "data", "soilgrids_soilC_data.csv"), row.names = FALSE)
write.csv(data.frame(site.id = sites$id, sm.mean = 30, sm.uncertainty = 3),
  file.path(root, "data", "sm.csv"), row.names = FALSE)
write.csv(data.frame(site_id = sites$id, median_LAI = c(2, 1.5, 1.5, 1.5),
  median_SD = c(0.3, 0.3, 0.3, 0.3)),
  file.path(root, "data", "LAI_bysite.csv"), row.names = FALSE)
# AGB in Mg ha-1. mixed: siteB straddles the leaf C, siteC far below it.
agb <- if (mode == "mixed") {
  data.frame(site_id = sites$id, AGB_median_Mg_ha = c(50, 0.6, 0.05, 0.6),
    AGB_sd = c(5, 0.4, 0.05, 0.4))
} else {
  data.frame(site_id = sites$id, AGB_median_Mg_ha = c(50, 40, 40, 40),
    AGB_sd = c(5, 4, 4, 4))
}
write.csv(agb, file.path(root, "data", "aboveground_biomass_landtrendr.csv"),
  row.names = FALSE)
mk_pft <- function(name, leafgrowth_mean) {
  d <- file.path(root, "pfts", name); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  post.distns <- data.frame(
    distn = c("norm", "norm", "norm"),
    parama = c(20, 45, leafgrowth_mean),
    paramb = c(1, 1, if (leafgrowth_mean == 0) 0 else 0.5),
    n = c(10, 10, 10),
    row.names = c("SLA", "leafC", "leafGrowth"),
    stringsAsFactors = FALSE
  )
  save(post.distns, file = file.path(d, "post.distns.Rdata"))
}
mk_pft("woody", 5); mk_pft("grass", 5); mk_pft("annual", 0)
