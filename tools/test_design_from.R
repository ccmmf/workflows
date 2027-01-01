#!/usr/bin/env Rscript

# End to end check of `04_set_up_runs.R --design_from`, the paired
# treatment and control setup.
#
# From one settings file it sets up
#   ctl  the control, as a normal run
#   trt  a treatment that removes every irrigation event at one site and
#        reuses the control's design with --design_from
# and checks that
#   1. trt's input_design.csv and samples.Rdata are byte identical to ctl's
#   2. trt's run configs differ from ctl's only in the chosen site's
#      events.in files and the ensemble id line of README.txt
#   3. a reused design with an index of 0 stops before writing anything
#   4. reusing a different design into trt's output directory, which was
#      already set up from ctl's design, stops and leaves trt unchanged
#   5. reusing ctl's design into trt's output directory once its
#      input_design.csv is gone, so its configs cannot be checked, stops
#
# Run it from the run directory (the settings paths are relative to it),
# once the settings file and its inputs exist, for example:
#   Rscript <repo>/tools/test_design_from.R --settings settings.xml \
#     --event_dir data/events --site <site id>
# Everything it writes goes under --workdir; it exits 1 if any check fails.

options <- list(
  optparse::make_option("--settings",
    default = "settings.xml",
    help = "settings XML of the control run"
  ),
  optparse::make_option("--event_dir",
    help = paste(
      "directory of the event files, written exactly as the settings",
      "paths write it (e.g. data/events)"
    )
  ),
  optparse::make_option("--site",
    help = "site id whose events the treatment changes; it needs irrig events"
  ),
  optparse::make_option("--crop_pft_lookup",
    default = "pft_lookup.csv",
    help = "passed on to 04_set_up_runs.R"
  ),
  optparse::make_option("--workdir",
    default = "test_design_from",
    help = "new directory for the test runs; must not exist yet"
  ),
  optparse::make_option("--setup_script",
    default = NULL,
    help = "path to 04_set_up_runs.R [default: ../workflow/ from this script]"
  )
)
args <- optparse::OptionParser(option_list = options) |>
  optparse::parse_args()
if (is.null(args$event_dir) || is.null(args$site)) {
  stop("--event_dir and --site are required")
}
if (is.null(args$setup_script)) {
  this_script <- sub(
    "^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)
  )
  args$setup_script <- file.path(
    dirname(normalizePath(this_script)), "..", "workflow", "04_set_up_runs.R"
  )
}
stopifnot(file.exists(args$settings, args$setup_script, args$event_dir))
if (dir.exists(args$workdir)) {
  stop(args$workdir, " already exists; remove it or pass another --workdir")
}
dir.create(file.path(args$workdir, "logs"), recursive = TRUE)
work <- normalizePath(args$workdir)

results <- data.frame(check = character(), ok = logical(), detail = character())
record <- function(check, ok, detail = "") {
  results[nrow(results) + 1, ] <<- list(check, isTRUE(ok), detail)
  message(if (isTRUE(ok)) "PASS  " else "FAIL  ", check, "  ", detail)
}

# --- Settings for each arm: same file with its own output directory -------
settings_txt <- readLines(args$settings)
doc <- XML::xmlParse(args$settings)
outdir <- XML::xpathSApply(doc, "/pecan/outdir", XML::xmlValue)
XML::free(doc)
if (length(outdir) != 1 || !nzchar(outdir)) {
  stop("could not read /pecan/outdir from ", args$settings)
}
if (!any(grepl(args$event_dir, settings_txt, fixed = TRUE))) {
  stop("--event_dir ", args$event_dir, " does not appear in ", args$settings)
}
arm_dir <- function(arm) file.path(work, arm)
write_arm_settings <- function(arm, event_dir = args$event_dir) {
  txt <- gsub(paste0(">", outdir, "<"), paste0(">", arm_dir(arm), "<"),
    settings_txt,
    fixed = TRUE
  )
  txt <- gsub(paste0(">", outdir, "/"), paste0(">", arm_dir(arm), "/"),
    txt,
    fixed = TRUE
  )
  txt <- gsub(args$event_dir, event_dir, txt, fixed = TRUE)
  path <- file.path(work, paste0("settings_", arm, ".xml"))
  writeLines(txt, path)
  path
}
run_setup <- function(arm, settings_file, design_from = NULL) {
  log <- file.path(work, "logs", paste0(arm, ".log"))
  status <- system2("Rscript",
    c(
      args$setup_script, "--settings", settings_file,
      "--crop_pft_lookup", args$crop_pft_lookup,
      if (!is.null(design_from)) c("--design_from", design_from)
    ),
    stdout = log, stderr = log
  )
  # PEcAn.logger wraps long messages, so match on collapsed whitespace
  log_text <- paste(readLines(log, warn = FALSE), collapse = " ")
  list(status = status, log = gsub("[[:space:]]+", " ", log_text))
}

# --- Treatment events: drop the site's irrigation ---------------------------
trt_events <- file.path(work, "events_trt")
dir.create(trt_events)
file.copy(list.files(args$event_dir, full.names = TRUE), trt_events,
  recursive = TRUE
)
site_files <- list.files(trt_events,
  pattern = paste0("^events.*", args$site), recursive = TRUE, full.names = TRUE
)
n_removed <- 0
for (f in site_files) {
  lines <- readLines(f)
  is_irrig <- vapply(strsplit(trimws(lines), "[[:space:]]+"), \(x) {
    length(x) >= 3 && x[[3]] == "irrig"
  }, logical(1))
  n_removed <- n_removed + sum(is_irrig)
  writeLines(lines[!is_irrig], f)
}
if (n_removed == 0) {
  stop("no irrig events for site ", args$site, " under ", args$event_dir)
}
message(
  "Treatment: removed ", n_removed, " irrig lines from ",
  length(site_files), " event files of site ", args$site
)

