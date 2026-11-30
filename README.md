# My Bodegas

<p align="center">
  <a href="https://apps.apple.com/us/app/my-bodegas/id6830464647">
    <img src="docs/readme/header.png" alt="The corner store, lit up. Every bodega in New York, on a map that gets out of the way. Two phones show the dark map of the West Village with bodega pins and a walked-streets trail.">
  </a>
</p>

A native iOS app for finding and sharing New York City bodegas: the corner
stores that Apple Maps and Google Maps treat as an afterthought. The map is
crowdsourced by the people who use them, with the things a business listing
never tells you: is there a cat, is there hot food, do they sell beer, lotto,
cigarettes, is there an ATM, and are the hours actually right.

Privacy policy: <https://yukichikawada.github.io/BodegasNYC/privacy/>
App Store: <https://apps.apple.com/us/app/my-bodegas/id6830464647> (released 2026-11-06)

## What it does

<p align="center">
  <img src="docs/readme/detail.png" width="30%" alt="Ask a regular. A bodega's detail screen with its data points and photos of the store cat.">
  <img src="docs/readme/onboarding.png" width="30%" alt="Built on the sidewalk. The first onboarding screen: every bodega has something.">
  <img src="docs/readme/streets-walked.png" width="30%" alt="Leave a trail. The map with the streets you have walked drawn in.">
</p>

- **A map of bodegas** near you, with pins clustered at low zoom and
  capsule labels at block zoom. Filters narrow the pins by data point or by
  name and address, and a search result flies the map to its pin. Tap a pin
  for the detail screen: the seven signature data points, hours, photos,
  rating and reviews.
- **Add a bodega** by dropping a pin or using your location, with a proximity
  check that catches duplicates before they are saved.
- **Photos, reviews and flags.** Anyone signed in can add photos (resized and
  re-encoded on device, so no camera or location metadata is uploaded), write
  a review, or flag a listing as closed or wrong.
- **Streets Walked**, an optional, off-by-default layer that records the
  streets you walk, including in the background, and highlights them on your
  own map. Raw GPS fixes are map-matched on device to the city's street
  centerlines, so a block counts as walked only when most of it was. Rides
  are filtered out using Motion & Fitness. The history stays on your phone
  unless you choose to share a walk, and a "Your Blocks" sheet shows what
  share of the city, and of each borough, you have walked.
- **Sign in with Apple** for contributing; browsing works signed out.
- Onboarding, a learn-by-doing first-run tutorial, custom map-to-detail
  transitions, and empty states with some personality. The design system is
  in [`DESIGN.md`](DESIGN.md).

## How it is built

- **SwiftUI and Swift 6** with strict concurrency on, targeting the current
  major iOS release. ViewModels are `@MainActor`; networking and the
  block-matching pipeline are actors and `async/await`.
- **MapKit** (`Map` and `MapContentBuilder`) for the map, with a custom
  walked-streets overlay rendered from per-tile masks.
- **Supabase** for the backend: Postgres with PostGIS for the nearby query,
  Supabase Auth with Sign in with Apple, Supabase Storage for photos, and
  row-level security on every table. Migrations live in
  [`supabase/migrations`](supabase/migrations); the one edge function,
  `delete-account` (account deletion and Sign in with Apple revocation), lives
  in [`supabase/functions`](supabase/functions) with its Deno tests.
- **SwiftData** for the on-device Streets Walked history.
- **NYC Open Data.** `scripts/build-street-segments.py` turns the city's
  street centerline dataset into the compact `nyc-streets.bin` the app ships
  for map matching.
- **Tests.** Swift Testing unit tests for the view models, matching rules and
  networking, plus UI tests that launch the app against fixture data through
  a `URLProtocol` instead of the network. `scripts/run-tests.sh` runs them on
  a pinned simulator.

The product thinking is in [`docs/PRD.md`](docs/PRD.md). Work is tracked as
GitHub issues; features ship as squash-merged pull requests, each reviewed
by a second automated reviewer in CI before merge. The app was built with
Claude Code; the working rules it follows are in [`CLAUDE.md`](CLAUDE.md).

## Repository layout

```
BodegasNYC/            App target
  App/                 App delegate, first-run state, UI-test fixtures (DEBUG only)
  Auth/                Supabase session store, Sign in with Apple
  Location/            Permission handling, WalkRecorder (background recording)
  Streets/             Street grid, block matching, walked-block store and overlay
  Media/               Photo re-encoding
  Networking/          Supabase services (bodegas, reviews, photos, flags, account)
  Models/  ViewModels/  Views/
  Resources/           nyc-streets.bin
BodegasNYCTests/       Unit tests (Swift Testing)
BodegasNYCUITests/     UI tests against fixture data
supabase/              Hosted project config, migrations and edge functions
  functions/           delete-account (Deno; `deno test` from its folder)
scripts/               Test runner, simulator helpers, street-data build
docs/                  PRD, release checklist, privacy policy (served by GitHub Pages)
```

## Running it

You need Xcode 26 on macOS. Open `BodegasNYC.xcodeproj`, pick a simulator and
run. The app talks to the hosted Supabase project; its URL and anon key are
build settings and the anon key is meant to ship in the client, with
row-level security doing the real access control. Sign in with Apple needs a
device or a simulator signed into an Apple Account.

Run the tests with:

```sh
scripts/run-tests.sh         # unit tests, a few seconds
scripts/run-tests.sh --ui    # plus the UI tests
```

Releases are built and uploaded by hand from Xcode; the steps are in
[`docs/RELEASE.md`](docs/RELEASE.md).
