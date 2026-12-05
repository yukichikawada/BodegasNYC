# grid-results

What `StreetGrid` answered on `main` at 8c59d99 (#251 PR A2), before its
arrays were changed to hold less memory. `StreetGridIdentityTests` checks
every later grid against these files; see `BodegasNYCTests/StreetGridResults.swift`
for how the queries are drawn (SplitMix64 seeded per grid) and what the
digests cover.

Written by the same test on 8c59d99's code with:

```sh
TEST_RUNNER_BODEGAS_WRITE_GRID_RESULTS="$PWD/BodegasNYCTests/Fixtures/grid-results" scripts/run-tests.sh
```

| File | Grid | Queries |
| --- | --- | --- |
| `grid-results-1.bin` | `nyc-streets.bin` (region 1) | 20,000 |
| `grid-results-2.bin` | `la-county-streets.bin` (region 2) | 20,000 |
| `grid-results-3.bin` | `Fixtures/lancaster-format-2/lancaster-format-2.bin` | 2,000 |

Layout, little-endian: `GRR1`, a grid count (1), then per grid its tag
(UInt8), query count (UInt32), the grid digest and the snap digest
(32 bytes each, SHA-256), and one 20-byte record per query: the block index
(UInt32, `0xFFFFFFFF` for no match), the fraction's bits and the distance's
bits (UInt64 each).

Rewrite these only on purpose: they are the proof that a change to how the
grid is stored changed no answer. A change that should move answers (a new
street file, a matching rule) rewrites them in its own PR and says so.
