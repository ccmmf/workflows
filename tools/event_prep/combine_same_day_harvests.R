# Combine harvest rows that fall on the same site and date into one harvest.
#
# SIPNET applies every harvest of a day to the pools as they stood at the start
# of that day and adds the fractions (src/sipnet/events.c, processEventsForCarbon
# and processEventsForNitrogen). The management inventory can put two harvests
# on one day: a routine cut and the termination of the stand on the same date
# (the inventory's harvest builder keeps a cut on the termination date). Given
# as two lines, a 0.274 cut and a termination that sends everything to litter
# add up to 1.274 of the above ground pool. SIPNET after v2.2.0 stops on that;
# v2.2.0 ran it and took more biomass out of the plant than it held.
#
# The rows are meant to happen one after the other, so they are applied in
# sequence: each row acts on what the rows before it left. For removed and
# transferred fractions r_i and t_i of one pool (above or below ground),
#   removed     = sum_i r_i * prod_{j < i} (1 - r_j - t_j)
#   transferred = sum_i t_i * prod_{j < i} (1 - r_j - t_j)
# so removed + transferred = 1 - prod_i (1 - r_i - t_i). That stays at or below 1
# and all biomass is accounted for. A routine cut (0.274 0 0 0) followed by a
# termination (0 0 1 1) becomes 0.274 0 0.726 1: the cut is exported and the
# rest of the stand goes to litter and soil.
#
# Order within a day: rows that leave biomass standing come first and rows
# that end the stand (removed + transferred = 1 above and below) come last,
# matching the inventory's rule that termination kills the stand left after
# the last cut. Ties are broken on the fractions themselves (larger removal
# first), so the result does not depend on the order in which rows were read.
# Two terminating rows on one day are ambiguous (two different crops ending on
# the same date): the first in that order wins, the others act on nothing, and
# a warning gives how many site dates this happened on and the first few.
#
# Precision: PEcAn.data.land::event_parquet_to_json() writes the events JSON
# with jsonlite's default of 4 decimals. The V5.5 inventory has rows whose
# fractions add to slightly more than 1 at full precision (woody removal
# 0.9608 + 0.03922 = 1.00002 below ground), which that rounding brings back to
# 1. Sums within 1e-4 of 1 therefore count as 1. Every row, combined or alone on
# its day, is written at 4 decimals, with the transferred part taken as the
# rounded total (at most 1) minus the rounded removal. Rounding each fraction
# separately could push a sum over 1: a row of 0.50004 removed and 0.50006 to
# litter is within the tolerance, but the JSON writer would give 0.5 and 0.5001,
# which SIPNET rejects. Written this way the fractions of a pool never add to
# more than 1, whether the JSON keeps 4 decimals or full precision.

harvest_fraction_cols <- c(
  "frac_above_removed_0to1",
  "frac_below_removed_0to1",
  "frac_above_to_litter_0to1",
  "frac_below_to_litter_0to1"
)

