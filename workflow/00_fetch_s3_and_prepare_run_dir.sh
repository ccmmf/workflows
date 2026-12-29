#!/usr/bin/env bash
# 00_fetch_s3_and_prepare_run_dir.sh: fetch demo data from S3 and prepare run directory.
# Invoked by the 'get-demo-data' command (for users who do not have local data).
# S3 URLs and path keys come from the workflow manifest; run dir and paths are passed as arguments.
#
# Requires: yq (mikefarah/yq), aws CLI
#
# Options (see --help): --repo-root (required); --manifest optional, defaults to <repo-root>/workflow/workflow_manifest.yaml

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: 00_fetch_s3_and_prepare_run_dir.sh [OPTIONS]

Fetch demo data from S3 and prepare the run directory. S3 URLs and path keys are
read from the workflow manifest. Run directory is either from --run-dir or from
run_dir in the file given by --config (relative paths resolved with --invocation-cwd).

Required:
  --repo-root PATH      Repo root (workflows directory). Script changes to this directory.

Run directory (one of):
  --run-dir PATH        Run directory (absolute, or relative to --repo-root).
  --config PATH         User YAML config file; script reads run_dir from it (use with --invocation-cwd).

Optional:
  --manifest PATH       Path to workflow_manifest.yaml (default: <repo-root>/workflow/workflow_manifest.yaml).
  --invocation-cwd PATH Required when using --config with a relative run_dir. Paths reported relative to this.
  --command NAME        Command name for manifest step lookup (default: get-demo-data).
  --step-index N        Step index in that command (default: 0).
  --aws-profile NAME    AWS CLI named profile to use for S3 access (default: magic).
  -h, --help            Print this help and exit.
EOF
}

