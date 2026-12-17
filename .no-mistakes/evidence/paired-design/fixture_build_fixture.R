# Builds a disposable two-site prepared run directory in the cwd
library(PEcAn.settings)
sites <- data.frame(id = c("328163", "26336"), lat = c(38.1, 36.6), lon = c(-121.5, -120.2), site.pft = "annual_crop")
n_ens <- 5; n_met <- 3; n_ic <- 3; n_ev <- 4
dir.create("data_raw/pfts/annual_crop", recursive = TRUE)
post.distns <- data.frame(distn = c("unif", "unif", "unif"), parama = c(10, 0.1, 0.5), paramb = c(30, 0.4, 2), n = NA,
  row.names = c("SLA", "growth_resp_factor", "leaf_turnover_rate"))
save(post.distns, file = "data_raw/pfts/annual_crop/post.distns.Rdata")
write.csv(data.frame(crop_code = "F1", pft = "annual_crop"), "pft_lookup.csv", row.names = FALSE)
for (s in sites$id) {
  dir.create(file.path("data/met", s), recursive = TRUE)
  dir.create(file.path("IC_files", s), recursive = TRUE)
  dir.create(file.path("data/crop_changes", s), recursive = TRUE)
  dir.create("data/events", recursive = TRUE, showWarnings = FALSE)
  for (n in seq_len(n_met)) writeLines(paste(s, n, "dummy clim"), file.path("data/met", s, sprintf("ERA5.%d.2016-01-01.2016-12-31.clim", n)))
  for (n in seq_len(n_ic)) {
    f <- file.path("IC_files", s, sprintf("IC_site_%s_%d.nc", s, n))
    dim <- ncdf4::ncdim_def("time", "days since 2016-01-01", 0)
    vars <- list(ncdf4::ncvar_def("TotSoilCarb", "kg m-2", dim), ncdf4::ncvar_def("LAI", "m2 m-2", dim))
    nc <- ncdf4::nc_create(f, vars)
    ncdf4::ncvar_put(nc, vars[[1]], 5 + n); ncdf4::ncvar_put(nc, vars[[2]], 0.5 * n)
    ncdf4::nc_close(nc)
  }
  for (n in seq_len(n_ev)) {
    writeLines(c(sprintf("2016 %d irrig %.1f 1", c(120, 150, 180), 2 + n), sprintf("2016 %d till 0.1", 100 + n)),
      file.path("data/events", sprintf("events_%s_%d.in", s, n)))
    writeLines("site_id,date,crop_code", file.path("data/crop_changes", s, sprintf("crop_changes_%s_%d.csv", s, n)))
  }
}
tmpl <- readLines(file.path(Sys.getenv("REPO"), "examples/3_rowcrop/template.xml"))
tmpl <- gsub("<!--[^>]*-->", "", tmpl); tmpl <- tmpl[!grepl("<prerun>|<binary>parallel|<qstat>", tmpl)]
writeLines(tmpl, "template.xml")
settings <- read.settings("template.xml") |> setDates("2016-01-01", "2016-12-31")
settings$ensemble$size <- n_ens
settings$pfts <- list(pft = list(name = "annual_crop", posterior.files = "data_raw/pfts/annual_crop/post.distns.Rdata", outdir = "output/pfts/annual_crop"))
settings <- settings |>
  createMultiSiteSettings(sites) |>
  setEnsemblePaths(n_reps = n_met, input_type = "met", path = "data/met", d1 = "2016-01-01", d2 = "2016-12-31",
    path_template = "{path}/{id}/ERA5.{n}.{d1}.{d2}.clim") |>
  setEnsemblePaths(n_reps = n_ic, input_type = "poolinitcond", path = "IC_files", path_template = "{path}/{id}/IC_site_{id}_{n}.nc") |>
  setEnsemblePaths(n_reps = n_ev, input_type = "events", path = "data/events", path_template = "{path}/events_{id}_{n}.in") |>
  setEnsemblePaths(n_reps = n_ev, input_type = "crop_changes", path = "data/crop_changes", path_template = "{path}/{id}/crop_changes_{id}_{n}.csv")
write.settings(settings, outputfile = "settings.xml", outputdir = ".")
