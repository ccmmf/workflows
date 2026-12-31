# Run from the repository root:
#   Rscript -e 'testthat::test_dir("tools/event_prep/tests")'

event_prep_dir <- normalizePath(file.path(testthat::test_path(), ".."))
source(file.path(event_prep_dir, "combine_same_day_harvests.R"))

harv <- function(site_id, date, ra, rb, ta, tb) {
  data.frame(
    event_type = "harvest",
    site_id = as.integer(site_id),
    date = as.Date(date),
    frac_above_removed_0to1 = ra,
    frac_below_removed_0to1 = rb,
    frac_above_to_litter_0to1 = ta,
    frac_below_to_litter_0to1 = tb
  )
}
fracs <- function(x) unname(unlist(x[1, harvest_fraction_cols]))

test_that("a cut and a stand termination on one day become one harvest", {
  # V5.5 site 107465, 2016-04-15: P3 routine cut, then P3 stand termination
  x <- rbind(harv(107465, "2016-04-15", 0.274, 0, 0, 0), harv(107465, "2016-04-15", 0, 0, 1, 1))
  out <- suppressMessages(combine_same_day_harvests(x))
  expect_equal(nrow(out), 1)
  expect_equal(fracs(out), c(0.274, 0, 0.726, 1))
  # whole stand accounted for, nothing over 1
  expect_equal(out$frac_above_removed_0to1 + out$frac_above_to_litter_0to1, 1)
  expect_equal(out$frac_below_removed_0to1 + out$frac_below_to_litter_0to1, 1)
  expect_message(combine_same_day_harvests(x), "Combined 2 harvest rows on 1 site-date")
})

test_that("the result does not depend on row order", {
  a <- harv(1, "2019-04-25", 0.2061, 0, 0.1335, 0) # V** cut, part to litter
  b <- harv(1, "2019-04-25", 0.715, 0.9608, 0.285, 0.0392) # V** removal
  ab <- suppressMessages(combine_same_day_harvests(rbind(a, b)))
  ba <- suppressMessages(combine_same_day_harvests(rbind(b, a)))
  expect_equal(ab, ba)
  left <- 1 - 0.2061 - 0.1335
  # written at 4 decimals: 0.678286 and 0.321714 above
  expect_equal(fracs(ab), round(c(0.2061 + left * 0.715, 0.9608, 0.1335 + left * 0.285, 0.0392), 4))
  expect_equal(sum(fracs(ab)[c(1, 3)]), 1)
})

test_that("inventory rows a hair over 1 pass and come back to exactly 1", {
  # V5.5 woody removal at site 285241, 2019-11-17: below ground adds to 1.00002
  v <- harv(285241, "2019-11-17", 0.715, 0.9608, 0.285, 0.03922)
  expect_silent(out <- combine_same_day_harvests(v))
  expect_equal(fracs(out), c(0.715, 0.9608, 0.285, 0.0392))
  expect_lte(out$frac_below_removed_0to1 + out$frac_below_to_litter_0to1, 1)
  # with a cut on the same day the combined row comes back to exactly 1
  out <- suppressMessages(combine_same_day_harvests(rbind(v, harv(285241, "2019-11-17", 0.2061, 0, 0.1335, 0))))
  expect_equal(fracs(out), c(0.6783, 0.9608, 0.3217, 0.0392))
  expect_lte(out$frac_below_removed_0to1 + out$frac_below_to_litter_0to1, 1)
  # a removal a hair over the whole pool counts as the whole pool, nothing goes negative
  out <- suppressMessages(combine_same_day_harvests(rbind(harv(1, "2019-11-17", 1.00008, 0, 0, 0), harv(1, "2019-11-17", 0.2, 0, 0, 0))))
  expect_equal(fracs(out), c(1, 0, 0, 0))
})

