# Run from the repository root:
#   Rscript -e 'testthat::test_dir("tools/event_prep/tests")'

event_prep_dir <- normalizePath(file.path(testthat::test_path(), ".."))
source(file.path(event_prep_dir, "pair_event_members.R"))

test_that("members pair the same way whatever order the ids arrive in", {
  irr <- sprintf("irr_ens_%03d", 1:20)
  fert <- sprintf("ens_%03d", 1:20)
  set.seed(42)
  manifests <- lapply(1:10, function(i) {
    pair_event_members(
      list(fertilization = sample(fert), harvest = "_NO_EVENT_ENSEMBLE", irrigation = sample(irr)),
      "events"
    )
  })
  for (m in manifests[-1]) expect_identical(m, manifests[[1]])
  m <- manifests[[1]]
  expect_equal(m$ensemble_id, sprintf("ens_%03d", 1:20))
  expect_equal(m$json_path, file.path("events", sprintf("events_ens_%03d.json", 1:20)))
  expect_equal(m$irrigation, irr)
  expect_equal(m$fertilization, fert)
  expect_equal(m$harvest, rep("_NO_EVENT_ENSEMBLE", 20))
})

test_that("ids sort on their number, not as text", {
  ids <- c("ens_1000", "ens_999", "ens_10", "ens_2", "ens_001")
  m <- pair_event_members(list(irrigation = ids), "events")
  expect_equal(m$irrigation, c("ens_001", "ens_2", "ens_10", "ens_999", "ens_1000"))
})

test_that("members are matched on their number across event types", {
  m <- pair_event_members(
    list(
      fertilization = c("ens_004", "ens_001", "ens_003"),
      irrigation = c("irr_ens_003", "irr_ens_004", "irr_ens_001")
    ),
    "events"
  )
  expect_equal(m$ensemble_id, c("ens_001", "ens_002", "ens_003"))
  expect_equal(m$fertilization, c("ens_001", "ens_003", "ens_004"))
  expect_equal(m$irrigation, c("irr_ens_001", "irr_ens_003", "irr_ens_004"))
})

test_that("event types with different member numbers stop instead of pairing", {
  ens_ids <- list(
    fertilization = c("ens_001", "ens_003", "ens_004"),
    irrigation = c("irr_ens_001", "irr_ens_002", "irr_ens_004")
  )
  expect_error(
    pair_event_members(ens_ids, "events"),
    "fertilization lacks 2; irrigation lacks 3",
    fixed = TRUE
  )
  expect_error(
    pair_event_members(
      list(fertilization = sprintf("ens_%03d", 1:20), irrigation = sprintf("irr_ens_%03d", 1:10)),
      "events"
    ),
    "irrigation lacks 11, 12, 13, 14, 15, 16, 17, 18, 19, 20",
    fixed = TRUE
  )
})

test_that("ids without a member number or sharing one stop before pairing", {
  expect_error(
    pair_event_members(
      list(fertilization = c("ens_001", "ens_002"), irrigation = c("irr_ens_1", "irr_ens_001")),
      "events"
    ),
    "irr_ens_1, irr_ens_001 have no trailing member number or share one",
    fixed = TRUE
  )
  expect_error(
    pair_event_members(
      list(fertilization = c("ens_001", "ens_002"), irrigation = c("irr_ens_001", "default")),
      "events"
    ),
    "Cannot match irrigation members"
  )
})

test_that("an event type with one member is shared by every events member", {
  m <- pair_event_members(
    list(fertilization = sprintf("ens_%03d", 3:1), irrigation = "irr_ens_001"),
    "events"
  )
  expect_equal(m$fertilization, sprintf("ens_%03d", 1:3))
  expect_equal(m$irrigation, rep("irr_ens_001", 3))
})

test_that("rebuilding from the same inputs gives each member the same schedules", {
  skip_if_not_installed("callr")
  skip_if_not_installed("arrow")
  skip_if_not_installed("PEcAn.data.land")
  skip_if_not(
    exists("get_event_ensemble_ids", asNamespace("PEcAn.data.land")),
    paste0(
      "integration test skipped: installed PEcAn.data.land ",
      utils::packageVersion("PEcAn.data.land"),
      " has no get_event_ensemble_ids(), so the cleaners and the real ",
      "DuckDB read were not run"
    )
  )
  # Raw inputs shaped like the V5.5 shards: 20 members, several sites per shard
  raw <- withr::local_tempdir()
  sites <- 1000L + 1:24
  grid <- expand.grid(parcel_id = sites, m = 1:20, day = seq(0, 2900, by = 60))
  grid$date <- as.Date("2016-01-01") + grid$day
  irr <- data.frame(
    parcel_id = grid$parcel_id, ens_id = sprintf("irr_ens_%03d", grid$m),
    date = grid$date, amount_mm = grid$m + grid$day / 1e4, method = "canopy"
  )
  fert <- data.frame(
    parcel_id = grid$parcel_id, ens_id = sprintf("ens_%03d", grid$m),
    date = grid$date, nh4_n_kg_m2 = grid$m / 1e4, no3_n_kg_m2 = 0,
    org_c_kg_m2 = 0, org_n_kg_m2 = 0
  )
  ncc <- transform(fert, nh4_n_kg_m2 = 0, org_c_kg_m2 = grid$m / 1e3, date = date + 1)
  for (d in c("irr", "fert", "ncc")) dir.create(file.path(raw, d))
  for (s in 0:3) {
    shard <- grid$parcel_id %% 4 == s
    arrow::write_parquet(irr[shard, ], file.path(raw, "irr", sprintf("%d.parquet", s)))
    arrow::write_parquet(fert[shard, ], file.path(raw, "fert", sprintf("%d.parquet", s)))
    arrow::write_parquet(ncc[shard, ], file.path(raw, "ncc", sprintf("%d.parquet", s)))
  }
  site_info <- file.path(raw, "site_info.csv")
  write.csv(data.frame(id = sites, field_id = sites), site_info, row.names = FALSE)

  # The real cleaners write one hive partition per member
  clean <- file.path(raw, "clean")
  callr::rscript(
    file.path(event_prep_dir, "01a-clean-irrigation.R"),
    cmdargs = c(
      paste0("--irr_path=", file.path(raw, "irr")),
      paste0("--outdir=", clean),
      paste0("--site_info_path=", site_info)
    ),
    show = FALSE
  )
  callr::rscript(
    file.path(event_prep_dir, "01c-clean-fert-ncc.R"),
    cmdargs = c(
      paste0("--fert_path=", file.path(raw, "fert")),
      paste0("--ncc_path=", file.path(raw, "ncc")),
      paste0("--outdir=", clean),
      paste0("--site_info_path=", site_info)
    ),
    show = FALSE
  )

  # get_event_ensemble_ids() reads the partitions on all cores, which is what
  # reordered the members before they were sorted
  manifests <- lapply(1:10, function(i) {
    suppressMessages(PEcAn.data.land::get_event_ensemble_ids(parquet_dir = clean)) |>
      pair_event_members("events")
  })
  for (m in manifests[-1]) expect_identical(m, manifests[[1]])
  expect_equal(manifests[[1]]$irrigation, sprintf("irr_ens_%03d", 1:20))
  expect_equal(manifests[[1]]$fertilization, sprintf("ens_%03d", 1:20))
})
