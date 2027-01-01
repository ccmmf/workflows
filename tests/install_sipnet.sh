#!/usr/bin/env bash
# Behavior tests for tools/install_sipnet.sh.
# Uses a local git repo and a fake make, so nothing is cloned or compiled.
set -euo pipefail

SCRIPT=$(realpath "$(dirname "$0")/../tools/install_sipnet.sh")
ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT

ORIGIN="$ROOT/origin"
SRC="$ROOT/sipnet_src"
BIN="$ROOT/bins"
MAKE_SHIM="$ROOT/make-shim"
GIT_SHIM="$ROOT/git-shim"
MAKE_LOG="$ROOT/make.log"
GIT_LOG="$ROOT/git.log"
ORIG_PATH="$PATH"

fail() {
  echo "FAIL: $*" >&2
  local i
  for i in 1 2 3; do
    if [[ -f "$ROOT/err${i}" ]]; then
      echo "--- run $i stderr ---" >&2
      cat "$ROOT/err${i}" >&2
      echo "--- run $i stdout ---" >&2
      cat "$ROOT/out${i}" >&2
    fi
  done
  exit 1
}

git_repo() {
  git -c user.email=test@example.com -c user.name=test "$@"
}

mkdir -p "$ORIGIN" "$MAKE_SHIM" "$GIT_SHIM"
git_repo init -b main "$ORIGIN" >/dev/null
printf 'a\n' > "$ORIGIN/file.txt"
git_repo -C "$ORIGIN" add file.txt
git_repo -C "$ORIGIN" commit -q -m init
git_repo -C "$ORIGIN" tag v2.2.0
git_repo clone -q "$ORIGIN" "$SRC"
git_repo -C "$SRC" config maintenance.auto false
SHORT=$(git_repo -C "$SRC" rev-parse --short HEAD)

cat > "$MAKE_SHIM/make" << EOF
#!/bin/sh
if ! mkdir "$ROOT/make.lock" 2>/dev/null; then
  echo "make overlapped another make" >&2
  exit 1
fi
echo "make" >> "$MAKE_LOG"
sleep 0.3
rmdir "$ROOT/make.lock"
printf '#!/bin/sh\nprintf "fake\\n"\n' > sipnet
chmod +x sipnet
EOF

cat > "$GIT_SHIM/git" << EOF
#!/bin/sh
echo "git \$*" >> "$GIT_LOG"
exit 99
EOF
chmod +x "$MAKE_SHIM/make" "$GIT_SHIM/git"

run_install() {
  local id="$1" src="$2" path_prefix="$3"
  set +e
  PATH="${path_prefix}:$ORIG_PATH" "$SCRIPT" "$src" "$BIN" "$ROOT/run${id}/sipnet.git" v2.2.0 \
    >"$ROOT/out${id}" 2>"$ROOT/err${id}"
  echo $? > "$ROOT/status${id}"
  set -e
}

wait_three() {
  local pids=("$@") pid
  for pid in "${pids[@]}"; do
    wait "$pid" || true
  done
}

assert_success_and_same_binary() {
  local i target
  for i in 1 2 3; do
    [[ $(cat "$ROOT/status${i}") -eq 0 ]] || fail "run $i exited $(cat "$ROOT/status${i}")"
    [[ -L "$ROOT/run${i}/sipnet.git" ]] || fail "run $i did not create a symlink"
    [[ ! -s "$ROOT/err${i}" ]] || fail "run $i produced stderr"
    grep -q "${ROOT}/run${i}/sipnet.git ->" "$ROOT/out${i}" || fail "run $i did not link the requested path"
  done
  target=$(realpath "$ROOT/run1/sipnet.git")
  [[ "$target" == "$BIN/sipnet_${SHORT}" ]] || fail "symlink target $target is not sipnet_${SHORT}"
  [[ $(realpath "$ROOT/run2/sipnet.git") == "$target" ]] || fail "run 2 linked a different binary"
  [[ $(realpath "$ROOT/run3/sipnet.git") == "$target" ]] || fail "run 3 linked a different binary"
}

echo "1. three cold installs share one binary and do not overlap make"
pids=()
for i in 1 2 3; do
  run_install "$i" "$SRC" "$MAKE_SHIM" &
  pids+=($!)
done
wait_three "${pids[@]}"
assert_success_and_same_binary
[[ $(grep -c '^make$' "$MAKE_LOG") -eq 1 ]] || fail "expected one compile, got $(cat "$MAKE_LOG")"
[[ -f "$BIN/by-rev/v2.2.0" ]] || fail "revision alias was not recorded"
[[ $(realpath "$BIN/by-rev/v2.2.0") == "$BIN/sipnet_${SHORT}" ]] || fail "alias points at the wrong binary"

echo "2. once the revision is cached, later installs do not run git"
: > "$GIT_LOG"
pids=()
for i in 1 2 3; do
  run_install "$i" "$ROOT/no-such-src" "$GIT_SHIM" &
  pids+=($!)
done
wait_three "${pids[@]}"
assert_success_and_same_binary
[[ ! -s "$GIT_LOG" ]] || fail "cached install invoked git: $(cat "$GIT_LOG")"
for i in 1 2 3; do
  grep -q 'binary already compiled' "$ROOT/out${i}" || fail "run $i did not report the cached binary"
done

echo "3. a bad revision aborts before creating the symlink"
bad_link="$ROOT/bad/sipnet.git"
set +e
PATH="$ORIG_PATH" "$SCRIPT" "$SRC" "$BIN" "$bad_link" not-a-real-rev >"$ROOT/bad.out" 2>"$ROOT/bad.err"
bad_status=$?
set -e
[[ "$bad_status" -ne 0 ]] || fail "bad revision exited 0"
[[ ! -e "$bad_link" ]] || fail "bad revision still created a symlink"
grep -Eq 'fatal:|error:' "$ROOT/bad.err" || fail "bad revision did not report a git error"

echo "4. an unpinned install still symlinks the current HEAD"
head_link="$ROOT/head/sipnet.git"
PATH="$ORIG_PATH" "$SCRIPT" "$SRC" "$BIN" "$head_link" >"$ROOT/head.out" 2>"$ROOT/head.err"
[[ -L "$head_link" ]] || fail "unpinned install did not create a symlink"
[[ $(realpath "$head_link") == "$BIN/sipnet_${SHORT}" ]] || fail "unpinned install linked the wrong binary"
grep -q 'index.lock' "$ROOT/head.err" && fail "unpinned install reported an index.lock error"

echo "5. warm install propagates symlink creation errors"
mkdir -p "$ROOT/blocked/sipnet.git"
set +e
PATH="$GIT_SHIM:$ORIG_PATH" "$SCRIPT" "$ROOT/no-such-src" "$BIN" "$ROOT/blocked/sipnet.git" v2.2.0 \
  >"$ROOT/blocked.out" 2>"$ROOT/blocked.err"
link_status=$?
set -e
[[ "$link_status" -ne 0 ]] || fail "blocked symlink exited 0"
[[ ! -s "$GIT_LOG" ]] || fail "failed warm linking invoked git"
[[ -d "$ROOT/blocked/sipnet.git" ]] || fail "blocked destination was modified"

echo "ok"