test_that("a single row within the tolerance never adds above 1 once written to JSON", {
  skip_if_not_installed("jsonlite")
  # SIPNET stops when removed + transferred > 1 for either pool, compared
  # exactly on the parsed numbers (src/sipnet/events.c). 0.50004 + 0.50006 is
  # within 1e-4 of 1, but the 4 decimal events JSON writes it as 0.5 + 0.5001.
  x <- harv(1, "2018-07-01", 0.50004, 0, 0.50006, 0)
  expect_silent(out <- combine_same_day_harvests(x))
  expect_equal(fracs(out), c(0.5, 0, 0.5, 0))

  # Rows alone on their day, each pool adding to between 1 - 1e-4 and 1 + 9e-5
  set.seed(7)
  n <- 500
  ra <- round(stats::runif(n), 5)
  rb <- round(stats::runif(n), 5)
  x <- harv(seq_len(n), "2018-07-01", ra, rb,
    pmax(0, 1 + stats::runif(n, -1e-4, 9e-5) - ra),
    pmax(0, 1 + stats::runif(n, -1e-4, 9e-5) - rb)
  )
  out <- combine_same_day_harvests(x)
  expect_equal(nrow(out), n)
  # written as event_parquet_to_json() writes it (4 decimals) and at full precision
  for (digits in list(4, NA)) {
    back <- jsonlite::fromJSON(jsonlite::toJSON(out[harvest_fraction_cols], digits = digits))
    expect_true(all(back$frac_above_removed_0to1 + back$frac_above_to_litter_0to1 <= 1))
    expect_true(all(back$frac_below_removed_0to1 + back$frac_below_to_litter_0to1 <= 1))
  }
  # and each fraction moves by no more than the rounding and the cap at 1
  expect_true(all(abs(as.matrix(out[harvest_fraction_cols]) - as.matrix(x[harvest_fraction_cols])) <= 1.5e-4))
})

test_that("two partial cuts compound instead of adding", {
  x <- rbind(harv(1, "2019-01-10", 0.744, 0, 0, 0), harv(1, "2019-01-10", 0.6, 0, 0, 0))
  out <- suppressMessages(combine_same_day_harvests(x))
  expect_equal(fracs(out), c(1 - (1 - 0.744) * (1 - 0.6), 0, 0, 0))
})

test_that("removed plus transferred is 1 minus the product of what each row leaves", {
  set.seed(42)
  for (k in 1:50) {
    n <- sample(2:4, 1)
    r <- matrix(stats::runif(4 * n), n)
    r[, 1:2] <- r[, 1:2] * stats::runif(n) # removal share of each pool
    r[, 3:4] <- (1 - r[, 1:2]) * r[, 3:4] # transfer of what is left, so each row is valid
    x <- do.call(rbind, lapply(seq_len(n), \(i) harv(9, "2020-02-21", r[i, 1], r[i, 2], r[i, 3], r[i, 4])))
    out <- suppressMessages(combine_same_day_harvests(x))
    expect_equal(nrow(out), 1)
    above <- out$frac_above_removed_0to1 + out$frac_above_to_litter_0to1
    below <- out$frac_below_removed_0to1 + out$frac_below_to_litter_0to1
    expect_equal(above, round(1 - prod(1 - r[, 1] - r[, 3]), 4))
    expect_equal(below, round(1 - prod(1 - r[, 2] - r[, 4]), 4))
    # applied in order of decreasing above ground removal (none of these rows ends the stand)
    o <- r[order(-r[, 1]), , drop = FALSE]
    expect_equal(fracs(out)[1], round(sum(o[, 1] * cumprod(c(1, 1 - o[, 1] - o[, 3]))[seq_len(n)]), 4))
    # 4 decimals, as the events JSON writes them, and never over 1 after that rounding
    expect_equal(fracs(out), round(fracs(out), 4))
    expect_true(above <= 1 && below <= 1)
    expect_true(all(fracs(out) >= 0))
  }
})

