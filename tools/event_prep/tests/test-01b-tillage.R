# Run from the repository root:
#   Rscript -e 'testthat::test_dir("tools/event_prep/tests")'

event_prep_dir <- normalizePath(file.path(testthat::test_path(), ".."))

has_ndti_to_sipnet_tillage <- function() {
  requireNamespace("PEcAn.data.land", quietly = TRUE) &&
    "ndti_to_sipnet_tillage" %in% getNamespaceExports("PEcAn.data.land")
}

# Run 01b on two sites with the given tillage rows and return the tillage
# output, sorted by site, with the Rscript log as an attribute.
run_01b_tillage <- function(tillage) {
  rscript <- file.path(R.home("bin"), "Rscript")
  testthat::skip_if_not(file.exists(rscript))
  for (pkg in c("arrow", "dplyr", "optparse", "purrr")) testthat::skip_if_not_installed(pkg)

  d <- withr::local_tempdir(.local_envir = parent.frame())
  for (sub in c("harvest", "planting", "tillage", "phenology")) dir.create(file.path(d, sub))
  write.csv(data.frame(id = c(2, 4)), file.path(d, "site_info.csv"), row.names = FALSE)
  arrow::write_parquet(
    data.frame(
      event_type = "harvest", parcel_id = 2L, date = "2016-08-01",
      frac_above_removed_0to1 = 0.5, frac_below_removed_0to1 = 0,
      frac_above_to_litter_0to1 = 0.1, frac_below_to_litter_0to1 = 0
    ),
    file.path(d, "harvest", "assigned_year=2016_harvest.parquet")
  )
  arrow::write_parquet(
    data.frame(
      event_type = "planting", parcel_id = 2L, date = "2016-03-01", crop_code = "F16",
      leaf_c_kg_m2 = 0.01, wood_c_kg_m2 = 0, fine_root_c_kg_m2 = 0.005, coarse_root_c_kg_m2 = 0,
      leaf_n_kg_m2 = 0.0005, wood_n_kg_m2 = 0, fine_root_n_kg_m2 = 0.0002, coarse_root_n_kg_m2 = 0
    ),
    file.path(d, "planting", "assigned_year=2016_planting.parquet")
  )
  arrow::write_parquet(tillage, file.path(d, "tillage", "assigned_year=2016_tillage.parquet"))
  arrow::write_parquet(
    data.frame(parcel_id = 2L, leafonday = "2016-03-01", leafoffday = "2016-07-01"),
    file.path(d, "phenology", "assigned_year=2016_phenology.parquet")
  )

  out <- file.path(d, "clean")
  log <- system2(rscript, c(
    file.path(event_prep_dir, "01b-clean-other-events.R"),
    paste0("--site_info_path=", file.path(d, "site_info.csv")),
    paste0("--harvest_dir=", file.path(d, "harvest")),
    paste0("--planting_dir=", file.path(d, "planting")),
    paste0("--tillage_dir=", file.path(d, "tillage")),
    paste0("--pheno_dir=", file.path(d, "phenology")),
    paste0("--outdir=", out)
  ), stdout = TRUE, stderr = TRUE)
  testthat::expect_null(attr(log, "status"), label = paste(log, collapse = "\n"))

  got <- as.data.frame(arrow::read_parquet(file.path(out, "tillage.parquet")))
  got <- got[order(got$site_id), ]
  attr(got, "log") <- log
  got
}

test_that("01b keeps tillage_eff_0to1 from the input and does not convert NDTI", {
  # ndti_to_sipnet_tillage() maps a 10% and a 50% NDTI change to 0 and 0.5,
  # so these input values only survive if 01b leaves the column alone.
  # Where the function is missing (older PEcAn.data.land), 01b must run anyway.
  got <- run_01b_tillage(data.frame(
    event_type = "tillage", parcel_id = c(2L, 4L), date = "2016-02-01",
    ndti_pct_change = c(10, 50), tillage_eff_0to1 = c(0.1, 0.2)
  ))
  expect_equal(names(got), c("event_type", "site_id", "date", "tillage_eff_0to1"))
  expect_equal(got$site_id, c(2L, 4L))
  expect_equal(got$tillage_eff_0to1, c(0.1, 0.2))
})

test_that("01b converts NDTI when the input has no tillage_eff_0to1", {
  skip_if_not(has_ndti_to_sipnet_tillage(), "PEcAn.data.land::ndti_to_sipnet_tillage() not available")
  got <- run_01b_tillage(data.frame(
    event_type = "tillage", parcel_id = c(2L, 4L), date = "2016-02-01",
    ndti_pct_change = c(10, 50)
  ))
  expect_equal(got$site_id, c(2L, 4L))
  expect_equal(got$tillage_eff_0to1, PEcAn.data.land::ndti_to_sipnet_tillage(c(0.1, 0.5)))
  expect_equal(got$tillage_eff_0to1, c(0, 0.5))
})
