# Usage: Rscript sipnet_run.R <ic_nc> <run_dir> <clim> <sipnet_binary> <pft>
a <- commandArgs(TRUE)
ic <- normalizePath(a[1]); rundir_root <- a[2]; clim <- normalizePath(a[3]); bin <- normalizePath(a[4])
traits <- list(grass = list(SLA = 20, leafC = 45, leafGrowth = 30, fracLeafFall = 0.1),
               woody = list(SLA = 12, leafC = 48, leafGrowth = 80))[a[5]]
dir.create(file.path(rundir_root, "run"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(rundir_root, "out", "r1"), recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(rundir_root, "run", "r1"), showWarnings = FALSE)
settings <- list(
  rundir = normalizePath(file.path(rundir_root, "run")),
  modeloutdir = normalizePath(file.path(rundir_root, "out")),
  host = list(name = "localhost"),
  model = list(binary = bin, revision = "41b008e1"),
  run = list(site = list(id = "s", lat = 38.54, lon = -121.87),
             start.date = "2016-01-01", end.date = "2017-12-31",
             inputs = list(met = list(path = clim), poolinitcond = list(path = ic))))
PEcAn.SIPNET::write.config.SIPNET(
  defaults = list(list(constants = list())), trait.values = traits,
  settings = settings, run.id = "r1")
p <- read.table(file.path(settings$rundir, "r1", "sipnet.param"))
cat("IC:", basename(ic), "\n")
for (k in c("plantWoodInit", "laiInit", "fineRootFrac", "coarseRootFrac")) cat(k, "=", p[p[,1]==k, 2], "\n")
