# Drive PEcAn.SIPNET::write.config.SIPNET (whichever build is first on .libPaths())
# on base and target IC files; report plantStorageNInit and any other param differences.
a <- commandArgs(TRUE); fix <- a[1]; rev <- a[2]; label <- a[3]
suppressMessages(library(PEcAn.SIPNET))
cat(label, ": PEcAn.SIPNET from", system.file(package = "PEcAn.SIPNET"), " revision", rev, "\n")
PEcAn.logger::logger.setLevel("ERROR")
files <- c("sPeren/IC_site_sPeren_1.nc", "sMixed/IC_site_sMixed_4.nc",
           "sAnnual/IC_site_sAnnual_1.nc", "sNoveg/IC_site_sNoveg_1.nc", "sMixed/IC_site_sMixed_1.nc")
write_param <- function(ic, tag) {
  root <- file.path(fix, "writer_runs", label, tag); dir.create(root, recursive = TRUE, showWarnings = FALSE)
  settings <- list(
    host = list(name = "localhost", rundir = root, outdir = root),
    rundir = root, modeloutdir = root,
    model = list(revision = rev, binary = "sipnet"),
    run = list(start.date = "2016-01-01", end.date = "2016-12-31", site = list(id = "s", lat = 38.5, lon = -121.7, name = "s"),
               inputs = list(poolinitcond = list(path = ic), met = list(path = file.path(fix, "dummy.clim")))))
  dir.create(file.path(root, "run1"), showWarnings = FALSE)
  PEcAn.SIPNET::write.config.SIPNET(defaults = list(list(constants = list())), trait.values = list(veg = list(SLA = 15)),
    settings = settings, run.id = "run1")
  p <- utils::read.table(file.path(root, "run1", "sipnet.param"), stringsAsFactors = FALSE)
  setNames(p[[2]], p[[1]])
}
out <- list()
for (f in files) {
  pb <- write_param(file.path(fix, "IC_base", f), paste0("base_", basename(f)))
  pt <- write_param(file.path(fix, "IC_target", f), paste0("target_", basename(f)))
  diffs <- names(pt)[mapply(function(x, y) !identical(x, y), pb[names(pt)], pt)]
  sn <- function(p) if ("plantStorageNInit" %in% names(p)) p[["plantStorageNInit"]] else "(absent)"
  out[[f]] <- data.frame(ic_file = f, plantWoodInit_target = signif(as.numeric(pt[["plantWoodInit"]]), 4),
    laiInit_target = signif(as.numeric(pt[["laiInit"]]), 4),
    storageN_base_IC = sn(pb), storageN_target_IC = sn(pt),
    params_differing = if (length(diffs)) paste(diffs, collapse = ",") else "(none)")
}
r <- do.call(rbind, out); rownames(r) <- NULL; options(width = 200); print(r, row.names = FALSE)
