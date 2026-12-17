#!/usr/bin/env bash
# install_sipnet.sh: Clone, compile, and symlink SIPNET.
#
# Usage: install_sipnet.sh <sipnet_src_dir> <sipnet_bin_dir> <symlink_dest> [<revision>]
#
#   sipnet_src_dir  Directory into which to clone the SIPNET repo (created if absent).
#   sipnet_bin_dir  Directory in which to store compiled binaries (created if absent).
#   symlink_dest    Path at which to create/update a symlink to the compiled binary.
#   revision        Optional git commit SHA or tag to build. Defaults to HEAD.
#
# A pinned revision is recorded in bin_dir/by-rev/<revision> the first time it
# is built. Later runs that find that alias symlink the binary and do not run
# git. Delete the alias to rebuild after a tag moves. Revisions that contain
# '/' or '..' are not recorded and are resolved with git on every run.
#
# Clone, fetch, checkout, and compile share one flock in the binary directory
# so concurrent callers do not fight over the shared source tree.

set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: install_sipnet.sh <sipnet_src_dir> <sipnet_bin_dir> <symlink_dest> [<revision>]" >&2
  exit 1
fi

# Likely only relevant on Macs: BSD's realpath does not have a -m option.
# Bailing to skip the mild annoyance of writing a portable workaround.
if [[ -z $(realpath -m / 2> /dev/null) ]]; then
  echo "install_sipnet: 'realpath -m' required but not available. Stopping."
  exit 1
fi

if ! command -v flock >/dev/null 2>&1; then
  echo "install_sipnet: flock is required but not available. Stopping." >&2
  exit 1
fi

SIPNET_SRC="$1"
BIN_DIR="$2"
LINK_DEST="$3"
REVISION="${4:-}"

# Single path segment only, so the alias cannot escape by-rev/.
alias_path() {
  case "$REVISION" in
    ""|"."|HEAD|*[/$'\n']*|*..*|-* ) return 1 ;;
  esac
  printf '%s\n' "${BIN_DIR}/by-rev/${REVISION}"
}

link_binary() {
  local binary="$1"
  local link_dir link_name
  # Canonicalize the parent only. realpath of the full destination follows an
  # existing symlink and would recreate the link in the binary directory.
  link_dir=$(realpath -m "$(dirname "$LINK_DEST")") || return
  link_name=$(basename "$LINK_DEST")
  mkdir -p "$link_dir" || return
  ln -sfnT "$binary" "${link_dir}/${link_name}" || return
  echo "install_sipnet: symlink ${link_dir}/${link_name} -> $binary"
}

cached_binary() {
  local cache_link target
  cache_link=$(alias_path) || return 1
  [[ -f "$cache_link" ]] || return 1
  target=$(realpath "$cache_link")
  [[ -f "$target" ]] || return 1
  printf '%s\n' "$target"
}

use_cached_binary() {
  local binary
  binary=$(cached_binary) || return 1
  echo "install_sipnet: binary already compiled at $binary"
  link_binary "$binary" || exit $?
}

record_alias() {
  local cache_link
  cache_link=$(alias_path) || return 0
  mkdir -p "${BIN_DIR}/by-rev"
  ln -sfn "$1" "$cache_link"
}

mkdir -p "$BIN_DIR"
BIN_DIR=$(realpath "$BIN_DIR")

if use_cached_binary; then
  exit 0
fi

# flock holds the lock until this subshell exits and closes fd 9.
(
  flock 9

  if use_cached_binary; then
    exit 0
  fi

  if [[ ! -d "$SIPNET_SRC" ]]; then
    echo "install_sipnet: cloning SIPNET into $SIPNET_SRC"
    git clone https://github.com/PecanProject/sipnet.git "$SIPNET_SRC"
  else
    echo "install_sipnet: SIPNET source already present at $SIPNET_SRC"
  fi

  # Checkout runs in this shell, not a command substitution, so a failure
  # aborts instead of falling through to rev-parse of the previous HEAD.
  git -C "$SIPNET_SRC" fetch --quiet
  if [[ -n "$REVISION" ]]; then
    git -C "$SIPNET_SRC" checkout --quiet "$REVISION"
  fi
  GIT_REV=$(git -C "$SIPNET_SRC" rev-parse --short HEAD)
  BINARY="${BIN_DIR}/sipnet_${GIT_REV}"

  if [[ ! -f "$BINARY" ]]; then
    echo "install_sipnet: compiling SIPNET revision $GIT_REV"
    (cd "$SIPNET_SRC" && make sipnet)
    mv "${SIPNET_SRC}/sipnet" "$BINARY"
    echo "install_sipnet: binary stored at $BINARY"
  else
    echo "install_sipnet: binary already compiled at $BINARY"
  fi

  record_alias "$BINARY"
  link_binary "$BINARY"
) 9>"${BIN_DIR}/.install.lock"
