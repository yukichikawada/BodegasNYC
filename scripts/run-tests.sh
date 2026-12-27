#!/bin/bash
# Run the BodegasNYC test suite against a pinned, reused simulator.
#
# This is the only supported way to run tests in this repo (see CLAUDE.md).
# It exists to fix recurring problems observed running `xcodebuild test`
# ad hoc: an ambiguous destination spinning up "Clone N of <device>"
# simulators, and slow or hung UI-test runs on those clones.
#
# Usage: scripts/run-tests.sh [--ui] [--only <names>] [timeout_seconds]
#   --ui                  also run BodegasNYCUITests (all of it, ~655 s).
#   --only <names>        run only these UI tests, plus the unit target.
#                         Comma-separated, or repeat the option. A name is a
#                         class (RecapUITests) or Class/testMethod
#                         (RecapUITests/testFoo). Implies --ui and keeps its
#                         cap. A name with no matching `class X: XCTestCase`
#                         (or `func test...(` in that class's file) under
#                         BodegasNYCUITests/ fails before the lock or build.
#                         The method check reads the whole file, so a method
#                         of another class in the same file would pass; no
#                         file holds two test classes today.
#                         Example: --only RecapUITests,RecapCardUITests
#                         (~57 s of UI testing). See CLAUDE.md for when a
#                         subset is enough.
#   TEST_TIMEOUT_SECONDS env var overrides the default cap (480s / 8min, or
#   1200s / 20min with --ui: a cold build takes about 7 minutes before
#   testing starts, then the unit tests about 165 s and the UI tests about
#   655 s, 2026-12-27) too. The first run
#   after build/dd is cold (fresh checkout, worktree, toolchain change) compiles every package and
#   takes about 7 minutes before testing starts; pass 900 for that one on a
#   unit-only run (the --ui default of 1200 already covers it).
#
# Every run passes `-parallel-testing-enabled NO`, so every test runs on the
# pinned device itself and xcodebuild never clones it (#101). With parallel
# testing on, xcodebuild fanned --ui runs out to three fresh "Clone N of
# iPhone 17 Pro" devices and the first UI launch on a clone took ~60s; on
# 2026-11-04 the unit path's single clone hung at app install for the whole
# cap. Measured without clones on 2026-12-27 (#328): 165 s for the unit
# tests, 818 s for everything with --ui, after a warm build.
#
# Toolchain: on macOS 27.2 Xcode 26.6's `xcodebuild test` can no longer
# reach a simulator's instruments service ("DTServiceHubClient failed to
# bless service hub"; the runner hangs at install), while Xcode 27.2's can.
# So when Xcode 27.2 is installed and DEVELOPER_DIR is unset, this script
# runs under it. Set DEVELOPER_DIR yourself to override. Archives for the
# App Store still use Xcode 26.6 for 1.0 (docs/RELEASE.md).
#
# Clones live in xcodebuild's own device set
# (~/Library/Developer/XCTestDevices), not the default one, so the sweep
# below lists and deletes them with `simctl --set testing` (shut-down
# leftovers only; that set is shared machine-wide).
#
# The pinned device is shut down after the run if it was shut down before
# it (machine rule in ~/.claude/CLAUDE.md: a simulator stays booted only
# while it is in use); one that was already booted is left booted.
#
# The script holds the Mac's idle sleep and system sleep assertions
# (`caffeinate -i -s`; `pmset -g assertions` showed both, 2026-12-27) for as
# long as it runs, the wait for the lock included (#328). A closed lid can
# still put the Mac to sleep: keep it open, or the Mac on an external display,
# during a run. Two runs failed on unrelated tests ("Timed out while
# synthesizing event") on 2026-12-26 because it slept with the lid closed.
#
# DerivedData goes to build/dd inside this checkout (gitignored) rather than
# ~/Library/Developer/Xcode/DerivedData. Xcode keys the default location by
# project path, so every builder worktree used to leave a ~550 MB folder
# there that outlived the worktree; in-tree it dies with the worktree, and
# scripts/cleanup-worktrees.sh sweeps any older strays.
set -uo pipefail

cd "$(dirname "$0")/.."

# See the header: Xcode 27.2's toolchain for tests when it is installed.
XCODE_27_DEVELOPER_DIR="/Applications/Xcode_27.2.app/Contents/Developer"
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "$XCODE_27_DEVELOPER_DIR" ]; then
  export DEVELOPER_DIR="$XCODE_27_DEVELOPER_DIR"
fi

DEVICE_NAME="iPhone 17 Pro"

PROJECT="BodegasNYC.xcodeproj"
SCHEME="BodegasNYC"
DERIVED_DATA="build/dd"

UI_TEST_DIR="BodegasNYCUITests"

INCLUDE_UI_TESTS=0
TIMEOUT_ARG=""
ONLY_NAMES=()
ONLY_GIVEN=0

