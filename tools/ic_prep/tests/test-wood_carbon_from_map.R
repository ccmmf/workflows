# Run from the repository root:
#   Rscript -e 'testthat::test_dir("tools/ic_prep/tests")'

ic_prep_dir <- normalizePath(file.path(testthat::test_path(), ".."))
source(file.path(ic_prep_dir, "wood_carbon_from_map.R"))

# All C in kg C m-2.
# The rule before this change: wood is the map's C left after the leaves.
leftover_wood <- function(abvgrnd_carbon, leaf_carbon) {
  pmax(abvgrnd_carbon - leaf_carbon, 0)
}

# Sipnet's starting pools as write.config.SIPNET sets them: plantWoodInit is
# wood / (1 - fineRootFrac - coarseRootFrac), and Sipnet starts aboveground
# wood, fine roots and coarse roots as fractions of it. Fractions are the
# Sipnet defaults used in the V5.5 runs. In g C m-2.
sipnet_start <- function(wood, fine_root_frac = 0.2, coarse_root_frac = 0.2) {
  plant_wood_init <- wood * 1000 / (1 - fine_root_frac - coarse_root_frac)
  list(
    wood = (1 - fine_root_frac - coarse_root_frac) * plant_wood_init,
    roots = (fine_root_frac + coarse_root_frac) * plant_wood_init
  )
}
# Sipnet counts a plant as alive when wood and roots exceed TINY (1e-6 g C m-2)
sipnet_alive <- function(wood) {
  s <- sipnet_start(wood)
  s$wood > 1e-6 & s$roots > 1e-6
}

test_that("leaves heavier than the map get the map's C as wood", {
  # V5.5 grass site 299613, member 008: map 2.5 g C m-2 under 40 g C m-2 of
  # LAI based leaves; the old rule gave plantWoodInit 0 and the run stopped
  map_c <- 0.0025109
  leaf <- 0.0400652
  expect_true(canopy_exceeds_map(map_c, leaf))
  expect_equal(leftover_wood(map_c, leaf), 0)
  wood <- wood_carbon_from_map(map_c, leaf)
  expect_identical(wood, map_c)
  expect_true(sipnet_alive(wood))
  expect_equal(sipnet_start(wood)$roots, map_c * 1000 * 0.4 / 0.6)
})

test_that("leaves exactly equal to the map also get it as wood", {
  expect_true(canopy_exceeds_map(0.02, 0.02))
  expect_identical(wood_carbon_from_map(0.02, 0.02), 0.02)
})

test_that("the smallest map draws still give a plant Sipnet counts as alive", {
  # smallest map C among the 2566 changed draws in two V5.5 100 site builds
  # (site 535040, woody_perennial), under 29 g C m-2 of leaves
  map_c <- 1.36574e-06
  leaf <- 0.0291600
  wood <- wood_carbon_from_map(map_c, leaf)
  expect_identical(wood, map_c)
  expect_true(sipnet_alive(wood))
  # splitting the map in the ratio leaf : map would not
  split_wood <- map_c^2 / (leaf + map_c)
  expect_false(sipnet_alive(split_wood))
})

test_that("leaves lighter than the map are left as before", {
  map_c <- c(0.135, 0.5, 0.0081)
  leaf <- c(0.011, 0.04, 0.008)
  expect_false(any(canopy_exceeds_map(map_c, leaf)))
  wood <- wood_carbon_from_map(map_c, leaf)
  expect_identical(wood, leftover_wood(map_c, leaf))
  expect_equal(leaf + wood, map_c)
})

test_that("a bare start stays bare", {
  # force_zero_agb draws (annual crops) come in with no biomass and no leaves
  expect_false(canopy_exceeds_map(0, 0))
  expect_identical(wood_carbon_from_map(0, 0), 0)
})

test_that("missing values pass through as before", {
  # no map value: wood stays missing
  expect_false(canopy_exceeds_map(NA_real_, 0.03))
  expect_identical(wood_carbon_from_map(NA_real_, 0.03), NA_real_)
  # a map draw from a zero sd is NaN
  expect_false(canopy_exceeds_map(NaN, 0.03))
  expect_true(is.nan(wood_carbon_from_map(NaN, 0.03)))
})

test_that("only the draws whose leaves reach the map change", {
  map_c <- c(0.135, 0.0025109, 0.5, 0.0001, 0, 0.02)
  leaf <- c(0.011, 0.0400652, 0.04, 0.013, 0, 0.02)
  hit <- c(FALSE, TRUE, FALSE, TRUE, FALSE, TRUE)
  expect_identical(canopy_exceeds_map(map_c, leaf), hit)
  wood <- wood_carbon_from_map(map_c, leaf)
  expect_identical(wood[!hit], leftover_wood(map_c, leaf)[!hit])
  expect_identical(wood[hit], map_c[hit])
  # every draw with leaves now starts with living wood and roots
  expect_true(all(sipnet_alive(wood[leaf > 0])))
  # leaf plus wood: the map where leaves fit, map plus leaves where not
  expect_equal(leaf + wood, ifelse(hit, map_c + leaf, map_c))
})

test_that("inside a grouped mutate it sets wood per draw", {
  # as called in workflow/02_ic_build.R
  ic <- dplyr::tibble(
    site_id = c("a", "a", "b"),
    replicate = c(1L, 2L, 1L),
    AbvGrndWood = c(0.008, 0.135, 0.3),
    leaf_carbon_content = c(0.034, 0.011, 0.09)
  ) |>
    dplyr::group_by(site_id) |>
    dplyr::mutate(
      wood_carbon_content = wood_carbon_from_map(
        AbvGrndWood, leaf_carbon_content
      )
    )
  expect_equal(ic$wood_carbon_content, c(0.008, 0.124, 0.21))
})
