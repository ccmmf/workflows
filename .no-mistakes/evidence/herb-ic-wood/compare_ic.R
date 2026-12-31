# Compare two IC output dirs file by file: bytes, then per-variable values.
a <- commandArgs(trailingOnly = TRUE)[[1]]; b <- commandArgs(trailingOnly = TRUE)[[2]]
fa <- sort(list.files(a, pattern = "\\.nc$", recursive = TRUE))
fb <- sort(list.files(b, pattern = "\\.nc$", recursive = TRUE))
stopifnot(identical(fa, fb))
rd <- function(f) { nc <- ncdf4::nc_open(f); on.exit(ncdf4::nc_close(nc))
  sapply(names(nc$var), function(v) as.numeric(ncdf4::ncvar_get(nc, v))) }
byte_same <- 0; changed <- character(); vars_changed <- character(); hit_ok <- 0; hit_n <- 0
for (f in fa) {
  pa <- file.path(a, f); pb <- file.path(b, f)
  same <- identical(readBin(pa, "raw", file.size(pa)), readBin(pb, "raw", file.size(pb)))
  if (same) { byte_same <- byte_same + 1 }
  va <- rd(pa); vb <- rd(pb)
  stopifnot(identical(names(va), names(vb)))
  diffv <- names(va)[va != vb]
  if (length(diffv)) {
    changed <- c(changed, f); vars_changed <- c(vars_changed, diffv)
    # in the b output, a changed draw must be a leaf >= map draw with wood = map C,
    # and in the a (base) output it must have had zero wood under the leaves
    hit_n <- hit_n + 1
    if (vb[["leaf_carbon_content"]] > 0 && vb[["leaf_carbon_content"]] >= vb[["AbvGrndWood"]] &&
        vb[["wood_carbon_content"]] == vb[["AbvGrndWood"]] && va[["wood_carbon_content"]] == 0) hit_ok <- hit_ok + 1
  }
}
cat(sprintf("%s vs %s: %d IC files, %d byte-identical, %d with changed values\n", a, b, length(fa), byte_same, length(changed)))
cat("variables that changed:", if (length(vars_changed)) paste(unique(vars_changed), collapse = ", ") else "none", "\n")
cat("changed files that are leaf>=map draws, base wood 0 -> head wood = map C:", hit_ok, "of", hit_n, "\n")