test_that("rows alone on their day, other sites and other days are untouched", {
  x <- rbind(
    harv(2, "2017-06-26", 0.0996, 0, 0, 0),
    harv(1, "2016-04-15", 0, 0, 1, 1),
    harv(1, "2016-04-15", 0.274, 0, 0, 0),
    harv(1, "2016-04-16", 0.274, 0, 0, 0),
    harv(2, "2016-04-15", 0.274, 0, 0, 0)
  )
  out <- suppressMessages(combine_same_day_harvests(x))
  expect_equal(nrow(out), 4)
  expect_equal(out$site_id, c(1L, 1L, 2L, 2L))
  expect_equal(format(out$date), c("2016-04-15", "2016-04-16", "2016-04-15", "2017-06-26"))
  expect_equal(fracs(out[2, ]), c(0.274, 0, 0, 0))
  expect_equal(fracs(out[3, ]), c(0.274, 0, 0, 0))
  expect_equal(fracs(out[4, ]), c(0.0996, 0, 0, 0))
  expect_equal(out$event_type, rep("harvest", 4))
  # no same-day rows: returned as given, no message
  expect_silent(single <- combine_same_day_harvests(x[c(1, 4), ]))
  expect_equal(nrow(single), 2)
})

test_that("two terminating rows warn and still stay within the pool", {
  x <- rbind(harv(5, "2018-12-31", 0.46, 0, 0.54, 1), harv(5, "2018-12-31", 0.715, 0, 0.285, 1))
  expect_warning(out <- suppressMessages(combine_same_day_harvests(x)), "more than one terminating")
  expect_equal(fracs(out), c(0.715, 0, 0.285, 1))
})

test_that("many double terminations give a count and a few examples, not a cut off list", {
  # the older v2.0 statewide harvest has about 1,019 such site dates; R cuts a
  # warning off at 1000 characters (options("warning.length"))
  n <- 1019
  x <- rbind(
    harv(seq_len(n), "2018-12-31", 0.46, 0, 0.54, 1),
    harv(seq_len(n), "2018-12-31", 0.715, 0, 0.285, 1)
  )
  w <- testthat::capture_warnings(out <- suppressMessages(combine_same_day_harvests(x)))
  expect_length(w, 1)
  expect_match(w, "^1019 site-date\\(s\\) have more than one terminating harvest")
  expect_no_match(w, "truncated")
  expect_lt(nchar(w), 300)
  examples <- strsplit(sub("^.*: ", "", w), ", ")[[1]]
  expect_equal(examples, paste(1:5, "2018-12-31"))
  # every site date still keeps the larger removal
  expect_equal(nrow(out), n)
  expect_true(all(out$frac_above_removed_0to1 == 0.715 & out$frac_above_to_litter_0to1 == 0.285))
})

test_that("invalid rows stop instead of being clipped", {
  expect_error(combine_same_day_harvests(harv(1, "2016-01-01", 0.8, 0, 0.3, 0)), "more\\s+than the whole pool")
  expect_error(combine_same_day_harvests(harv(1, "2016-01-01", 0.5, 0, 0.5002, 0)), "more\\s+than the whole pool")
  expect_error(combine_same_day_harvests(harv(1, "2016-01-01", NA, 0, 0, 0)), "missing or negative")
  expect_error(combine_same_day_harvests(harv(1, "2016-01-01", 0.5, 0, -0.00005, 0)), "missing or negative")
  expect_error(combine_same_day_harvests(data.frame(site_id = 1, date = Sys.Date())), "lacks column")
})

