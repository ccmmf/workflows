args <- commandArgs(TRUE); fix <- args[1]
dir.create(file.path(fix, "data"), recursive = TRUE)
sites <- data.frame(
  id = c("sPeren", "sAnnual", "sNoveg", "sMixed"),
  field_id = c("101", "102", "103", "104"),
  lat = c(38.5, 36.8, 37.2, 39.0), lon = c(-121.7, -120.1, -119.5, -122.0),
  site.pft = c("perennial", "annual_crop", "soil_only", "mixed_leafgrowth"),
  name = ""
)
write.csv(sites, file.path(fix, "site_info.csv"), row.names = FALSE)
pft <- function(name, df) {
  d <- file.path(fix, "pfts", name); dir.create(d, recursive = TRUE)
  post.distns <- df; save(post.distns, file = file.path(d, "post.distns.Rdata"))
}
mk <- function(v, distn, a, b) data.frame(distn = distn, parama = a, paramb = b, n = 0, row.names = v)
pft("perennial", rbind(mk("SLA","norm",15,1), mk("leafC","norm",48,1), mk("leafGrowth","unif",0.5,1)))
pft("annual_crop", rbind(mk("SLA","norm",20,1), mk("leafC","norm",45,1), mk("leafGrowth","unif",0,0)))
pft("soil_only", mk("Vcmax","norm",60,5))
# leafGrowth draws of exactly 0 or 1 -> bare/plant differs by replicate within one site
pft("mixed_leafgrowth", rbind(mk("SLA","norm",15,1), mk("leafC","norm",48,1), mk("leafGrowth","binom",1,0.5)))
dd <- file.path(fix, "data")
write.csv(data.frame(Site_ID = sites$id, Site_Name = "", `Total_soilC_0-30cm` = c(5,6,7,8),
  `Std_soilC_0-30cm` = 0.5, check.names = FALSE), file.path(dd, "soilgrids_soilC_data.csv"), row.names = FALSE)
write.csv(data.frame(site.id = sites$id, sm.mean = c(25,30,20,28), sm.uncertainty = 3),
  file.path(dd, "sm.csv"), row.names = FALSE)
write.csv(data.frame(site_id = sites$id, LAI = c(2.5,1.8,0.4,2.2), SD = 0.3),
  file.path(dd, "LAI_bysite.csv"), row.names = FALSE)
write.csv(data.frame(site_id = sites$id, AGB_median_Mg_ha = c(40,12,3,35), AGB_sd = 4),
  file.path(dd, "aboveground_biomass_landtrendr.csv"), row.names = FALSE)