# `--only` values, comma-split and appended to ONLY_NAMES. Empty pieces
# (`--only ,`) are dropped; a run with none left is an error.
add_only_names() {
  ONLY_GIVEN=1
  local IFS=,
  local piece
  set -f # no globbing while splitting: a stray `*` stays a (bad) name
  for piece in $1; do
    piece="${piece// /}"
    [ -n "$piece" ] && ONLY_NAMES+=("$piece")
  done
  set +f
  return 0
}

only_missing_value() {
  echo "error: --only needs a value, e.g. --only RecapUITests,RecapCardUITests" >&2
  exit 2
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --ui|--include-ui-tests) INCLUDE_UI_TESTS=1 ;;
    --only)
      if [ "$#" -lt 2 ] || [ -z "$2" ] || [ "${2#-}" != "$2" ]; then
        only_missing_value
      fi
      add_only_names "$2"
      shift
      ;;
    --only=*)
      [ -n "${1#--only=}" ] || only_missing_value
      add_only_names "${1#--only=}"
      ;;
    -*)
      echo "error: unknown option '$1' (usage: scripts/run-tests.sh [--ui] [--only <names>] [timeout_seconds])" >&2
      exit 2
      ;;
    *) TIMEOUT_ARG="$1" ;;
  esac
  shift
done

# Declaration-line prefixes, so a comment or a word ending in "class" or
# "func" never matches. A class line is optional indentation, optional
# `final `, then `class <Name>: XCTestCase`. A method line is optional
# indentation and attributes/modifiers (`@MainActor`, `override`), then
# `func <name>(`.
CLASS_DECL_RE='^[[:space:]]*(final[[:space:]]+)?class[[:space:]]+'
FUNC_DECL_RE='^[[:space:]]*(@[A-Za-z_][A-Za-z0-9_]*[[:space:]]+)*([a-z]+[[:space:]]+)*func[[:space:]]+'

# UI test classes: every `class Name: XCTestCase` declared under
# BodegasNYCUITests/, one per line, sorted.
ui_test_classes() {
  grep -hE "${CLASS_DECL_RE}[A-Za-z_][A-Za-z0-9_]*[[:space:]]*:[[:space:]]*XCTestCase" "$UI_TEST_DIR"/*.swift \
    | sed -E 's/^[[:space:]]*(final[[:space:]]+)?class[[:space:]]+([A-Za-z0-9_]+).*/\2/' \
    | sort -u
}

only_name_error() {
  echo "error: $1" >&2
  echo "UI test classes under ${UI_TEST_DIR}/:" >&2
  ui_test_classes | sed 's/^/  /' >&2
  exit 2
}

# --only implies --ui. Each name is checked against the source before the
# lock is taken or anything builds, so a typo fails here instead of passing
# as a green run of zero UI tests.
ONLY_TESTING_ARGS=()
if [ "$ONLY_GIVEN" -eq 1 ] && [ "${#ONLY_NAMES[@]}" -eq 0 ]; then
  only_missing_value
