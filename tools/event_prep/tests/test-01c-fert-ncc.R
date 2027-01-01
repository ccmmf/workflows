# Run from the repository root:
#   Rscript -e 'testthat::test_dir("tools/event_prep/tests")'

event_prep_dir <- normalizePath(file.path(testthat::test_path(), ".."))

# Event rows for two target sites (2 and 4) and one site (9) that is not in
# site_info.csv, so the output also shows the site filter.
event_rows <- function(nh4, org_c) {
  data.frame(
    parcel_id = c(2L, 4L, 9L),
    date = as.Date(c("2016-04-01", "2016-05-01", "2016-06-01")),
    nh4_n_kg_m2 = nh4,
    no3_n_kg_m2 = 0,
    org_c_kg_m2 = org_c,
    org_n_kg_m2 = 0
  )
}

# Run 01c with whichever of the fert and NCC folders are given (NULL means a
# folder that does not exist) and return the Rscript log and output rows.
run_01c <- function(fert = NULL, ncc = NULL) {
  rscript <- file.path(R.home("bin"), "Rscript")
  testthat::skip_if_not(file.exists(rscript))
  for (pkg in c("arrow", "DBI", "duckdb", "glue", "optparse", "purrr", "withr")) {
    testthat::skip_if_not_installed(pkg)
  }

  d <- withr::local_tempdir(.local_envir = parent.frame())
  write.csv(data.frame(field_id = c(2, 4)), file.path(d, "site_info.csv"), row.names = FALSE)
  write_shard <- function(rows, sub) {
    dir.create(file.path(d, sub))
    arrow::write_parquet(rows, file.path(d, sub, "part-0.parquet"))
  }
  if (!is.null(fert)) write_shard(fert, "fert")
  if (!is.null(ncc)) write_shard(ncc, "ncc")

  out <- file.path(d, "clean")
  log <- suppressWarnings(system2(rscript, c(
    file.path(event_prep_dir, "01c-clean-fert-ncc.R"),
    paste0("--site_info_path=", file.path(d, "site_info.csv")),
    paste0("--fert_path=", file.path(d, "fert")),
    paste0("--ncc_path=", file.path(d, "ncc")),
    paste0("--outdir=", out)
  ), stdout = TRUE, stderr = TRUE))

  got <- NULL
  if (is.null(attr(log, "status"))) {
    got <- as.data.frame(arrow::open_dataset(file.path(out, "fertilization.parquet")))
    got <- got[order(got$site_id), ]
    got$event_member_id <- as.character(got$event_member_id)
    got$date <- as.character(got$date)
    for (col in c("nh4_n_kg_m2", "org_c_kg_m2")) got[[col]] <- as.numeric(got[[col]])
  }
  list(log = log, got = got)
}

test_that("01c writes fertilization events when there is no NCC folder", {
  fert <- event_rows(nh4 = c(0.001, 0.002, 0.003), org_c = 0)
  fert$ens_id <- "ens_002"
  res <- run_01c(fert = fert)
  expect_null(attr(res$log, "status"), label = paste(res$log, collapse = "\n"))
  expect_equal(res$got$site_id, c(2L, 4L))
  expect_equal(res$got$date, c("2016-04-01", "2016-05-01"))
  expect_equal(res$got$nh4_n_kg_m2, c(0.001, 0.002))
  expect_equal(res$got$event_member_id, c("ens_002", "ens_002"))
})

test_that("01c writes compost events when there is no fertilization folder", {
  # no ens_id column: 01c assigns every row to ens_001
  res <- run_01c(ncc = event_rows(nh4 = 0, org_c = c(0.1, 0.2, 0.3)))
  expect_null(attr(res$log, "status"), label = paste(res$log, collapse = "\n"))
  expect_equal(res$got$site_id, c(2L, 4L))
  expect_equal(res$got$date, c("2016-04-01", "2016-05-01"))
  expect_equal(res$got$org_c_kg_m2, c(0.1, 0.2))
  expect_equal(res$got$event_member_id, c("ens_001", "ens_001"))
})

test_that("01c combines fertilization and compost events when both exist", {
  fert <- event_rows(nh4 = c(0.001, 0.002, 0.003), org_c = 0)
  fert$ens_id <- "ens_002"
  res <- run_01c(fert = fert, ncc = event_rows(nh4 = 0, org_c = c(0.1, 0.2, 0.3)))
  expect_null(attr(res$log, "status"), label = paste(res$log, collapse = "\n"))
  got <- res$got[order(res$got$event_member_id, res$got$site_id), ]
  expect_equal(got$event_member_id, c("ens_001", "ens_001", "ens_002", "ens_002"))
  expect_equal(got$site_id, c(2L, 4L, 2L, 4L))
  expect_equal(got$org_c_kg_m2, c(0.1, 0.2, 0, 0))
  expect_equal(got$nh4_n_kg_m2, c(0, 0, 0.001, 0.002))
})

test_that("01c still stops when neither folder has parquet shards", {
  res <- run_01c()
  expect_false(is.null(attr(res$log, "status")))
  expect_match(paste(res$log, collapse = "\n"), "No fertilization or compost parquet shards found")
})
