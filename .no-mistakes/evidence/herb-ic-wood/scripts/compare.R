args <- commandArgs(TRUE); a <- args[1]; b <- args[2]
fa <- sort(list.files(a, recursive = TRUE, pattern = "\\.nc$"))
fb <- sort(list.files(b, recursive = TRUE, pattern = "\\.nc$"))
stopifnot(identical(fa, fb))
rd <- function(p) { nc <- ncdf4::nc_open(p); on.exit(ncdf4::nc_close(nc))
  sapply(names(nc$var), function(v) ncdf4::ncvar_get(nc, v)) }
rows <- lapply(fa, function(f) {
  va <- rd(file.path(a, f)); vb <- rd(file.path(b, f))
  stopifnot(identical(names(va), names(vb)))
  diffvars <- names(va)[!mapply(identical, va, vb)]
  data.frame(file = f,
    bytes_identical = unname(tools::md5sum(file.path(a, f)) == tools::md5sum(file.path(b, f))),
    changed_vars = paste(diffvars, collapse = ","),
    map_AbvGrndWood = va[["AbvGrndWood"]], leaf_C = va[["leaf_carbon_content"]],
    base_wood = va[["wood_carbon_content"]], target_wood = vb[["wood_carbon_content"]],
    LAI = vb[["LAI"]])
})
d <- do.call(rbind, rows)
d$site <- sub("/.*", "", d$file)
d$hit <- d$leaf_C > 0 & d$leaf_C >= d$map_AbvGrndWood
write.csv(d, args[3], row.names = FALSE)
cat("files:", nrow(d), " byte-identical:", sum(d$bytes_identical), " differ:", sum(!d$bytes_identical), "\n")
cat("vars changed in differing files:", unique(d$changed_vars[!d$bytes_identical]), "\n")
cat("differing files == draws where leaf C >= map C (leaf>0):", identical(!d$bytes_identical, d$hit), "\n")
cat("base wood in hit draws all 0:", all(d$base_wood[d$hit] == 0), "\n")
cat("target wood == AbvGrndWood in hit draws:", identical(d$target_wood[d$hit], d$map_AbvGrndWood[d$hit]), "\n")
cat("min target wood in hit draws (kg C m-2):", min(d$target_wood[d$hit]), "\n")
print(aggregate(cbind(hit, changed = !bytes_identical) ~ site, d, sum))
s <- d[d$site == "annual_crop", ]
cat("annual_crop: all wood 0 & leaf 0 & LAI 0 in both:", all(s$base_wood == 0 & s$target_wood == 0 & s$leaf_C == 0 & s$LAI == 0), "\n")
