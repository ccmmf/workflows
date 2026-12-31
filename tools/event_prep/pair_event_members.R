# Pair the members of each event type into numbered events ensemble members.
#
# `ens_ids` is the named list from PEcAn.data.land::get_event_ensemble_ids():
# the member ids of each event type, or "_NO_EVENT_ENSEMBLE" for an event type
# without members. Members of different event types are matched on the number
# at the end of their id, so irr_ens_003 goes with ens_003, and events member
# ens_k gets the k-th smallest of those numbers. An event type with a single id
# (no member column, or the one constant member the cleaners insert when the
# raw data has no ens_id) is shared by every events member. When the event
# types with several members do not all have the same member numbers, this
# stops and lists the numbers each type lacks, instead of pairing different
# members silently.
#
# get_event_ensemble_ids() reads the ids with SELECT DISTINCT and no ORDER BY.
# DuckDB reads the member partitions on several threads and returns the ids in
# whatever order the threads finish, so each call lists them differently, and a
# rebuild from the same inputs gave ens_k other irrigation and fertilization
# schedules. The ids are sorted first: on their trailing number, so ens_1000
# comes after ens_999, then on the whole id compared byte by byte, so the order
# does not depend on the locale.
pair_event_members <- function(ens_ids, event_dir) {
  member_number <- function(ids) as.numeric(sub("^.*[^0-9]", "", ids))
  sort_ids <- function(ids) {
    ids[order(member_number(ids), ids, method = "radix")]
  }
  format_numbers <- function(x) {
    paste(sprintf("%.0f", sort(x)), collapse = ", ")
  }

  paired <- ens_ids[lengths(ens_ids) != 1]
  if (length(paired) > 1) {
    numbers <- lapply(paired, member_number)
    for (type in names(paired)) {
      n <- numbers[[type]]
      unmatched <- is.na(n) | duplicated(n) | duplicated(n, fromLast = TRUE)
      if (any(unmatched)) {
        stop(
          "Cannot match ", type, " members to the other event types: ",
          paste(paired[[type]][unmatched], collapse = ", "),
          " have no trailing member number or share one."
        )
      }
    }
    all_numbers <- unique(unlist(numbers))
    lacking <- lapply(numbers, function(n) setdiff(all_numbers, n))
    lacking <- lacking[lengths(lacking) > 0]
    if (length(lacking) > 0) {
      stop(
        "Event types have different member numbers, so their members ",
        "cannot be paired: ",
        paste0(
          names(lacking), " lacks ", vapply(lacking, format_numbers, ""),
          collapse = "; "
        )
      )
    }
  }

  lapply(ens_ids, sort_ids) |>
    dplyr::as_tibble() |>
    dplyr::mutate(
      ensemble_id = sprintf("ens_%03d", dplyr::row_number()),
      json_path = file.path(
        .env$event_dir,
        sprintf("events_%s.json", .data$ensemble_id)
      )
    ) |>
    dplyr::relocate("ensemble_id", "json_path")
}