fi
if [ "${#ONLY_NAMES[@]}" -gt 0 ]; then
  INCLUDE_UI_TESTS=1
  for name in "${ONLY_NAMES[@]}"; do
    case "$name" in
      */*/*) only_name_error "'$name': use Class or Class/testMethod" ;;
      */*) class_name="${name%%/*}"; method_name="${name#*/}" ;;
      *) class_name="$name"; method_name="" ;;
    esac
    if ! printf '%s' "$class_name" | grep -qE '^[A-Za-z_][A-Za-z0-9_]*$' \
      || { [ -n "$method_name" ] && ! printf '%s' "$method_name" | grep -qE '^[A-Za-z_][A-Za-z0-9_]*$'; }; then
      only_name_error "'$name' is not a valid Class or Class/testMethod name"
    fi
    class_file=$(grep -lE "${CLASS_DECL_RE}${class_name}[[:space:]]*:[[:space:]]*XCTestCase" "$UI_TEST_DIR"/*.swift | head -1)
    if [ -z "$class_file" ]; then
      only_name_error "no UI test class '${class_name}' under ${UI_TEST_DIR}/"
    fi
    if [ -n "$method_name" ]; then
      case "$method_name" in
        test*) ;;
        *) only_name_error "'${method_name}' is not a test method: XCTest runs only methods named test..." ;;
      esac
      if ! grep -qE "${FUNC_DECL_RE}${method_name}[[:space:]]*\(" "$class_file"; then
        only_name_error "no test method '${method_name}' in ${class_file} (class ${class_name})"
      fi
    fi
    ONLY_TESTING_ARGS+=("-only-testing:${UI_TEST_DIR}/${name}")
  done
fi

DEFAULT_TIMEOUT=480
[ "$INCLUDE_UI_TESTS" -eq 1 ] && DEFAULT_TIMEOUT=1200
TIMEOUT_SECONDS="${TEST_TIMEOUT_SECONDS:-${TIMEOUT_ARG:-$DEFAULT_TIMEOUT}}"

TIMEOUT_BIN=""
if command -v timeout >/dev/null 2>&1; then
  TIMEOUT_BIN="timeout"
elif command -v gtimeout >/dev/null 2>&1; then
  TIMEOUT_BIN="gtimeout"
else
  echo "error: neither 'timeout' nor 'gtimeout' found on PATH (brew install coreutils)" >&2
  exit 1
fi

# Hold the sleep assertions: see the header. `-w $$` ends it with this script
# however the script ends, a `kill -9` included; the EXIT trap below ends it
# at once. Its output goes nowhere, so that a caller reading this script's output
# through a pipe never waits for it.
caffeinate -i -s -w $$ >/dev/null 2>&1 &
CAFFEINATE_PID=$!

# Serialize concurrent invocations (e.g. from other worktrees of this same
# project) so two test runs never contend for the pinned device at once --
# that contention is what makes xcodebuild fall back to cloning a device.
LOCK_DIR="/tmp/bodega-run-tests.lock"
# Only a run that took the lock removes it: a waiter that times out must
# leave the holder's lock in place.
LOCK_HELD=0
cleanup() {
  if [ "$LOCK_HELD" -eq 1 ]; then
    rmdir "$LOCK_DIR" 2>/dev/null || true
  fi
  kill "$CAFFEINATE_PID" 2>/dev/null || true
}
trap cleanup EXIT

WAITED=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  if [ "$WAITED" -eq 0 ]; then
    echo "another run-tests.sh is in progress, waiting for lock..." >&2
  fi
  sleep 2
  WAITED=$((WAITED + 2))
  if [ "$WAITED" -ge "$TIMEOUT_SECONDS" ]; then
    echo "error: timed out after ${TIMEOUT_SECONDS}s waiting for lock ${LOCK_DIR}" >&2
    exit 1
  fi
done
LOCK_HELD=1

# Only shut-down leftovers: the testing device set is shared by every
# project's xcodebuild on this Mac, so a booted clone is someone's live run.
sweep_clones() {
  xcrun simctl --set testing list devices 2>/dev/null \
    | grep -E "Clone [0-9]+ of " \
    | grep -F "(Shutdown)" \
    | grep -oE "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}" \
    | while read -r udid; do
        xcrun simctl --set testing delete "$udid" >/dev/null 2>&1 || true
      done
}

sweep_clones

DEVICE_UDID=$(xcrun simctl list devices \
  | grep -F "${DEVICE_NAME} (" \
  | grep -oE "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}" \
  | head -1)

if [ -z "$DEVICE_UDID" ]; then
  echo "error: could not find simulator '${DEVICE_NAME}' via simctl" >&2
  exit 1
fi

# Recorded inside the lock, before this run boots it: only a device that
# was shut down beforehand gets shut down again afterwards.
WAS_SHUTDOWN=0
if xcrun simctl list devices | grep -F "$DEVICE_UDID" | grep -qF "(Shutdown)"; then
  WAS_SHUTDOWN=1
fi

xcrun simctl boot "$DEVICE_UDID" >/dev/null 2>&1 || true

# No parallel testing on either path, so no clones: see the header (#101).
TEST_ARGS=(-parallel-testing-enabled NO)
if [ "$INCLUDE_UI_TESTS" -eq 0 ]; then
  TEST_ARGS+=(-only-testing:BodegasNYCTests)
elif [ "${#ONLY_TESTING_ARGS[@]}" -gt 0 ]; then
  # A subset run keeps the unit target: it takes seconds.
  TEST_ARGS+=(-only-testing:BodegasNYCTests "${ONLY_TESTING_ARGS[@]}")
fi

"$TIMEOUT_BIN" "$TIMEOUT_SECONDS" xcodebuild test \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -destination "platform=iOS Simulator,id=${DEVICE_UDID}" \
  -destination-timeout 60 \
  -derivedDataPath "$DERIVED_DATA" \
  -skipPackagePluginValidation \
  ${TEST_ARGS[@]+"${TEST_ARGS[@]}"} # guarded: macOS bash 3.2 + `set -u` treats an empty array as unbound
EXIT_CODE=$?

# Machine rule (~/.claude/CLAUDE.md): a simulator stays booted only while
# its lane is building or testing. Only if this run booted it (a device
# someone booted on purpose stays as it was), and inside the lock, so it
# can never shut down a device another lane's run has just booted.
if [ "$WAS_SHUTDOWN" -eq 1 ]; then
  xcrun simctl shutdown "$DEVICE_UDID" >/dev/null 2>&1 || true
fi

sweep_clones

if [ "$EXIT_CODE" -eq 124 ]; then
  echo "error: test run killed after ${TIMEOUT_SECONDS}s timeout" >&2
fi

exit "$EXIT_CODE"
