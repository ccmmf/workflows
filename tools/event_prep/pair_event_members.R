# Pair the members of each event type into numbered events ensemble members.
#
# `ens_ids` is the named list from PEcAn.data.land::get_event_ensemble_ids():
# the member ids of each event type, or "_NO_EVENT_ENSEMBLE" for an event type
# without members. Row k of the result gives events member ens_k the k-th
# member of every event type.
#
# get_event_ensemble_ids() reads the ids with SELECT DISTINCT and no ORDER BY.
# DuckDB reads the member partitions on several threads and returns the ids in
# whatever order the threads finish, so each call lists them differently, and a
# rebuild from the same inputs gave ens_k other irrigation and fertilization
# schedules. The ids are sorted first: on their trailing number, so ens_1000
# comes after ens_999, then on the whole id compared byte by byte, so the order
# does not depend on the locale.
pair_event_members <- function(ens_ids, event_dir) {
  sort_ids <- function(ids) {
    num <- as.numeric(sub("^.*[^0-9]", "", ids))
    ids[order(num, ids, method = "radix")]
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
