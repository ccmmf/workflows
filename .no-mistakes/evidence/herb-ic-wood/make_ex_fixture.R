# Example (2a/1b) fixture: 3 sites, cached CSVs, grass PFT for 2a.
root <- commandArgs(trailingOnly = TRUE)[[1]]
dir.create(file.path(root, "data"), recursive = TRUE, showWarnings = FALSE)
sites <- data.frame(id = c("exA", "exB", "exC"), field_id = c("exA", "exB", "exC"),
  lat = c(38.5, 38.6, 38.7), lon = c(-121.5, -121.6, -121.7), site.pft = "grass")
write.csv(sites, file.path(root, "site_info.csv"), row.names = FALSE)
write.csv(data.frame(Site_ID = sites$id, Site_Name = "",
  `Total_soilC_0-30cm` = 5, `Std_soilC_0-30cm` = 0.5, check.names = FALSE),
  file.path(root, "data", "soilgrids_soilC_data.csv"), row.names = FALSE)
write.csv(data.frame(site.id = sites$id, sm.mean = 30, sm.uncertainty = 3),
  file.path(root, "data", "sm.csv"), row.names = FALSE)
write.csv(data.frame(site_id = sites$id, median_LAI = 1.5, median_SD = 0.3),
  file.path(root, "data", "LAI_bysite.csv"), row.names = FALSE)
write.csv(data.frame(site_id = sites$id, AGB_median_Mg_ha = c(50, 0.8, 0.05),
  AGB_sd = c(5, 0.5, 0.05)),
  file.path(root, "data", "aboveground_biomass_landtrendr.csv"), row.names = FALSE)
d <- file.path(root, "pfts", "grass"); dir.create(d, recursive = TRUE, showWarnings = FALSE)
post.distns <- data.frame(distn = c("norm", "norm"), parama = c(20, 45), paramb = c(1, 1),
  n = 10, row.names = c("SLA", "leafC"), stringsAsFactors = FALSE)
save(post.distns, file = file.path(d, "post.distns.Rdata"))
