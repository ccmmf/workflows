# Wood carbon for the IC files from the biomass map and the LAI based leaves.
#
# Sourced by workflow/02_ic_build.R and by the IC builds in
# examples/1b_statewide_woody and examples/2a_grass; tests in tests/.
#
# Arguments, one element per IC draw:
#   abvgrnd_carbon: aboveground C from the biomass map (kg C m-2), which the
#     IC build writes as AbvGrndWood.
#   leaf_carbon: leaf C implied by the LAI estimate (kg C m-2).
#
# The map is taken to include the canopy, so wood is the map's C left after
# the leaves and leaf plus wood equals the map.
#
# Where the leaves would take all of the map's C (leaf_carbon > 0 and
# leaf_carbon >= abvgrnd_carbon; in the V5.5 100 site builds, grass and
# woody_perennial starts where LandTrendr finds almost no biomass), that rule
# gives a plant with leaves and no wood. It has no roots either, because
# write.config.SIPNET sets plantWoodInit from wood and Sipnet takes the roots
# as fractions of it. Sipnet then counts the plant as dead, but its leaves
# still photosynthesize, and wood turnover on that carbon drives plantWoodC
# below zero on the first day, which stops the run.
#
# A canopy larger than the whole map means the map does not include it there,
# so in those draws the map's C is taken as the wood and the leaves keep the
# LAI based C. Leaf plus wood is then larger than the map, by the leaf C.
# The map draw is above zero in every vegetated draw (a truncated normal
# draw), so the wood is too.
# Keeping leaf plus wood equal to the map would need a split the data do not
# give: splitting it in the ratio of the two estimates makes wood
# map^2 / (leaf + map), which for small map draws falls below the 1e-6 g C m-2
# of wood and roots Sipnet needs to count a plant as alive, and those runs
# still stop.
#
# Every other draw is unchanged.
canopy_exceeds_map <- function(abvgrnd_carbon, leaf_carbon) {
  dplyr::coalesce(leaf_carbon > 0 & leaf_carbon >= abvgrnd_carbon, FALSE)
}

wood_carbon_from_map <- function(abvgrnd_carbon, leaf_carbon) {
  dplyr::if_else(
    canopy_exceeds_map(abvgrnd_carbon, leaf_carbon),
    abvgrnd_carbon,
    pmax(abvgrnd_carbon - leaf_carbon, 0)
  )
}
