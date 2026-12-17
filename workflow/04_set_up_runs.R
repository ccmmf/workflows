#!/usr/bin/env Rscript

# --------------------------------------------------
# Run-time parameters

options <- list(
  optparse::make_option(c("-s", "--settings"),
    default = "settings.xml",
    help = paste(
      "path to the XML settings file you want to use for this run.",
      "Be aware all paths inside the file are interpreted relative to the",
      "working directory of the process that invokes run_model.R,",
      "not relative to the settings file path"
    )
  ),
  optparse::make_option(c("--crop_pft_lookup"),
    default = "pft_lookup.csv",
    help = paste(
      "path to a CSV file mapping crop codes to PFTs.",
      "Must have columns 'crop_code' and 'pft'"
    )
  ),
  optparse::make_option(c("--design_from"),
    default = NULL,
    help = paste(
      "output directory of an earlier run whose input_design.csv and",
      "samples.Rdata are reused unchanged, so that paired runs (a practice",
      "and its control) share every draw: weather, initial conditions,",
      "management member and parameters. Only the files that each index",
      "points to may differ between the runs, so list each input's paths",
      "in the same order in both settings files. This run's samplingspace",
      "and PFT posteriors are not used for the reused draws. Stops if this",
      "run's output directory already holds a different design or samples.",
      "tools/test_design_from.R checks a paired setup end to end."
    )
  )
) |>
  # Show default values in help message
  purrr::modify(\(x) {
    x@help <- paste(x@help, "[default: %default]")
    x
  })

args <- optparse::OptionParser(option_list = options) |>
  optparse::parse_args()




# make sure always to call status.end
options(warn = 1)
options(error = quote({
  try(PEcAn.utils::status.end("ERROR"))
  try(PEcAn.remote::kill.tunnel(settings))
  if (!interactive()) {
    q(status = 1)
  }
}))

# ----------------------------------------------------------------------
# PEcAn Workflow
# ----------------------------------------------------------------------

library("PEcAn.all")


# Report package versions for provenance
PEcAn.all::pecan_version()

# Open and read in settings file for PEcAn run.
settings <- PEcAn.settings::read.settings(args$settings)

if (!dir.exists(settings$outdir)) {
  dir.create(settings$outdir, recursive = TRUE)
}
PEcAn.logger::logger.setLevel("WARN")

