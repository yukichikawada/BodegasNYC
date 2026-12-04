# TIGER/Line sample for the region street build script

A small cut of Census TIGER/Line 2026 for `scripts/test_build_region_streets.py` (#249 PR 0). No app
test reads these files.

- `tiger-sample-edges.shp` / `.dbf`: the 86 Los Angeles County edges (`tl_2026_06037_edges`) with at
  least one vertex in either of two windows: A, on Lancaster's south-west boundary next to Quartz Hill
  (lon -118.23433 to -118.22833, lat 34.64263 to 34.64863), and B, on SR-14 near Avenue M inside the
  city (lon -118.15600 to -118.15200, lat 34.64450 to 34.64850). Geometry is unchanged; the table
  keeps STATEFP, COUNTYFP, TLID, MTFCC, FULLNAME, TNIDF and TNIDT. Classes: S1400 55, S1200 15,
  S1630 8, S1100 4, P0001 3, S1740 1.
- `tiger-sample-places.shp` / `.dbf`: Lancaster (GEOID 0640130) and Quartz Hill from
  `tl_2026_06_place`, each polygon clipped to the two windows grown by 0.01 degrees.

Recorded on 2026-12-04 with `python3 scripts/test_build_region_streets.py --record` after one run
of `scripts/build-region-streets.py` filled `build/region-streets-cache/`. Recording again rewrites
these files and prints the sample's stamp, which `SAMPLE_STAMP` in the test file pins.
