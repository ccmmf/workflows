#!/usr/bin/env Rscript

# Creates initial condition (IC) files for each location in site_info,
# using values from data_dir if they are already present,
# or looking them up and writing them to data_dir if they are not.


## ---------------------------------------------------------
# Functions

# Median of a distribution as given in a PFT's post.distns.Rdata,
# using the same parameterization as sample_distn() below.
distn_median <- function(distn, parama, paramb) {
  if (distn == "exp") {
    return(stats::qexp(0.5, parama))
  }
  qfn <- get(paste0("q", distn))
  qfn(0.5, parama, paramb)
}

# Values of the Sipnet parameters in `param_map` for one PFT.
# Where the PFT has the trait that write.config.SIPNET maps to a parameter,
# use that trait's posterior median; otherwise use the value from the Sipnet
# parameter file, as write.config.SIPNET does.
pft_sipnet_params <- function(path, param_map, param_file_values) {
  e <- new.env()
  load(file.path(path, "post.distns.Rdata"), envir = e)
  medians <- e$post.distns |>
    tibble::rownames_to_column("trait") |>
    dplyr::filter(trait %in% param_map$trait) |>
    dplyr::mutate(
      posterior_median = purrr::pmap_dbl(
        list(distn, parama, paramb),
        distn_median
      )
    ) |>
    dplyr::select("trait", "posterior_median")

  param_map |>
    dplyr::left_join(medians, by = "trait") |>
    dplyr::left_join(param_file_values, by = "sipnet_name") |>
    dplyr::mutate(value = dplyr::coalesce(posterior_median, file_value))
}

# Initial plant storage N (g N m-2) for a plant that starts with wood:
# the extra N needed for one carbon limited leaf flush, i.e. the N in the new
# leaf C beyond what the reallocated wood C already carries. Sipnet takes the
# smaller of its C and N limits at leaf on, so this removes N limitation of
# the first flush without adding surplus N.
# This is the calculation PEcAn.SIPNET::write.config.SIPNET made for every
# v2 run until PecanProject/pecan#4117, including its conversion of IC wood
# to Sipnet's plantWoodInit, which counts fine and coarse roots as wood.
# Arguments are Sipnet parameter names; wood_carbon_content is in kg C m-2.
leaf_flush_storage_n <- function(wood_carbon_content,
                                 leafGrowth, leafOnReallocFrac,
                                 leafCN, woodCN,
                                 fineRootFrac, coarseRootFrac) {
  plant_wood_init <- PEcAn.utils::ud_convert(
    wood_carbon_content, "kg m-2", "g m-2"
  ) / (1 - fineRootFrac - coarseRootFrac)
  available_carbon <- plant_wood_init * (1 - fineRootFrac) * leafOnReallocFrac
  leaf_carbon <- pmin(leafGrowth, available_carbon)
  leaf_carbon * pmax(0, 1 / leafCN - 1 / woodCN)
}

# netCDF dimension and variable definitions taking units and long names from
# `var_map`, a data frame laid out like PEcAn.utils::standard_vars.
# Same definitions as PEcAn.utils::to_ncdim() and to_ncvar() except that
# var_map may hold variables outside standard_vars and that every variable
# takes all the file's dimensions.
# TODO: switch to PEcAn.utils::to_ncvar(var_map = ) once
#   PecanProject/pecan#4384 is released.
ic_ncdim <- function(dimname, vals, var_map) {
  dim <- var_map[var_map$Variable.Name == dimname, ]
  stopifnot(nrow(dim) == 1, dim$Category == "Dimension")
  ncdf4::ncdim_def(
    name = dimname,
    units = as.character(dim$Units),
    vals = vals,
    longname = as.character(dim$Long.name)
  )
}
ic_ncvar <- function(varname, dims, var_map) {
  var <- var_map[var_map$Variable.Name == varname, ]
  if (nrow(var) != 1) {
    PEcAn.logger::logger.severe(
      "IC variable", varname, "needs exactly one row in var_map"
    )
  }
  ncdf4::ncvar_def(
    name = varname,
    units = as.character(var$Units),
    dim = dims,
    missval = -999,
    longname = as.character(var$Long.name),
    prec = "double"
  )
}

