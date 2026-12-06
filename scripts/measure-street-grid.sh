#!/bin/bash
# Builds the app's street grid code alone, optimized, for this Mac and
# measures each bundled street file: footprint added by a load, the grid's
# arrays by name, load time (three loads) and 200,000 lookups (#251 PR A2).
#
# A stand-in for a Release build: the unit tests run Debug on the simulator
# (StreetGridMemoryTests), and neither is the owner's phone.
#
# Usage: scripts/measure-street-grid.sh [street file.bin ...]
#   defaults to BodegasNYC/Resources/nyc-streets.bin and la-county-streets.bin.
# Builds into build/street-grid-measure (gitignored). Runs swiftc, not
# xcodebuild, and boots no simulator.
set -euo pipefail

cd "$(dirname "$0")/.."

OUT="build/street-grid-measure"
mkdir -p "$OUT"

STREETS="BodegasNYC/Streets"
xcrun swiftc -O -swift-version 6 \
  -o "$OUT/measure" \
  scripts/street-grid-measure/main.swift \
  scripts/street-grid-measure/Stubs.swift \
  "$STREETS"/StreetGrid.swift \
  "$STREETS"/StreetGridFile.swift \
  "$STREETS"/StreetGridCells.swift \
  "$STREETS"/GridVertices.swift \
  "$STREETS"/SegmentFilter.swift \
  "$STREETS"/AreaCellMask.swift

if [ "$#" -eq 0 ]; then
  set -- BodegasNYC/Resources/nyc-streets.bin BodegasNYC/Resources/la-county-streets.bin
fi
"$OUT/measure" "$@"