#' Combine same-day harvests into one sequential harvest per site and date
#'
#' @param harvest data frame with `site_id`, `date` and the four harvest
#'   fraction columns. Other columns are kept from the first row applied.
#' @param tol tolerance for fraction sums: the 4 decimals of the events JSON.
#' @return `harvest` with one row per `site_id` and `date`, ordered by both,
#'   with every fraction at 4 decimals as described under Precision above.
#'   Rows that were alone on their day are otherwise unchanged.
combine_same_day_harvests <- function(harvest, tol = 1e-4) {
  missing_cols <- setdiff(c("site_id", "date", harvest_fraction_cols), colnames(harvest))
  if (length(missing_cols) > 0) {
    stop("harvest table lacks column(s): ", paste(missing_cols, collapse = ", "))
  }
  harvest <- as.data.frame(harvest)
  if (nrow(harvest) == 0) {
    return(harvest)
  }

  ra <- harvest$frac_above_removed_0to1
  rb <- harvest$frac_below_removed_0to1
  ta <- harvest$frac_above_to_litter_0to1
  tb <- harvest$frac_below_to_litter_0to1
  bad <- is.na(ra + rb + ta + tb) | pmin(ra, rb, ta, tb) < 0 |
    ra + ta > 1 + tol | rb + tb > 1 + tol
  if (any(bad)) {
    stop(
      sum(bad), " harvest row(s) have missing or negative fractions, or remove more ",
      "than the whole pool on their own; first: site ", harvest$site_id[bad][1],
      " date ", format(harvest$date[bad][1])
    )
  }
  terminating <- ra + ta >= 1 - tol & rb + tb >= 1 - tol

  ord <- order(harvest$site_id, harvest$date, terminating, -ra, -rb, -ta, -tb)
  harvest <- harvest[ord, , drop = FALSE]
  terminating <- terminating[ord]
  key <- paste(harvest$site_id, format(harvest$date), sep = "\r")
  multi <- duplicated(key) | duplicated(key, fromLast = TRUE)
  if (any(multi)) {
    harvest <- combine_groups(harvest, key, multi, terminating)
  }
  harvest <- round_harvest_fractions(harvest)
  rownames(harvest) <- NULL
  harvest
}

# Apply the rows of each same-day group in sequence (see above). Returns the
# table with one row per site and date, ordered by both, before rounding.
combine_groups <- function(harvest, key, multi, terminating) {
  groups <- split(which(multi), factor(key[multi], levels = unique(key[multi])))
  n_term <- vapply(groups, function(i) sum(terminating[i]), integer(1))
  if (any(n_term > 1)) {
    first <- harvest[vapply(groups[n_term > 1], `[`, integer(1), 1), , drop = FALSE]
    # a count and a few examples: R cuts a warning off at 1000 characters
    shown <- utils::head(first, 5)
    lead <- if (nrow(first) > nrow(shown)) paste0("First ", nrow(shown), " (site date): ") else "Site date: "
    warning(
      nrow(first), " site-date(s) have more than one terminating harvest; ",
      "the first (largest removal) is used. ", lead,
      paste(shown$site_id, format(shown$date), collapse = ", "),
      call. = FALSE
    )
  }

  combined <- lapply(groups, function(i) {
    out <- harvest[i[1], , drop = FALSE]
    for (pool in list(c(1, 3), c(2, 4))) {
      r_col <- harvest_fraction_cols[pool[1]]
      t_col <- harvest_fraction_cols[pool[2]]
      left <- 1
      removed <- 0
      transferred <- 0
      for (j in i) {
        removed <- removed + left * harvest[[r_col]][j]
        transferred <- transferred + left * harvest[[t_col]][j]
        left <- left * max(0, 1 - harvest[[r_col]][j] - harvest[[t_col]][j])
      }
      out[[r_col]] <- removed
      out[[t_col]] <- transferred
    }
    out
  })

  message(
    "Combined ", sum(multi), " harvest rows on ", length(groups),
    " site-date(s) into one sequential harvest each"
  )
  out <- rbind(harvest[!multi, , drop = FALSE], do.call(rbind, combined))
  out[order(out$site_id, out$date), , drop = FALSE]
}

# Write each pool at 4 decimals so that removed + transferred stays at or below
# 1 once written: round the total and cap it at 1, round the removal and keep
# it within that total, and give the transfer what is left.
round_harvest_fractions <- function(harvest) {
  for (pool in list(c(1, 3), c(2, 4))) {
    r_col <- harvest_fraction_cols[pool[1]]
    t_col <- harvest_fraction_cols[pool[2]]
    total <- pmin(1, round(harvest[[r_col]] + harvest[[t_col]], 4))
    removed <- pmin(total, round(harvest[[r_col]], 4))
    harvest[[r_col]] <- removed
    harvest[[t_col]] <- round(total - removed, 4)
  }
  harvest
}