# Write all IC variables for one site and replicate in a single netCDF,
# named as PEcAn.data.land::pool_ic_list2netcdf() names it.
# `vals` is a one row data frame with one column per variable.
write_ic_netcdf <- function(vals, site_id, replicate, lat, lon,
                            outdir, var_map) {
  dims <- list(
    ic_ncdim("lon", lon, var_map),
    ic_ncdim("lat", lat, var_map),
    ic_ncdim("time", 1, var_map)
  )
  ncvars <- lapply(colnames(vals), ic_ncvar, dims = dims, var_map = var_map)
  path <- file.path(outdir, paste0("IC_site_", site_id, "_", replicate, ".nc"))
  nc <- ncdf4::nc_create(path, ncvars)
  on.exit(ncdf4::nc_close(nc))
  for (v in ncvars) {
    ncdf4::ncvar_put(nc, v, vals[[v$name]])
  }
  invisible(path)
}


## ---------------------------------------------------------
# Configuration

options <- list(
  optparse::make_option("--site_info_path",
    default = "site_info.csv",
    help = "CSV giving ids, locations, and PFTs for sites of interest"
  ),
  optparse::make_option("--ic_ensemble_size",
    default = 100,
    help = "number of files to generate for each site"
  ),
  optparse::make_option("--run_start_date",
    default = "2016-01-01",
    help = paste(
      "Date to begin simulations.",
      "For now, start date must be same for all sites,",
      "and some download/extraction functions rely on this.",
      "Workaround: Call this script separately for sites whose dates differ"
    )
  ),
  optparse::make_option("--run_LAI_date",
    default = "2016-07-01",
    help = "Date to look near (up to 30 days each direction) for initial LAI"
  ),
  optparse::make_option("--ic_outdir",
    default = "IC_files",
    help = "Directory to write completed initial conditions as nc files"
  ),
  optparse::make_option("--data_dir",
    default = "data/IC_prep",
    help = "Directory to store data retrieved/computed in the IC build process"
  ),
  optparse::make_option("--pft_dir",
    default = "pfts",
    help = paste(
      "path to parameter distributions used for PFT-specific conversions",
      "from LAI to estimated leaf carbon.",
      "Must be path to a dir whose child subdirectory names match the",
      "`site.pft` column of site_info and that contain a file",
      "`post.distns.Rdata`"
    )
  ),
  optparse::make_option("--params_read_from_pft",
    default = "SLA,leafC,leafGrowth", # Units: SLA m2/kg, leafC percent, leafGrowth g C/m2
    help = "Parameters to read from the PFT file, comma separated"
  ),
  optparse::make_option("--sipnet_parameter_file",
    default = "sipnet.default.param",
    help = paste(
      "Sipnet parameter file the runs will use as defaults.",
      "Supplies the parameters for initial plant storage N",
      "that the PFT files do not set."
    )
  ),
  optparse::make_option("--agb_file",
    default = "data_raw/IC/landtrendr_2016_biomass_by_dwr_parcel.parquet",
    help = paste(
      "Path to a Parquet file containing whole-parcel means and standard",
      "deviations of aboveground biomass on the start date.",
      "See tools/landtrendr_to_parquet.R for one way to generate this file."
    )
  ),
  optparse::make_option("--additional_params",
    # Wood C fraction isn't in these PFTs, so just using my estimate.
    # TODO update from a citeable source,
    # and consider adding to PFT when calibrating
    default =
      paste(
        "varname=wood_carbon_fraction,distn=norm,parama=0.48,paramb=0.005",
        "varname=soil_c_to_n,distn=norm,parama=10,paramb=2",
        sep = ";"
      ),
    help = paste(
      "Further params not available from site or PFT data,",
      "as a semicolon-separated series of comma-separated named lists with",
      "names `varname`, `distn`,`parama`, and `paramb`.",
      "Currently used for `wood_carbon_fraction` and `soil_c_to_n`."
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

## ---------------------------------------------------------
# Remainder of this script should work with no edits
# for any CA location(s) in site_info

set.seed(6824625)
library(tidyverse)

# Do parallel processing in separate R processes instead of via forking
# (without this the {furrr} calls inside soilgrids_soilC_extract
# 	were crashing for me. TODO check if this is machine-specific)
op <- options(parallelly.fork.enable = FALSE)
on.exit(options(op))

if (!dir.exists(args$data_dir)) dir.create(args$data_dir, recursive = TRUE)

if (!file.exists(args$sipnet_parameter_file)) {
  PEcAn.logger::logger.severe(
    "Sipnet parameter file", args$sipnet_parameter_file, "not found"
  )
}

# split up comma-separated options
params_read_from_pft <- strsplit(args$params_read_from_pft, ",")[[1]]
additional_params <- args$additional_params |>
  strsplit(";") |>
  _[[1]] |>
  map_dfr(function(str) {
    str |>
    str_match_all("([^=]+)=([^,]+),?") |>
    _[[1]] |>
    (\(x) setNames(as.list(x[, 3]), x[, 2]))()
  }) |>
  mutate(across(starts_with("param"), as.numeric))

site_info <- read.csv(
  args$site_info_path,
  colClasses = c(id = "character", field_id = "character")
)
site_info$start_date <- args$run_start_date
site_info$LAI_date <- args$run_LAI_date


PEcAn.logger::logger.info("Getting estimated soil carbon from SoilGrids 250m")
# NB this takes several minutes to run
# csv filename is hardcoded by fn
soilc_csv_path <- file.path(args$data_dir, "soilgrids_soilC_data.csv")
if (file.exists(soilc_csv_path)) {
  PEcAn.logger::logger.info("using existing soil C file", soilc_csv_path)
  soil_carbon_est <- read.csv(
    soilc_csv_path,
    check.names = FALSE,
    colClasses = c(Site_ID = "character", Site_Name = "character")
  )
  sites_needing_soilc <- site_info |>
    filter(!id %in% soil_carbon_est$Site_ID)
} else {
  soil_carbon_est <- NULL
  sites_needing_soilc <- site_info
}
nsoilc <- nrow(sites_needing_soilc)
if (nsoilc > 0) {
  PEcAn.logger::logger.info("Retrieving soil C for", nsoilc, "sites")
  # soilgrids fn expects a site name col but does not use it; OK if empty
  sites_needing_soilc$name <- sites_needing_soilc$name %||% ""
  new_soil_carbon <- PEcAn.data.land::soilgrids_soilC_extract(
    sites_needing_soilc |>
      select(site_id = id, site_name = name, lat, lon),
    outdir = args$data_dir
  )
  soil_carbon_est <- bind_rows(soil_carbon_est, new_soil_carbon) |>
    arrange(Site_ID)
  write.csv(soil_carbon_est, soilc_csv_path, row.names = FALSE)
}



PEcAn.logger::logger.info("Soil moisture")
sm_outdir <- file.path(args$data_dir, "soil_moisture") |>
  normalizePath(mustWork = FALSE)
sm_csv_path <- file.path(args$data_dir, "sm.csv") # name is hardcorded by fn
if (file.exists(sm_csv_path)) {
  PEcAn.logger::logger.info("using existing soil moisture file", sm_csv_path)
  soil_moisture_est <- read.csv(
    sm_csv_path,
    colClasses = c(site.id = "character"))
  sites_needing_soilmoist <- site_info |>
    filter(!id %in% soil_moisture_est$site.id)
} else {
  soil_moisture_est <- NULL
  sites_needing_soilmoist <- site_info
}
nmoist <- nrow(sites_needing_soilmoist)
if (nmoist > 0) {
  PEcAn.logger::logger.info("Retrieving soil moisture for", nmoist, "sites")
  if (!dir.exists(sm_outdir)) dir.create(sm_outdir)
  new_soil_moisture <- PEcAn.data.land::extract_SM_CDS(
    site_info = sites_needing_soilmoist |>
      dplyr::select(site_id = id, lat, lon),
    time.points = as.Date(site_info$start_date[[1]]),
    in.path = sm_outdir,
    out.path = dirname(sm_csv_path),
    allow.download = TRUE
  )
  soil_moisture_est <- bind_rows(soil_moisture_est, new_soil_moisture) |>
    arrange(site.id)
  write.csv(soil_moisture_est, sm_csv_path, row.names = FALSE)
}

PEcAn.logger::logger.info("LAI")
# Note that this currently creates *two* CSVs:
# - "LAI.csv", with values from each available day inside the search window
#   (filename is hardcoded inside MODIS_LAI_PREP())
# - this path, aggregated to one row per site
# TODO consider cleaning this up -- eg reprocess from LAI.csv on the fly?
lai_csv_path <- file.path(args$data_dir, "LAI_bysite.csv")
if (file.exists(lai_csv_path)) {
  PEcAn.logger::logger.info("using existing LAI file", lai_csv_path)
  lai_est <- read.csv(
    lai_csv_path,
    check.names = FALSE, # TODO edit MODIS_LAI_prep to use valid colnames?
    colClasses = c(site_id = "character")
  )
  sites_needing_lai <- site_info |>
    filter(!id %in% lai_est$site_id)
} else {
  lai_est <- NULL
  sites_needing_lai <- site_info
}
nlai <- nrow(sites_needing_lai)
if (nlai > 0) {
  PEcAn.logger::logger.info("Retrieving LAI for", nlai, "sites")
  lai_res <- PEcAn.data.remote::MODIS_LAI_prep(
    site_info = sites_needing_lai |> dplyr::select(site_id = id, lat, lon),
    time_points = as.Date(site_info$LAI_date[[1]]),
    outdir = args$data_dir,
    export_csv = TRUE,
    skip_download = FALSE
  )
  lai_est <- bind_rows(lai_est, lai_res$LAI_Output) |>
    arrange(site_id)
  write.csv(lai_est, lai_csv_path, row.names = FALSE)
}


PEcAn.logger::logger.info("Aboveground biomass from LandTrendr")

landtrendr_agb_outdir <- args$data_dir

landtrendr_csv_path <- file.path(
  landtrendr_agb_outdir,
  "aboveground_biomass_landtrendr.csv"
)
if (file.exists(landtrendr_csv_path)) {
  PEcAn.logger::logger.info(
    "using existing LandTrendr AGB file",
    landtrendr_csv_path
  )
  agb_est <- read.csv(
    landtrendr_csv_path,
    colClasses = c(site_id = "character")
  )
  sites_needing_agb <- site_info |>
    filter(!id %in% agb_est$site_id)
} else {
  agb_est <- NULL
  sites_needing_agb <- site_info
}
nagb <- nrow(sites_needing_agb)
if (nagb > 0) {
  PEcAn.logger::logger.info("Retrieving aboveground biomass for", nagb, "sites")
  stopifnot(file.exists(args$agb_file))

  new_agb <- arrow::open_dataset(args$agb_file) |>
    mutate(parcel_id = as.character(parcel_id)) |>
    inner_join(sites_needing_agb, by = c("parcel_id" = "field_id")) |>
    dplyr::select(
      site_id = id,
      AGB_median_Mg_ha = mean,
      AGB_sd = sd
    ) |>
    collect() |>
    mutate(across(where(is.numeric), \(x) signif(x, 5)))
  # Check for unmatched sites
  # TODO is stopping here too strict? Could reduce to warning if needed
  # TODO 2: this parcel_id/site_id/field_id confusion is out of hand
  stopifnot(all(sites_needing_agb$field_id %in% new_agb$site_id))

  agb_est <- bind_rows(agb_est, new_agb) |>
    arrange(site_id)
  write.csv(agb_est, landtrendr_csv_path, row.names = FALSE)
}








# ---------------------------------------------------------
# Great, we have estimates for some variables.
# Now let's make IC files!

PEcAn.logger::logger.info("Building IC files")


initial_condition_estimated <- dplyr::bind_rows(
  soil_organic_carbon_content = soil_carbon_est |>
    dplyr::select(
      site_id = Site_ID,
      mean = `Total_soilC_0-30cm`,
      sd = `Std_soilC_0-30cm`
    ) |>
    dplyr::mutate(
      lower_bound = 0,
      upper_bound = Inf
    ),
  SoilMoistFrac = soil_moisture_est |>
    dplyr::select(
      site_id = site.id,
      mean = sm.mean,
      sd = sm.uncertainty
    ) |>
    # Note that we pass this as a percent -- yes, Sipnet wants a fraction,
    # but write.configs.SIPNET hardcodes a division by 100.
    # TODO consider modifying write.configs.SIPNET
    #   to not convert when 0 > SoilMoistFrac > 1
    dplyr::mutate(
      lower_bound = 0,
      upper_bound = 100
    ),
  LAI = lai_est |>
    dplyr::select(
      site_id = site_id,
      mean = ends_with("LAI"),
      sd = ends_with("SD")
    ) |>
    dplyr::mutate(
      lower_bound = 0,
      upper_bound = Inf
    ),
  AbvGrndBiomass = agb_est |> # NB this assumes AGB ~= AGB woody
    dplyr::select(
      site_id = site_id,
      mean = AGB_median_Mg_ha,
      sd = AGB_sd
    ) |>
    dplyr::mutate(across(
      c("mean", "sd"),
      ~ PEcAn.utils::ud_convert(.x, "Mg ha-1", "kg m-2")
    )) |>
    dplyr::mutate(
      lower_bound = 0,
      upper_bound = Inf
    ),
  .id = "variable"
)
write.csv(
  initial_condition_estimated,
  file.path(args$data_dir, "IC_means.csv"),
  row.names = FALSE
)



# read params from PFTs

sample_distn <- function(varname, distn, parama, paramb, ..., n) {
  if (distn == "exp") {
    samp <- rexp(n, parama)
  } else {
    rfn <- get(paste0("r", distn))
    samp <- rfn(n, parama, paramb)
  }

  data.frame(samp) |>
    setNames(varname)
}

sample_pft <- function(path,
                       vars = params_read_from_pft,
                       n_samples = args$ic_ensemble_size) {
  e <- new.env()
  load(file.path(path, "post.distns.Rdata"), envir = e)
  samp <- e$post.distns |>
    tibble::rownames_to_column("varname") |>
    dplyr::select(-"n") |> # this is num obs used in posterior; conflicts with n = ens size when sampling
    dplyr::filter(varname %in% vars) |>
    dplyr::bind_rows(additional_params) |>
    purrr::pmap(sample_distn, n = n_samples) |>
    purrr::list_cbind() |>
    tibble::rowid_to_column("replicate") |>
    mutate(force_zero_agb = FALSE)

  if (!all(c("SLA", "leafC") %in% colnames(samp))) {
    # leaf parameters not given -> assume this is a non-vegetative PFT
    # -> start with zero AGB
    warning(
      "PFT file", path,
      " does not give enough information to compute initial biomass.",
      "Setting AGB to zero."
    )
    samp$force_zero_agb <- TRUE
    samp$SLA <- 0
    samp$leafC <- 0
  }
  if ("leafGrowth" %in% colnames(samp)
      && any(samp$leafGrowth == 0)) {
    # zero leafGrowth means this is an annual crop (all leafon done by planting)
    # -> assume we start from a bare field
    warning(
      "leafGrowth is zero in", path,
      ". Assuming annual crop that starts wth zero AGB."
    )
    samp$force_zero_agb[samp$leafGrowth == 0] <- TRUE
  }

  samp
}

pft_var_samples <- site_info |>
  mutate(pft_path = file.path(args$pft_dir, site.pft)) |>
  nest_by(id) |>
  mutate(samp = purrr::map(data$pft_path, sample_pft)) |>
  unnest(samp) |>
  dplyr::select(-"data") |>
  dplyr::rename(site_id = id)




ic_sample_draws <- function(df, n = 100, ...) {
  stopifnot(nrow(df) == 1)

  data.frame(
    replicate = seq_len(n),
    sample = truncnorm::rtruncnorm(
      n = n,
      a = df$lower_bound,
      b = df$upper_bound,
      mean = df$mean,
      sd = df$sd
    )
  )
}

ic_samples <- initial_condition_estimated |>
  dplyr::filter(site_id %in% site_info$id) |>
  dplyr::group_by(site_id, variable) |>
  dplyr::group_modify(ic_sample_draws, n = args$ic_ensemble_size) |>
  tidyr::pivot_wider(names_from = variable, values_from = sample) |>
  dplyr::left_join(pft_var_samples, by = c("site_id", "replicate")) |>
  dplyr::mutate(
    AbvGrndBiomass = if_else(force_zero_agb, 0, AbvGrndBiomass),
    AbvGrndWood = AbvGrndBiomass * wood_carbon_fraction,
    # A bare field has no leaves either. The LAI estimate is from midsummer
    # (run_LAI_date) and nothing in an annual run sheds it before the first
    # planting, so the crop would start photosynthesizing on that canopy.
    leaf_carbon_content = if_else(
      force_zero_agb,
      0,
      tidyr::replace_na(LAI, 0) / SLA * (leafC / 100)
    ),
    LAI = if_else(force_zero_agb, 0, LAI),
    wood_carbon_content = pmax(AbvGrndWood - leaf_carbon_content, 0)
  )

if ("soil_c_to_n" %in% additional_params$varname) {
  ic_samples$soil_organic_nitrogen_content <-
    ic_samples$soil_organic_carbon_content / ic_samples$soil_c_to_n
}


# Initial plant storage N, set at every site.
# A bare start (annual crop or no vegetation, force_zero_agb) has no plant,
# so it has no storage N either; N given to it would count as available for
# growth and go to litter when the first harvest kills the plant.
# A start with plants gets the N for one leaf flush from its initial wood,
# using posterior medians of its PFT's parameters.
# Sipnet v2 runs read the value from the IC file as is (g N m-2) in place of
# the parameter file's plantStorageNInit.
storage_n_param_map <- tibble::tribble(
  # trait: the PFT trait write.config.SIPNET sets the parameter from;
  # NA where it only takes the parameter file's value
  ~sipnet_name,        ~trait,
  "leafGrowth",        "leafGrowth",
  "leafOnReallocFrac", "leafOnReallocFrac",
  "leafCN",            "c2n_leaf",
  "woodCN",            "c2n_wood",
  "fineRootFrac",      NA,
  "coarseRootFrac",    NA
)
# Read as write.config.SIPNET reads it: name in column 1, value in column 2
sipnet_param_file_values <- utils::read.table(args$sipnet_parameter_file) |>
  dplyr::select(sipnet_name = 1, file_value = 2)

storage_n_params <- site_info |>
  dplyr::distinct(site.pft) |>
  dplyr::mutate(
    params = purrr::map(
      file.path(args$pft_dir, site.pft),
      pft_sipnet_params,
      param_map = storage_n_param_map,
      param_file_values = sipnet_param_file_values
    )
  ) |>
  tidyr::unnest("params")
if (anyNA(storage_n_params$value)) {
  PEcAn.logger::logger.severe(
    "Storage N parameters missing from both the PFT and the parameter file:",
    storage_n_params |>
      dplyr::filter(is.na(value)) |>
      with(paste(site.pft, sipnet_name, sep = ":"))
  )
}
storage_n_params |>
  dplyr::group_by(site.pft) |>
  dplyr::group_walk(\(p, key) PEcAn.logger::logger.info(
    "Storage N parameters for", key$site.pft, ":",
    paste(p$sipnet_name, signif(p$value, 4), sep = " = ", collapse = ", ")
  ))

site_storage_n_params <- storage_n_params |>
  dplyr::select("site.pft", "sipnet_name", "value") |>
  tidyr::pivot_wider(
    names_from = "sipnet_name",
    values_from = "value",
    names_prefix = "sipnet_"
  ) |>
  dplyr::inner_join(
    site_info |> dplyr::distinct(site_id = id, site.pft),
    by = "site.pft"
  ) |>
  dplyr::select(-"site.pft")

ic_samples <- ic_samples |>
  dplyr::left_join(site_storage_n_params, by = "site_id") |>
  dplyr::mutate(
    plantStorageNInit = dplyr::if_else(
      force_zero_agb,
      0,
      leaf_flush_storage_n(
        wood_carbon_content = wood_carbon_content,
        leafGrowth = sipnet_leafGrowth,
        leafOnReallocFrac = sipnet_leafOnReallocFrac,
        leafCN = sipnet_leafCN,
        woodCN = sipnet_woodCN,
        fineRootFrac = sipnet_fineRootFrac,
        coarseRootFrac = sipnet_coarseRootFrac
      )
    )
  ) |>
  dplyr::select(-dplyr::starts_with("sipnet_"))

PEcAn.logger::logger.info(
  "Set plantStorageNInit = 0 in", sum(ic_samples$force_zero_agb),
  "bare start IC files"
)
veg_storage_n <- ic_samples$plantStorageNInit[!ic_samples$force_zero_agb]
if (length(veg_storage_n) > 0) {
  PEcAn.logger::logger.info(
    "Set plantStorageNInit from initial wood in", length(veg_storage_n),
    "vegetated start IC files: median",
    signif(stats::median(veg_storage_n, na.rm = TRUE), 3), "g N m-2, range",
    paste(signif(range(veg_storage_n, na.rm = TRUE), 3), collapse = " to ")
  )
}
if (anyNA(veg_storage_n)) {
  PEcAn.logger::logger.warn(
    sum(is.na(veg_storage_n)), "vegetated start IC files have no wood estimate",
    "and so no plantStorageNInit; their runs will use the parameter file value"
  )
}


# Units and long names for the variables written to the IC files:
# PEcAn standard variables plus Sipnet parameters that
# write.config.SIPNET reads from the IC file as is.
ic_var_map <- PEcAn.utils::standard_vars |>
  dplyr::select("Variable.Name", "Units", "Long.name", "Category") |>
  dplyr::bind_rows(tibble::tribble(
    ~Variable.Name,      ~Units,    ~Long.name,                       ~Category,
    "plantStorageNInit", "g N m-2", "Initial plant storage nitrogen", "Sipnet"
  ))

ic_names <- colnames(ic_samples)
written_names <- c("site_id", "replicate", ic_var_map$Variable.Name)
unwritten_names <- ic_names[!ic_names %in% written_names]
if (length(unwritten_names) > 0) {
  PEcAn.logger::logger.debug(
    "Not writing these nonstandard variables to the IC files:", unwritten_names
  )
  ic_samples <- ic_samples |> dplyr::select(-any_of(unwritten_names))
}

file.path(args$ic_outdir, site_info$id) |>
  unique() |>
  purrr::walk(dir.create, recursive = TRUE)

site_coords <- site_info |>
  dplyr::distinct(site_id = id, lat, lon)
stopifnot(!anyDuplicated(site_coords$site_id))

ic_samples |>
  dplyr::group_by(site_id, replicate) |>
  dplyr::group_walk(\(vals, key) {
    coords <- site_coords[site_coords$site_id == key$site_id, ]
    write_ic_netcdf(
      vals = vals,
      site_id = key$site_id,
      replicate = key$replicate,
      lat = coords$lat,
      lon = coords$lon,
      outdir = file.path(args$ic_outdir, key$site_id),
      var_map = ic_var_map
    )
  })

PEcAn.logger::logger.info("IC files written to", args$ic_outdir)
PEcAn.logger::logger.info("Done")