# --- 1. Set up both arms ------------------------------------------------------
ctl <- run_setup("ctl", write_arm_settings("ctl"))
record("control setup runs", ctl$status == 0, file.path("logs", "ctl.log"))
trt_settings <- write_arm_settings("trt", trt_events)
trt <- run_setup("trt", trt_settings, design_from = arm_dir("ctl"))
record("treatment setup runs", trt$status == 0, file.path("logs", "trt.log"))
if (ctl$status != 0 || trt$status != 0) {
  print(results)
  quit(status = 1)
}
for (f in c("input_design.csv", "samples.Rdata")) {
  record(
    paste(f, "identical in both arms"),
    unname(tools::md5sum(file.path(arm_dir("ctl"), f)) ==
      tools::md5sum(file.path(arm_dir("trt"), f)))
  )
}

# --- 2. Configs differ only where the treatment does -------------------------
config_files <- function(arm) {
  sort(list.files(file.path(arm_dir(arm), "run"), recursive = TRUE))
}
normalised <- function(arm, file) {
  txt <- readLines(file.path(arm_dir(arm), "run", file), warn = FALSE)
  txt <- gsub(arm_dir(arm), "ARM", txt, fixed = TRUE)
  txt <- gsub(trt_events, args$event_dir, txt, fixed = TRUE)
  if (basename(file) == "README.txt") {
    txt <- txt[!grepl("^[[:space:]]*ensemble[[:space:]]*id", txt,
      ignore.case = TRUE
    )]
  }
  txt
}
files_ctl <- config_files("ctl")
record(
  "same config files in both arms",
  identical(files_ctl, config_files("trt")),
  paste(length(files_ctl), "files")
)
differs <- Filter(
  \(f) !identical(normalised("ctl", f), normalised("trt", f)),
  intersect(files_ctl, config_files("trt"))
)
expected <- basename(differs) == "events.in" & grepl(args$site, differs)
n_site_events <- sum(
  basename(files_ctl) == "events.in" & grepl(args$site, files_ctl)
)
record(
  "only the site's events.in differ",
  all(expected),
  if (any(!expected)) {
    paste("unexpected:", paste(head(differs[!expected], 5), collapse = ", "))
  } else {
    ""
  }
)
record(
  "every events.in of the site differs",
  sum(expected) == n_site_events && n_site_events > 0,
  paste(sum(expected), "of", n_site_events)
)

# --- 3. A bad index stops before writing anything ----------------------------
bad_design_dir <- file.path(work, "design_bad_index")
dir.create(bad_design_dir)
design <- utils::read.csv(file.path(arm_dir("ctl"), "input_design.csv"),
  row.names = 1, check.names = FALSE
)
bad <- design
bad$param[1] <- 0
utils::write.csv(bad, file.path(bad_design_dir, "input_design.csv"))
file.copy(file.path(arm_dir("ctl"), "samples.Rdata"), bad_design_dir)
res <- run_setup("bad_index", write_arm_settings("bad_index", trt_events),
  design_from = bad_design_dir
)
record(
  "design with index 0 is refused",
  res$status != 0 &&
    grepl("indices must be whole numbers", res$log, fixed = TRUE) &&
    !file.exists(file.path(arm_dir("bad_index"), "samples.Rdata")) &&
    !file.exists(file.path(arm_dir("bad_index"), "input_design.csv")),
  file.path("logs", "bad_index.log")
)

# --- 4. An output directory set up from another design is refused ------------
other_design_dir <- file.path(work, "design_other")
dir.create(other_design_dir)
other <- design
other$param <- other$param %% max(other$param) + 1
utils::write.csv(other, file.path(other_design_dir, "input_design.csv"))
file.copy(file.path(arm_dir("ctl"), "samples.Rdata"), other_design_dir)
trt_design_md5 <- tools::md5sum(file.path(arm_dir("trt"), "input_design.csv"))
res <- run_setup("trt_again", trt_settings, design_from = other_design_dir)
record(
  "rerun into trt with another design is refused",
  res$status != 0 &&
    grepl("was set up before", res$log, fixed = TRUE) &&
    unname(tools::md5sum(file.path(arm_dir("trt"), "input_design.csv")) ==
      trt_design_md5),
  file.path("logs", "trt_again.log")
)

# --- 5. Configs with no input_design.csv to check them against are refused ---
trt_design <- file.path(arm_dir("trt"), "input_design.csv")
file.rename(trt_design, file.path(work, "trt_input_design.csv"))
res <- run_setup("trt_no_design", trt_settings, design_from = arm_dir("ctl"))
record(
  "rerun into trt without its input_design.csv is refused",
  res$status != 0 &&
    grepl("configs with no input_design.csv", res$log, fixed = TRUE) &&
    !file.exists(trt_design),
  file.path("logs", "trt_no_design.log")
)
file.rename(file.path(work, "trt_input_design.csv"), trt_design)

print(results, right = FALSE)
if (!all(results$ok)) quit(status = 1)
message("All ", nrow(results), " checks passed. Runs are in ", work)