PEcAn.utils::status.start("DESIGN")
# If samples are already present, assume we're extending/projecting a prev run.
# Reuse them instead of drawing new samples.
# If they aren't present, generate_joint_ensemble_design(..., samples = NULL)
# draws new samples and saves them in samples.Rdata as well as returning
# them in ens_design$samples.
# NOTE: Passing existing samples preserves the _parameter_ samples,
# but re-samples all other columns of the design matrix.
# This is what we want when e.g. changing weather sources,
# but if some inputs want to be passed through unchanged (soil physics files?),
# we'd instead need to load old and new designs and choose the appropriate
# column from each one.
#
# With --design_from, the earlier run's whole design is reused instead:
# row i of input_design.csv picks the same weather, initial condition,
# management member and parameter draw in both runs.
sample_file <- file.path(settings$outdir, "samples.Rdata")
samples <- NULL
if (is.null(args$design_from)) {
  if (file.exists(sample_file)) {
    samples <- PEcAn.utils::load_local(sample_file)
  }
  ens_design <- PEcAn.uncertainty::generate_joint_ensemble_design(
    settings = settings[[1]],
    ensemble_size = settings$ensemble$size,
    samples = samples
  )
} else {
  prev_design_file <- file.path(args$design_from, "input_design.csv")
  prev_sample_file <- file.path(args$design_from, "samples.Rdata")
  if (!all(file.exists(c(prev_design_file, prev_sample_file)))) {
    PEcAn.logger::logger.severe(
      "--design_from needs both input_design.csv and samples.Rdata in",
      args$design_from
    )
  }
  samples <- PEcAn.utils::load_local(prev_sample_file)
  design <- utils::read.csv(prev_design_file, row.names = 1, check.names = FALSE)

  # Every index must exist in this run's settings, or a site would
  # silently get a different member than in the earlier run.
  # ensemble.samples is a list of one data frame per PFT, one row per draw
  n_ens <- as.numeric(settings$ensemble$size)
  pft_names <- purrr::map_chr(settings$pfts, "name")
  sampled_pfts <- intersect(pft_names, names(samples$ensemble.samples))
  n_param <- purrr::map_int(samples$ensemble.samples[sampled_pfts], nrow)
  n_draws <- if (length(n_param) > 0) min(n_param) else 0L
  input_tags <- setdiff(names(design), "param")
  # An input this run samples (or one a sampled input follows as its parent)
  # that the reused design has no column for would give every member path 1.
  space <- settings$ensemble$samplingspace
  sampled_tags <- setdiff(
    union(names(space), unlist(purrr::map(space, "parent"))),
    "parameters"
  )
  problems <- c(
    if (nrow(design) != n_ens) {
      paste("design has", nrow(design), "rows but ensemble size is", n_ens)
    },
    if (length(sampled_pfts) < length(pft_names)) {
      paste(
        "settings PFTs missing from the reused parameter samples:",
        paste(setdiff(pft_names, sampled_pfts), collapse = ", ")
      )
    },
    if (length(setdiff(sampled_tags, input_tags)) > 0) {
      paste(
        "inputs sampled in this run but not in the reused design:",
        paste(setdiff(sampled_tags, input_tags), collapse = ", ")
      )
    },
    # Indices must be whole numbers from 1 to the number of choices;
    # %in% also rejects NA, 0, negative and fractional values
    if (!"param" %in% names(design)) {
      "design has no param column"
    } else if (!all(design$param %in% seq_len(n_draws))) {
      paste(
        "param indices must be whole numbers from 1 to", n_draws,
        "(the reused parameter draws)"
      )
    },
    unlist(PEcAn.settings::papply(settings, \(s) {
      purrr::map_chr(input_tags, \(tag) {
        n_paths <- length(s$run$inputs[[tag]]$path)
        if (all(design[[tag]] %in% seq_len(n_paths))) {
          return(NA_character_)
        }
        paste0(
          "site ", s$run$site$id, ": ", tag,
          " indices must be whole numbers from 1 to ", n_paths,
          " (the paths its settings list)"
        )
      })
    }, stop.on.error = TRUE))
  )
  problems <- problems[!is.na(problems)]
  if (length(problems) > 0) {
    PEcAn.logger::logger.severe(
      "Cannot reuse design from", args$design_from, ":",
      paste(problems, collapse = "; ")
    )
  }
  # The output directory must not already hold a different design or
  # different samples: CONFIG is skipped when STATUS marks it done, so
  # configs from another design would stay next to the replaced files.
  dest_design_file <- file.path(settings$outdir, "input_design.csv")
  status_file <- file.path(settings$outdir, "STATUS")
  is_same_file <- \(a, b) normalizePath(a) == normalizePath(b, mustWork = FALSE)
  conflicts <- c(
    if (file.exists(dest_design_file) &&
      !is_same_file(prev_design_file, dest_design_file) &&
      !isTRUE(all.equal(
        utils::read.csv(dest_design_file, row.names = 1, check.names = FALSE),
        design
      ))) {
      "a different input_design.csv"
    },
    if (file.exists(sample_file) &&
      !is_same_file(prev_sample_file, sample_file) &&
      !identical(PEcAn.utils::load_local(sample_file), samples)) {
      "a different samples.Rdata"
    },
    if (!file.exists(dest_design_file) &&
      any(grepl(
        "^CONFIG\t[^\t]*\t[^\t]*\tDONE\t",
        readLines(status_file, warn = FALSE)
      ))) {
      "configs with no input_design.csv to check them against"
    }
  )
  if (length(conflicts) > 0) {
    PEcAn.logger::logger.severe(
      "Output directory", settings$outdir, "was set up before and holds",
      paste0(paste(conflicts, collapse = " and "), "."),
      "Use a new output directory, or remove this one, before reusing",
      "the design from", args$design_from
    )
  }
  # Keep the draws with this run's outputs, where later analysis looks for them
  if (!is_same_file(prev_sample_file, sample_file) &&
    !file.copy(prev_sample_file, sample_file, overwrite = TRUE)) {
    PEcAn.logger::logger.severe("Could not copy", prev_sample_file)
  }
  ens_design <- list(design_matrix = design, X = design, samples = samples)
}
write.csv(ens_design$X, file.path(settings$outdir, "input_design.csv"))
if (is.null(samples)) {
  sample_env <- list2env(ens_design$samples)
  save(list = ls(sample_env), envir = sample_env, file = sample_file)
}

settings$ensemble$id <- rlang::hash(ens_design)
PEcAn.utils::status.end()

# Write model specific configs
if (PEcAn.utils::status.check("CONFIG") == 0) {
  PEcAn.utils::status.start("CONFIG")
  settings <- PEcAn.workflow::runModule.run.write.configs(
    settings,
    input_design = ens_design
  )
  PEcAn.settings::write.settings(settings, outputfile = "pecan.CONFIGS.xml")
  PEcAn.utils::status.end()
}

PEcAn.utils::status.start("CONFIG_SEGMENTS")
pft_lookup <- read.csv(args$crop_pft_lookup)
stopifnot(
  all(c("crop_code", "pft") %in% names(pft_lookup)),
  length(unique(pft_lookup$crop_code)) == nrow(pft_lookup)
)
look_up_pft <- function(crop) {
  tibble::tibble(crop_code = crop) |>
    dplyr::left_join(pft_lookup, by = "crop_code") |>
    dplyr::pull(pft)
}
run_script_paths <- papply(
  settings,
  \(s) PEcAn.SIPNET::write_segmented_configs.SIPNET(
    settings = s,
    input_design = ens_design$X,
    crop2pft = look_up_pft
  )
)
PEcAn.utils::status.end()
