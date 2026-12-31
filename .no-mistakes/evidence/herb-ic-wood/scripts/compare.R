# Compare IC netCDFs written by the base vs head example IC builds.
# Oracle (from the PR #89 / follow-up intent, not from the helper):
#   hit draw = leaf C > 0 and leaf C >= AbvGrndWood (map C)
#   head wood == map C in hit draws; base wood == 0 there
#   non-hit draws and every other variable: byte-identical values to base
args <- commandArgs(trailingOnly = TRUE)
base <- args[[1]]; head <- args[[2]]; label <- args[[3]]
read_ic <- function(dir) {
  fs <- sort(list.files(file.path(dir, "IC_files"), pattern = "\\.nc$", recursive = TRUE, full.names = TRUE))
  do.call(rbind, lapply(fs, function(f) {
    nc <- ncdf4::nc_open(f); on.exit(ncdf4::nc_close(nc))
    v <- sapply(names(nc$var), function(n) as.numeric(ncdf4::ncvar_get(nc, n)))
    data.frame(file = sub(".*/IC_files/", "", f), t(v), check.names = FALSE)
  }))
}
b <- read_ic(base); h <- read_ic(head)
stopifnot(identical(b$file, h$file), identical(names(b), names(h)))
vars <- setdiff(names(b), "file")
cat("==", label, ":", nrow(h), "IC files, variables:", paste(vars, collapse = ", "), "\n")
changed_vars <- vars[!vapply(vars, function(v) identical(b[[v]], h[[v]]), logical(1))]
cat("variables that differ base vs head:", if (length(changed_vars)) paste(changed_vars, collapse = ", ") else "<none>", "\n")
leaf <- h$leaf_carbon_content; map <- h$AbvGrndWood
hit <- !is.na(leaf) & !is.na(map) & leaf > 0 & leaf >= map
diff_draw <- !mapply(identical, b$wood_carbon_content, h$wood_carbon_content)
site <- sub("/.*", "", h$file)
print(data.frame(table(site, hit = ifelse(hit, "leaf>=map", "leaf<map/NA"))) |> subset(Freq > 0), row.names = FALSE)
checks <- c(
  only_wood_differs = identical(changed_vars, "wood_carbon_content") || length(changed_vars) == 0,
  some_draws_hit = any(hit),
  some_draws_not_hit = any(!hit),
  changed_draws_are_exactly_hit_draws = identical(diff_draw, hit),
  base_wood_zero_in_hit = all(b$wood_carbon_content[hit] == 0),
  head_wood_equals_map_in_hit = identical(h$wood_carbon_content[hit], map[hit]),
  head_wood_positive_in_hit = all(h$wood_carbon_content[hit] > 0),
  nonhit_wood_unchanged = identical(b$wood_carbon_content[!hit], h$wood_carbon_content[!hit]),
  leaf_unchanged = identical(b$leaf_carbon_content, h$leaf_carbon_content),
  map_unchanged = identical(b$AbvGrndWood, h$AbvGrndWood)
)
ex <- head(which(hit), 3)
cat("sample hit draws (file, leaf C, map C, base wood -> head wood):\n")
print(data.frame(file = h$file[ex], leaf = leaf[ex], map_C = map[ex], base_wood = b$wood_carbon_content[ex], head_wood = h$wood_carbon_content[ex]), row.names = FALSE)
ex2 <- head(which(!hit & !is.na(leaf)), 2)
cat("sample non-hit draws:\n")
print(data.frame(file = h$file[ex2], leaf = leaf[ex2], map_C = map[ex2], base_wood = b$wood_carbon_content[ex2], head_wood = h$wood_carbon_content[ex2]), row.names = FALSE)
im_b <- read.csv(file.path(base, "cache", "IC_means.csv")); im_h <- read.csv(file.path(head, "cache", "IC_means.csv"))
checks["IC_means_identical"] <- identical(im_b, im_h)
na_site <- site == "laiMissing"
if (any(na_site)) {
  cat("laiMissing site wood (base | head):", head(b$wood_carbon_content[na_site], 3), "|", head(h$wood_carbon_content[na_site], 3), "\n")
}
print(checks)
if (!all(checks)) { cat("RESULT: FAIL\n"); quit(status = 1) } else cat("RESULT: PASS\n")