test_that("01b writes one combined harvest and SIPNET gets one harv line", {
  rscript <- file.path(R.home("bin"), "Rscript")
  skip_if_not(file.exists(rscript))
  skip_if_not_installed("arrow")
  skip_if_not_installed("optparse")
  # Until the tillage column check fix (ccmmf/workflows#87) is merged, 01b
  # calls PEcAn.data.land::ndti_to_sipnet_tillage() on every run, because its
  # colnames() check is NULL on an arrow query, so it fails where that function
  # is missing (older PEcAn.data.land). Drop this skip once #87 is in.
  skip_if_not(
    requireNamespace("PEcAn.data.land", quietly = TRUE) &&
      "ndti_to_sipnet_tillage" %in% getNamespaceExports("PEcAn.data.land"),
    paste(
      "PEcAn.data.land::ndti_to_sipnet_tillage() not available;",
      "01b needs it on every run until ccmmf/workflows#87 is merged"
    )
  )
  d <- withr::local_tempdir()
  for (sub in c("harvest", "planting", "tillage", "phenology")) dir.create(file.path(d, sub))
  write.csv(data.frame(id = c(107465, 2)), file.path(d, "site_info.csv"), row.names = FALSE)
  h <- rbind(
    harv(107465, "2016-04-15", 0.274, 0, 0, 0), harv(107465, "2016-04-15", 0, 0, 1, 1),
    harv(107465, "2017-06-26", 0.0996, 0, 0, 0), harv(2, "2016-04-15", 0.274, 0, 0, 0),
    harv(3, "2016-04-15", 0.274, 0, 0, 0)
  )
  names(h)[names(h) == "site_id"] <- "parcel_id"
  h$date <- format(h$date)
  arrow::write_parquet(h, file.path(d, "harvest", "assigned_year=2016_harvest.parquet"))
  arrow::write_parquet(
    data.frame(
      event_type = "planting", parcel_id = 2L, date = "2016-03-01", crop_code = "F16",
      leaf_c_kg_m2 = 0.01, wood_c_kg_m2 = 0, fine_root_c_kg_m2 = 0.005, coarse_root_c_kg_m2 = 0,
      leaf_n_kg_m2 = 0.0005, wood_n_kg_m2 = 0, fine_root_n_kg_m2 = 0.0002, coarse_root_n_kg_m2 = 0
    ),
    file.path(d, "planting", "assigned_year=2016_planting.parquet")
  )
  arrow::write_parquet(
    data.frame(event_type = "tillage", parcel_id = 2L, date = "2016-02-01", ndti_pct_change = 10, tillage_eff_0to1 = 0.1),
    file.path(d, "tillage", "assigned_year=2016_tillage.parquet")
  )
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
  expect_null(attr(log, "status"), label = paste(log, collapse = "\n"))
  expect_true(any(grepl("Combined 2 harvest rows on 1 site-date", log)))

  got <- as.data.frame(arrow::read_parquet(file.path(out, "harvest.parquet")))
  expect_equal(nrow(got), 3) # site 3 is not in site_info
  day <- got[got$site_id == 107465 & got$date == as.Date("2016-04-15"), ]
  expect_equal(nrow(day), 1)
  expect_equal(fracs(day), c(0.274, 0, 0.726, 1))

  # Write the events JSON the way 02-events-to-json-and-sipnet.R does, check it
  # against the PEcAn events schema, then convert it to the SIPNET events file.
  skip_if_not_installed("PEcAn.SIPNET")
  skip_if_not_installed("jsonvalidate")
  skip_if_not_installed("duckdb")
  skip_if_not(
    "event_parquet_to_json" %in% getNamespaceExports("PEcAn.data.land"),
    "PEcAn.data.land::event_parquet_to_json() not available"
  )
  paths <- c(harvest = file.path(out, "harvest.parquet"))
  json <- file.path(d, "events.json")
  manifest <- data.frame(
    ensemble_id = "ens_001", json_path = json,
    harvest = PEcAn.data.land::get_event_ensemble_ids(paths)$harvest
  )
  # capture.output only takes the progress bar; the function does not validate
  utils::capture.output(suppressMessages(PEcAn.data.land::event_parquet_to_json(
    event_paths = paths, events_ensemble_manifest = manifest, site_ids = 107465L
  )))
  expect_true(PEcAn.data.land::validate_events_json(json))
  PEcAn.SIPNET::write.events.SIPNET(json, file.path(d, "sipnet"))
  lines <- readLines(file.path(d, "sipnet", "events-107465.in"))
  expect_equal(trimws(gsub("\\s+", " ", lines)), c("2016 106 harv 0.274 0 0.726 1", "2017 177 harv 0.0996 0 0 0"))
})
