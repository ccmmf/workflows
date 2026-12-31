# Writes synthetic event parquet shards for driving 01c-clean-fert-ncc.R.
# Usage: Rscript make-fixtures.R <root>
# Creates <root>/site_info.csv (field_id 2, 4) and shard folders:
#   fert_ens   fert rows with ens_id = ens_002 (nh4 only)
#   fert_noens fert rows without ens_id (nh4 only)
#   ncc_noens  compost rows without ens_id (org_c only)
#   ncc_ens    compost rows with ens_id = ens_003 (org_c only)
#   ncc_empty  folder that exists but holds no parquet shards
# Site 9 is not in site_info.csv, so it must be filtered out of any output.
root <- commandArgs(trailingOnly = TRUE)[1]
dir.create(root, recursive = TRUE, showWarnings = FALSE)
write.csv(data.frame(field_id = c(2, 4)), file.path(root, "site_info.csv"), row.names = FALSE)
rows <- function(nh4, org_c, org_n = 0) data.frame(
  parcel_id = c(2L, 4L, 9L),
  date = as.Date(c("2016-04-01", "2016-05-01", "2016-06-01")),
  nh4_n_kg_m2 = nh4, no3_n_kg_m2 = 0, org_c_kg_m2 = org_c, org_n_kg_m2 = org_n
)
shard <- function(df, sub) {
  dir.create(file.path(root, sub), showWarnings = FALSE)
  arrow::write_parquet(df, file.path(root, sub, "part-0.parquet"))
}
f <- rows(nh4 = c(0.001, 0.002, 0.003), org_c = 0)
shard(f, "fert_noens")
f$ens_id <- "ens_002"
shard(f, "fert_ens")
n <- rows(nh4 = 0, org_c = c(0.1, 0.2, 0.3), org_n = c(0.01, 0.02, 0.03))
shard(n, "ncc_noens")
n$ens_id <- "ens_003"
shard(n, "ncc_ens")
dir.create(file.path(root, "ncc_empty"), showWarnings = FALSE)
cat("fixtures written under", root, "\n")