RUN_DIR=""
CONFIG_FILE=""
REPO_ROOT=""
MANIFEST=""
COMMAND="get-demo-data"
STEP_INDEX="0"
INVOCATION_CWD=""
AWS_PROFILE="magic"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --run-dir)      [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --run-dir requires PATH." >&2; usage >&2; exit 1; }; RUN_DIR="$2"; shift 2 ;;
    --config)       [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --config requires PATH." >&2; usage >&2; exit 1; }; CONFIG_FILE="$2"; shift 2 ;;
    --repo-root)    [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --repo-root requires PATH." >&2; usage >&2; exit 1; }; REPO_ROOT="$2"; shift 2 ;;
    --manifest)     [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --manifest requires PATH." >&2; usage >&2; exit 1; }; MANIFEST="$2"; shift 2 ;;
    --command)      [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --command requires NAME." >&2; usage >&2; exit 1; }; COMMAND="$2"; shift 2 ;;
    --step-index)   [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --step-index requires N." >&2; usage >&2; exit 1; }; STEP_INDEX="$2"; shift 2 ;;
    --invocation-cwd) [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --invocation-cwd requires PATH." >&2; usage >&2; exit 1; }; INVOCATION_CWD="$2"; shift 2 ;;
    --aws-profile)  [[ $# -lt 2 ]] && { echo "00_fetch_s3_and_prepare_run_dir: --aws-profile requires NAME." >&2; usage >&2; exit 1; }; AWS_PROFILE="$2"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              echo "00_fetch_s3_and_prepare_run_dir: Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ -z "$REPO_ROOT" ]]; then echo "00_fetch_s3_and_prepare_run_dir: --repo-root is required." >&2; usage >&2; exit 1; fi
if [[ -z "$MANIFEST" ]]; then
  MANIFEST="${REPO_ROOT}/workflow/workflow_manifest.yaml"
fi

# Run directory: from --run-dir or from config file
if [[ -n "$CONFIG_FILE" ]]; then
  if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "00_fetch_s3_and_prepare_run_dir: Config file not found: $CONFIG_FILE" >&2
    exit 1
  fi
  RUN_DIR=$(yq eval '.run_dir' "$CONFIG_FILE") || { echo "00_fetch_s3_and_prepare_run_dir: yq failed to read .run_dir from config: $CONFIG_FILE" >&2; exit 1; }
  if [[ -z "$RUN_DIR" || "$RUN_DIR" == "null" ]]; then
    echo "00_fetch_s3_and_prepare_run_dir: run_dir not found or empty in config (expected .run_dir): $CONFIG_FILE" >&2
    exit 1
  fi
  if [[ "$RUN_DIR" != /* ]]; then
    if [[ -z "$INVOCATION_CWD" ]]; then
      echo "00_fetch_s3_and_prepare_run_dir: --invocation-cwd is required when run_dir in config is relative." >&2
      exit 1
    fi
    RUN_DIR="${INVOCATION_CWD}/${RUN_DIR}"
  fi
elif [[ -z "$RUN_DIR" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: Provide --run-dir or --config (with run_dir in the config file)." >&2
  usage >&2
  exit 1
fi

# Show path for user: relative to INVOCATION_CWD if under it, else absolute
report_path() {
  local abs_path="$1"
  if [[ -n "$INVOCATION_CWD" && "$abs_path" == "$INVOCATION_CWD"/* ]]; then
    echo "${abs_path#"$INVOCATION_CWD"/}"
  else
    echo "$abs_path"
  fi
}

if [[ ! -f "$MANIFEST" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: Manifest not found: $MANIFEST" >&2
  exit 1
fi

if ! command -v yq &>/dev/null; then
  echo "00_fetch_s3_and_prepare_run_dir: yq is required to read the manifest." >&2
  exit 1
fi

cd "$REPO_ROOT"

# Resolve a path relative to run_dir (RUN_DIR may be absolute or relative to REPO_ROOT).
resolve_run_path() {
  if [[ "$RUN_DIR" == /* ]]; then
    echo "${RUN_DIR}/${1}"
  else
    echo "${REPO_ROOT}/${RUN_DIR}/${1}"
  fi
}

# --- Read from manifest (endpoint, bucket, and per-resource key_prefix + filename) ---
s3_endpoint=$(yq eval '.s3.endpoint_url' "$MANIFEST")
s3_bucket=$(yq eval '.s3.bucket' "$MANIFEST")

# Build S3 key from key_prefix + filename (key_prefix may be empty or null from yq)
s3_key() {
  local prefix="$1"
  local name="$2"
  [[ "$prefix" == "null" || -z "$prefix" ]] && prefix=""
  if [[ -n "$prefix" ]]; then
    echo "${prefix}/${name}"
  else
    echo "$name"
  fi
}

# Artifact: bucket + key from s3.artifact_02
artifact_key_prefix=$(yq eval '.s3.artifact_02.key_prefix' "$MANIFEST")
artifact_filename=$(yq eval '.s3.artifact_02.filename' "$MANIFEST")
artifact_s3_key=$(s3_key "$artifact_key_prefix" "$artifact_filename")
artifact_s3_uri="s3://${s3_bucket}/${artifact_s3_key}"

# LandTrendr TIFs: bucket + key from s3.median_tif and s3.stdv_tif
median_key_prefix=$(yq eval '.s3.median_tif.key_prefix' "$MANIFEST")
median_filename=$(yq eval '.s3.median_tif.filename' "$MANIFEST")
stdv_key_prefix=$(yq eval '.s3.stdv_tif.key_prefix' "$MANIFEST")
stdv_filename=$(yq eval '.s3.stdv_tif.filename' "$MANIFEST")
median_s3_key=$(s3_key "$median_key_prefix" "$median_filename")
stdv_s3_key=$(s3_key "$stdv_key_prefix" "$stdv_filename")
median_s3_uri="s3://${s3_bucket}/${median_s3_key}"
stdv_s3_uri="s3://${s3_bucket}/${stdv_s3_key}"

landtrendr_paths_raw=$(yq eval '.paths.landtrendr_raw_files' "$MANIFEST")
# Split comma-separated; first segment = median, second = stdv
landtrendr_segment_1="${landtrendr_paths_raw%%,*}"
landtrendr_segment_2="${landtrendr_paths_raw#*,}"

# Output path keys for this step: create these dirs (from manifest step.outputs)
output_keys=$(yq eval '.steps["'"$COMMAND"'"] | .['"$STEP_INDEX"'].outputs | .[]' "$MANIFEST" 2>/dev/null || true)

# --- Resolve absolute run directory (for downloads and extract) ---
RUN_DIR_ABS=$(if [[ "$RUN_DIR" = /* ]]; then echo "$RUN_DIR"; else echo "$REPO_ROOT/$RUN_DIR"; fi)

# --- Create run directory and canonicalize so paths have no ".." (clean aws/tar output) ---
echo "00_fetch_s3_and_prepare_run_dir: Creating run directory and output dirs from manifest"
mkdir -p "$RUN_DIR_ABS"
RUN_DIR_ABS=$(cd "$RUN_DIR_ABS" && pwd)
RUN_DIR="$RUN_DIR_ABS"

while IFS= read -r path_key; do
  [[ -z "$path_key" ]] && continue
  path_value=$(yq eval '.paths["'"$path_key"'"]' "$MANIFEST" 2>/dev/null)
  [[ -z "$path_value" || "$path_value" == "null" ]] && continue
  resolved=$(resolve_run_path "$path_value")
  mkdir -p "$resolved"
done <<< "$output_keys"

# --- Download artifact tarball into run directory and extract ---
artifact_local="${RUN_DIR_ABS}/${artifact_filename}"
artifact_report=$(report_path "$artifact_local")
if [[ -f "$artifact_local" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: Artifact tarball already present in run dir: $artifact_report"
else
  echo "00_fetch_s3_and_prepare_run_dir: Downloading artifact from S3 into run directory"
  echo "00_fetch_s3_and_prepare_run_dir: Saving to: $artifact_report"
  (cd "$RUN_DIR_ABS" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$artifact_s3_uri" "$artifact_filename")
fi
echo "00_fetch_s3_and_prepare_run_dir: Extracting artifact into run directory"
tar -xzf "$artifact_local" -C "$RUN_DIR_ABS"

# --- Download LandTrendr TIFs if not present (paths from manifest: first=median, second=stdv) ---
seg1=$(echo "$landtrendr_segment_1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
seg2=$(echo "$landtrendr_segment_2" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

download_tif() {
  local seg="$1"
  local s3_uri="$2"
  local label="$3"
  [[ -z "$seg" ]] && return 0
  resolved=$(resolve_run_path "$seg")
  if [[ -f "$resolved" ]]; then
    echo "00_fetch_s3_and_prepare_run_dir: Already present: $(report_path "$resolved")"
  else
    local dest_dir dest_name
    dest_dir=$(dirname "$resolved")
    dest_name=$(basename "$resolved")
    mkdir -p "$dest_dir"
    echo "00_fetch_s3_and_prepare_run_dir: Downloading $label from S3"
    echo "00_fetch_s3_and_prepare_run_dir: Saving to: $(report_path "$resolved")"
    (cd "$dest_dir" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$s3_uri" "$dest_name")
  fi
}
download_tif "$seg1" "$median_s3_uri" "median TIF"
download_tif "$seg2" "$stdv_s3_uri" "stdv TIF"

# --- Download soil moisture tarball and extract ---
sm_key_prefix=$(yq eval '.s3.soil_moisture_tgz.key_prefix' "$MANIFEST")
sm_filename=$(yq eval '.s3.soil_moisture_tgz.filename' "$MANIFEST")
sm_s3_key=$(s3_key "$sm_key_prefix" "$sm_filename")
sm_s3_uri="s3://${s3_bucket}/${sm_s3_key}"
sm_local="${RUN_DIR_ABS}/${sm_filename}"
sm_report=$(report_path "$sm_local")
if [[ -f "$sm_local" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: Soil moisture tarball already present: $sm_report"
else
  echo "00_fetch_s3_and_prepare_run_dir: Downloading soil moisture data from S3"
  echo "00_fetch_s3_and_prepare_run_dir: Saving to: $sm_report"
  (cd "$RUN_DIR_ABS" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$sm_s3_uri" "$sm_filename")
fi
echo "00_fetch_s3_and_prepare_run_dir: Extracting soil moisture data into run directory"
tar -xzf "$sm_local" -C "$RUN_DIR_ABS"

# --- Example 3 (row crop): download example-3 input tarball and extract ---
ex3_key_prefix=$(yq eval '.s3.example3_input_data_tgz.key_prefix' "$MANIFEST")
ex3_filename=$(yq eval '.s3.example3_input_data_tgz.filename' "$MANIFEST")
ex3_s3_key=$(s3_key "$ex3_key_prefix" "$ex3_filename")
ex3_s3_uri="s3://${s3_bucket}/${ex3_s3_key}"
ex3_local="${RUN_DIR_ABS}/${ex3_filename}"
ex3_report=$(report_path "$ex3_local")
if [[ -f "$ex3_local" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: Example-3 input tarball already present: $ex3_report"
else
  echo "00_fetch_s3_and_prepare_run_dir: Downloading example-3 input tarball from S3"
  echo "00_fetch_s3_and_prepare_run_dir: Saving to: $ex3_report"
  (cd "$RUN_DIR_ABS" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$ex3_s3_uri" "$ex3_filename")
fi
echo "00_fetch_s3_and_prepare_run_dir: Extracting example-3 input tarball into run directory"
tar -xzf "$ex3_local" -C "$RUN_DIR_ABS"

# --- Example 3 (row crop): download CA-specific ERA5 archive and extract into data_raw/ ---
era5_ca_key_prefix=$(yq eval '.s3.era5_ca_nc_tgz.key_prefix' "$MANIFEST")
era5_ca_filename=$(yq eval '.s3.era5_ca_nc_tgz.filename' "$MANIFEST")
era5_ca_s3_key=$(s3_key "$era5_ca_key_prefix" "$era5_ca_filename")
era5_ca_s3_uri="s3://${s3_bucket}/${era5_ca_s3_key}"
era5_ca_local="${RUN_DIR_ABS}/${era5_ca_filename}"
era5_ca_report=$(report_path "$era5_ca_local")
if [[ -f "$era5_ca_local" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: ERA5 CA archive already present: $era5_ca_report"
else
  echo "00_fetch_s3_and_prepare_run_dir: Downloading ERA5 CA archive from S3"
  echo "00_fetch_s3_and_prepare_run_dir: Saving to: $era5_ca_report"
  (cd "$RUN_DIR_ABS" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$era5_ca_s3_uri" "$era5_ca_filename")
fi
echo "00_fetch_s3_and_prepare_run_dir: Extracting ERA5 CA archive into run directory"
mkdir -p "${RUN_DIR_ABS}/data_raw"
tar -xzf "$era5_ca_local" -C "${RUN_DIR_ABS}/data_raw"

# --- Example 3 (row crop): download inventory input tarball; extract into an isolated
# subdirectory (not run_dir root) since the archive's root also contains
# site_info.csv/template.xml/etc. that would collide with files staged elsewhere.
# Only sipnet.default.param is used, copied out to the manifest's param_template
# destination (paths.param_template). ---
inv_key_prefix=$(yq eval '.s3.inventory_inputs_tgz.key_prefix' "$MANIFEST")
inv_filename=$(yq eval '.s3.inventory_inputs_tgz.filename' "$MANIFEST")
inv_s3_key=$(s3_key "$inv_key_prefix" "$inv_filename")
inv_s3_uri="s3://${s3_bucket}/${inv_s3_key}"
inv_local="${RUN_DIR_ABS}/${inv_filename}"
inv_report=$(report_path "$inv_local")
if [[ -f "$inv_local" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: Inventory input tarball already present: $inv_report"
else
  echo "00_fetch_s3_and_prepare_run_dir: Downloading inventory input tarball from S3"
  echo "00_fetch_s3_and_prepare_run_dir: Saving to: $inv_report"
  (cd "$RUN_DIR_ABS" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$inv_s3_uri" "$inv_filename")
fi
inv_extract_dir="${RUN_DIR_ABS}/data_raw/inventory_inputs"
echo "00_fetch_s3_and_prepare_run_dir: Extracting inventory input tarball into $(report_path "$inv_extract_dir")"
mkdir -p "$inv_extract_dir"
tar -xzf "$inv_local" -C "$inv_extract_dir"

param_template_value=$(yq eval '.paths.param_template' "$MANIFEST")
param_template_dest=$(resolve_run_path "$param_template_value")
echo "00_fetch_s3_and_prepare_run_dir: Copying sipnet.default.param -> $(report_path "$param_template_dest")"
mkdir -p "$(dirname "$param_template_dest")"
cp -f "${inv_extract_dir}/magic-inventory-inputs-20260921/sipnet.default.param" "$param_template_dest"

# The 20260921 bundle sets plantStorageNInit to 0. Use PEcAn's template.param_v2
# default of 5 g N m-2 instead; it is only a fallback, since 02_ic_build.R writes
# plantStorageNInit into every IC file. TODO: set this in the next inputs bundle
# and drop this step.
storage_n_default=5
storage_n_old=$(awk '$1 == "plantStorageNInit" {print $2}' "$param_template_dest")
if [[ -z "$storage_n_old" ]]; then
  echo "00_fetch_s3_and_prepare_run_dir: No plantStorageNInit line in $(report_path "$param_template_dest")" >&2
  exit 1
fi
awk -v v="$storage_n_default" '
  $1 == "plantStorageNInit" {$2 = v}
  {print}
' "$param_template_dest" > "${param_template_dest}.tmp"
mv "${param_template_dest}.tmp" "$param_template_dest"
echo "00_fetch_s3_and_prepare_run_dir: Set plantStorageNInit ${storage_n_old} -> ${storage_n_default} in $(report_path "$param_template_dest")"

pft_map_value=$(yq eval '.paths.pft_map' "$MANIFEST")
pft_map_dest=$(resolve_run_path "$pft_map_value")
echo "00_fetch_s3_and_prepare_run_dir: Copying crop2pft.csv -> $(report_path "$pft_map_dest")"
mkdir -p "$(dirname "$pft_map_dest")"
cp -f "${inv_extract_dir}/magic-inventory-inputs-20260921/crop2pft.csv" "$pft_map_dest"

# --- Example 3 (row crop): download parcels-consolidated.gpkg and crops_all_years.parq ---
# NOTE: do not grab the sibling `parcels.gpkg` at the same prefix -- similarly
# named/sized but the wrong file. build_site_info.R and 02_ic_build.R both
# default to parcels-consolidated.gpkg specifically.
crops_v41_dir="${RUN_DIR_ABS}/data_raw/management/crops/v4.1"
mkdir -p "$crops_v41_dir"

download_single_file() {
  local manifest_key="$1" label="$2"
  local key_prefix filename s3_key_val s3_uri local_path
  key_prefix=$(yq eval ".s3.${manifest_key}.key_prefix" "$MANIFEST")
  filename=$(yq eval ".s3.${manifest_key}.filename" "$MANIFEST")
  s3_key_val=$(s3_key "$key_prefix" "$filename")
  s3_uri="s3://${s3_bucket}/${s3_key_val}"
  local_path="${crops_v41_dir}/${filename}"
  if [[ -f "$local_path" ]]; then
    echo "00_fetch_s3_and_prepare_run_dir: ${label} already present: $(report_path "$local_path")"
  else
    echo "00_fetch_s3_and_prepare_run_dir: Downloading ${label} from S3"
    echo "00_fetch_s3_and_prepare_run_dir: Saving to: $(report_path "$local_path")"
    (cd "$crops_v41_dir" && aws s3 cp --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" "$s3_uri" "$filename")
  fi
}
download_single_file "parcels_gpkg" "parcels-consolidated.gpkg"
download_single_file "crops_all_years_parq" "crops_all_years.parq"

# --- Example 3 (row crop): sync management event sources (harvest/irrigation/phenology/planting/tillage) ---
# Excludes mslsp/ (unused), crops/ (parcels-consolidated.gpkg/crops_all_years.parq handled above), and session1/-session3/ (unused).
mgmt_events_key_prefix=$(yq eval '.s3.management_events.key_prefix' "$MANIFEST")
mgmt_events_s3_uri="s3://${s3_bucket}/${mgmt_events_key_prefix}/"
mgmt_raw_dir_value=$(yq eval '.paths.raw_parquet_dir' "$MANIFEST")
mgmt_raw_dir=$(resolve_run_path "$mgmt_raw_dir_value")
mkdir -p "$mgmt_raw_dir"
echo "00_fetch_s3_and_prepare_run_dir: Syncing management event sources from S3 into $(report_path "$mgmt_raw_dir")"
aws s3 sync --profile "$AWS_PROFILE" --endpoint-url "$s3_endpoint" \
  --exclude 'mslsp/*' --exclude 'crops/*' --exclude 'session1/*' --exclude 'session2/*' --exclude 'session3/*' \
  "$mgmt_events_s3_uri" "$mgmt_raw_dir"

echo "00_fetch_s3_and_prepare_run_dir: Done."
