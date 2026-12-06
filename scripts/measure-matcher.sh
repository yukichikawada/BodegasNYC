#!/bin/bash
# Builds the app's matcher and street grid code alone, optimized, for this
# Mac and times a region 2 match of the made-up driving history the scale
# test uses, against the loop as main had it before #251 PR B2.
#
# A stand-in for a Release build: the scale test runs Debug on the simulator,
# and neither is the owner's phone. SwiftData (the reads and saves of a
# rebuild) is not in it.
#
# Usage: scripts/measure-matcher.sh [--bay] [fixes ...]   (default 100000 250000 1000000)
#   --bay times region 3, the Bay Area's file (#252 PR B), instead of region 2.
# Builds into build/matcher-measure (gitignored). Runs swiftc, not
# xcodebuild, and boots no simulator.
set -euo pipefail

cd "$(dirname "$0")/.."

OUT="build/matcher-measure"
mkdir -p "$OUT"

STREETS="BodegasNYC/Streets"
xcrun swiftc -O -swift-version 6 \
  -o "$OUT/measure" \
  scripts/matcher-measure/main.swift \
  scripts/matcher-measure/Stubs.swift \
  "$STREETS"/BlockMatcher.swift \
  "$STREETS"/BlockMatcher+ByDay.swift \
  "$STREETS"/BlockMatcher+Driving.swift \
  "$STREETS"/BlockMatcher+Session.swift \
  "$STREETS"/WalkedDayKey.swift \
  "$STREETS"/StreetGrid.swift \
  "$STREETS"/StreetGrid+Leg.swift \
  "$STREETS"/StreetGridFile.swift \
  "$STREETS"/StreetGridCells.swift \
  "$STREETS"/GridVertices.swift \
  "$STREETS"/SegmentFilter.swift \
  "$STREETS"/AreaCellMask.swift

"$OUT/measure" "$@"
