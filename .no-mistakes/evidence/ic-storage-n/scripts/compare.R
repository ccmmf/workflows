# Compare base vs target IC files. Oracle for "bare": PFT design (sAnnual, sNoveg all bare;
# sPeren none) plus, per file, the intent's own SCC check: zero wood and zero LAI.
a <- commandArgs(TRUE); base <- a[1]; tgt <- a[2]
library(ncdf4)
files <- sort(list.files(base, "\\.nc$", recursive = TRUE))
stopifnot(identical(files, sort(list.files(tgt, "\\.nc$", recursive = TRUE))))
rows <- list(); n_vals <- 0; n_diff <- 0
for (f in files) {
  b <- nc_open(file.path(base, f)); t <- nc_open(file.path(tgt, f))
  bv <- names(b$var); tv <- names(t$var)
  for (v in bv) {
    n_vals <- n_vals + 1
    if (!identical(ncvar_get(b, v), ncvar_get(t, v)) || b$var[[v]]$units != t$var[[v]]$units) n_diff <- n_diff + 1
  }
  extra <- setdiff(tv, bv); missing <- setdiff(bv, tv)
  wood <- ncvar_get(t, "wood_carbon_content"); lai <- ncvar_get(t, "LAI")
  sn <- if ("plantStorageNInit" %in% tv) ncvar_get(t, "plantStorageNInit") else NA
  un <- if ("plantStorageNInit" %in% tv) t$var$plantStorageNInit$units else ""
  dimn <- if ("plantStorageNInit" %in% tv) paste(sapply(t$var$plantStorageNInit$dim, `[[`, "name"), collapse=",") else ""
  rows[[f]] <- data.frame(file = f, site = dirname(f), wood = signif(wood, 4), LAI = signif(lai, 4),
    bare_by_data = wood == 0 && lai == 0, extra_vars = paste(extra, collapse = ","),
    missing_vars = paste(missing, collapse = ","), storageN = sn, units = un, dims = dimn)
  nc_close(b); nc_close(t)
}
r <- do.call(rbind, rows); rownames(r) <- NULL
options(width = 200); print(r, row.names = FALSE)
cat("\nvariables in base files:", paste(names(nc_open(file.path(base, files[1]))$var), collapse = ", "), "\n")
cat("files:", length(files), " existing values compared:", n_vals, " differing:", n_diff, "\n")
bare_design <- r$site %in% c("sAnnual", "sNoveg") | (r$site == "sMixed" & r$bare_by_data)
cat("bare by data (wood==0 & LAI==0):", sum(r$bare_by_data), "\n")
cat("files with plantStorageNInit:", sum(r$extra_vars == "plantStorageNInit"), "\n")
cat("sPeren bare?", any(r$bare_by_data[r$site == "sPeren"]), "; sAnnual all bare?", all(r$bare_by_data[r$site == "sAnnual"]),
    "; sNoveg all bare?", all(r$bare_by_data[r$site == "sNoveg"]), "; sMixed bare/plant:", sum(r$bare_by_data[r$site=="sMixed"]), "/", sum(!r$bare_by_data[r$site=="sMixed"]), "\n")
checks <- c(
  no_existing_value_changed = n_diff == 0,
  no_var_removed = all(r$missing_vars == ""),
  design_matches_data = identical(bare_design, r$bare_by_data),
  every_bare_file_has_zero = all(r$extra_vars[r$bare_by_data] == "plantStorageNInit" & r$storageN[r$bare_by_data] == 0),
  no_plant_file_has_var = all(r$extra_vars[!r$bare_by_data] == ""),
  units_g_N_m2 = all(r$units[r$bare_by_data] == "g N m-2"),
  sMixed_has_both = any(r$bare_by_data[r$site=="sMixed"]) && any(!r$bare_by_data[r$site=="sMixed"])
)
print(checks); if (!all(checks)) quit(status = 1)
