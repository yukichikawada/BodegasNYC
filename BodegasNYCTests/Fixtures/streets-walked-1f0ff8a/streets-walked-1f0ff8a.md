# Streets Walked store, schema of main 1f0ff8a

`streets-walked-1f0ff8a.store` is a real SwiftData store written by the Streets Walked schema as it
stood on main at 1f0ff8a (`WalkedPoint` with `storedRide` and `importBatch`, `WalkedBlock`,
`WalkedMatchState`, `WalkedDayBlock`, `WalkedDay`), with day index version 2, before #249 PR 1
added the region-keyed tables (eng A10: PR 1's first commit, before any model change).

How it was produced: a throwaway unit test (not committed), run through `scripts/run-tests.sh` on
2026-12-04 at 1f0ff8a, opened a file-backed `ModelContainer(for: Schema(StreetsWalkedSchema.models))`
and, on the bundled `nyc-streets.bin`, saved the first 40 fixes of
`WalkedBlocksPerformanceTests.manhattanWalk(fixes: 60, grid:)`, ran a `WalkedBlockStore` pass
(a rebuild, `activity: .unavailable`, `now` 30 days after `StreetFixtures.baseDate`, so it records
an estimate), then saved the last 20 fixes moved two days later and ran an incremental pass with
CoreMotion covering them and a ride over their second half. The store closed with an empty `-wal`,
and `sqlite3 ... "PRAGMA wal_checkpoint(TRUNCATE)"` returned `0|0|0`, so the `.store` file alone is
self-contained.

Contents: 60 `WalkedPoint`s, all matched, `storedRide` 0 on 41, 1 (walking) on 10, 2 (ride) on 9;
one `WalkedMatchState` with dataset stamp 1792226103 (the bundle's), day index version 2 and
estimate day 20270115; six `WalkedBlock`s with masks 3: 1023, 5: 1023, 6: 1023, 14: 511, 23: 511,
24: 511; eight `WalkedDayBlock`s (20270114: 3: 1023, 5: 1023, 6: 511; 20270115: 14: 511, 23: 63;
20270117: 6: 512, 23: 448, 24: 511); three `WalkedDay`s (20270114: 214.29489303092265 m,
20270115: 90.92942677059744 m, 20270117: 83.81417048962024 m).

`RegionCopyTests` copies it to a temporary directory before opening it. Never open it in place.
