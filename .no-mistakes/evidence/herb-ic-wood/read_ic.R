# Independent oracle: read every written IC netCDF and tabulate its pools.
# Usage: Rscript read_ic.R <ic_outdir> <out_csv>
args <- commandArgs(trailingOnly = TRUE)
files <- list.files(args[[1]], pattern = "\\.nc$", recursive = TRUE, full.names = TRUE)
rows <- lapply(files, function(f) {
  nc <- ncdf4::nc_open(f); on.exit(ncdf4::nc_close(nc))
  g <- function(v) if (v %in% names(nc$var)) as.numeric(ncdf4::ncvar_get(nc, v)) else NA
  data.frame(file = sub(paste0("^", args[[1]], "/?"), "", f),
    site = basename(dirname(f)),
    AbvGrndWood = g("AbvGrndWood"), leaf = g("leaf_carbon_content"),
    wood = g("wood_carbon_content"), LAI = g("LAI"))
})
d <- do.call(rbind, rows)
write.csv(d, args[[2]], row.names = FALSE)
hit <- d$leaf > 0 & d$leaf >= d$AbvGrndWood
cat("IC files:", nrow(d), "\n")
cat("Independent count from IC files: leaf C > 0 and leaf C >= AbvGrndWood in",
  sum(hit), "of", nrow(d), "draws at", length(unique(d$site[hit])), "of",
  length(unique(d$site)), "sites\n")
cat("hits by site:\n"); print(table(factor(d$site, levels = sort(unique(d$site)))[hit]))
cat("hit draws with wood == AbvGrndWood:", sum(d$wood[hit] == d$AbvGrndWood[hit]), "of", sum(hit), "\n")
cat("non-hit draws with wood == max(AbvGrndWood - leaf, 0) (tol 1e-12):",
  sum(abs(d$wood[!hit] - pmax(d$AbvGrndWood[!hit] - d$leaf[!hit], 0)) < 1e-12), "of", sum(!hit), "\n")
cat("draws with wood <= 0 but leaf > 0:", sum(d$wood <= 0 & d$leaf > 0), "\n")
bare <- d$site == "siteD"
if (any(bare)) cat("bare annual siteD: max AbvGrndWood", max(d$AbvGrndWood[bare]),
  "max leaf", max(d$leaf[bare]), "max wood", max(d$wood[bare]), "\n")
