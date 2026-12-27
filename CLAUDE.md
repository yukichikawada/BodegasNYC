# BodegasNYC

## Running tests

Always run tests via `scripts/run-tests.sh`, invoked with `run_in_background: true`. Never call `xcodebuild test` directly.

By default it only runs `BodegasNYCTests` (1,409 tests as of #328; 164.3 s of testing on a quiet Mac, 174.5 and 170.1 s in two runs with another project's simulator booted; 2026-12-27). Pass `--ui` to also run `BodegasNYCUITests`. Every run passes `-parallel-testing-enabled NO`, so every test runs on the pinned device and xcodebuild never clones it; with parallel testing on, it fanned out to fresh "Clone N of" devices, the first UI launch on a clone took about a minute (#101), and on 2026-11-04 the unit path's clone hung at app install for the whole cap. Measured without clones: 207 s for a warm build plus the unit run on a quiet Mac (2026-12-23), 903 and 862 s for a warm build plus the full `--ui` run with another project's simulator booted (2026-12-27); about 7 minutes before testing starts when `build/dd` is cold (an older figure) (pass `TEST_TIMEOUT_SECONDS=900` for that first run when it is unit-only; never lower a `--ui` run below its default). Caps: 8 minutes, 20 with `--ui`. The `--ui` cap stays at 20 minutes because the full run's tests took 839.5 and 810.8 s in two runs on 2026-12-27, and a cold build adds about 7 minutes: a cold full run on a busy Mac can still hit it, so build warm first. The pinned iPhone 17 Pro runs iOS 26.5 (as the result bundles of 2026-12-23 report), not 27.2, which is the toolchain and host. Since macOS 27.2 (2026-11-04) the script runs under Xcode 27.2's toolchain when it is installed (`DEVELOPER_DIR`, overridable): Xcode 26.6's `xcodebuild test` can no longer reach a simulator's instruments service on this host, though it still builds. Xcode 26.6 archived the 1.0.0 App Store builds; from 1.1.0 (2026-11-19) archives use Xcode 27.2 too, and 26.6 is no longer installed (`docs/RELEASE.md`). Xcode 27 replaces Simulator.app with DeviceHub; `simctl` is unchanged. UI tests launch the app with `-UITestFixtures` (DEBUG only, `BodegasNYC/App/UITestFixtures.swift`), which serves a fixture bodega through a `URLProtocol` instead of the network, plus `-firstRun.hasCompletedOnboarding YES` to skip onboarding; they never touch the hosted database.

The full UI suite runs serially, 665.0 and 640.7 s of UI testing for 34 tests in two runs with another project's simulator booted, the first with that project's build going at the start too (#328, 2026-12-27; 39 launches and the returns from the background are 23 percent of it), and with the unit run 839.5 and 810.8 s of testing in all. Before #328 it was 57 tests on 64 launches, 721.1 s of UI testing and about 885 s in all, on a quiet Mac the same day. So a builder iterating on one area runs only that area's UI test classes with `--only` (comma-separated, or repeat the option; a name is a class or `Class/testMethod`). It implies `--ui`, keeps the `--ui` cap, and still runs the unit target. A name with no matching class or method under `BodegasNYCUITests/` fails before the lock and the build, listing the valid classes. Tests share launches, so some of a class's checks run in another class: pass every class in the area's row of the table below. The full suite is still what covers everything. Example: `scripts/run-tests.sh --only RecapUITests,RecapCardUITests` is about 57 s of UI testing after the build and the unit run (56.7 and 57.3 s within the two full runs above). A subset is enough while iterating; the full `--ui` suite is required once in QA before merge, and also during building whenever a change touches code every UI test passes through: app launch, `UITestFixtures`, the map/browse root, shared UI-test helpers, or `scripts/run-tests.sh` itself.

| Area | Classes to pass to `--only` |
|---|---|
| Regions | `RegionUITests`, `RegionDistanceUITests`, `LosAngelesUITests`, `RecapUITests` (New York history with the map on Lancaster), `BodegasNYCUITests` (Rewind keeps its day), `MilestonesUITests` (outside every region with no history) |
| Milestones | `MilestonesUITests`, `MilestoneMomentUITests` (also the record in Your Blocks and the notification row), `MilestoneNotificationsUITests` |
| Neighborhoods | `NeighborhoodsUITests` |
| Bottom cards | `BottomCardUITests`, `RecapCardUITests`, `MilestonesUITests` (streets banner), `BodegasNYCUITests` (add tip at the default size), `FiltersSearchUITests` (search miss card) |
| Settings menu | `SettingsMenuUITests` (with history), `FiltersSearchUITests` (without history, version row), `MilestoneMomentUITests` (notifications item) |
| Floating buttons | `SettingsMenuUITests`, `FiltersSearchUITests`, `BottomCardUITests`, `LocateMeUITests` |
| Top bar | `SettingsMenuUITests`, `BottomCardUITests` |
| Rewind and recap | `RecapUITests`, `RecapCardUITests`, `BottomCardUITests` (Rewind at the largest text size), `BodegasNYCUITests` (Rewind keeps its day), `LosAngelesUITests` |
| Detail, photos, data points | `BodegasNYCUITests`, `DataPointsUITests` |
| Your Walks, sharing, export, import, intro | `BodegasNYCUITests`, `ShareWalkUITests`, `SharedWalkUITests`, `FiltersSearchUITests` (the intro from the floating button), `LosAngelesUITests` (the calendar with drives) |

Five old class names fail with `--only`: `SettingsVersionUITests` and `RewindUITests` (#311), and `FloatingButtonsUITests`, `NeighborhoodMilestoneUITests` and `HistoryFileLandingUITests` (#328). The name of an old test that is now a part fails as `Class/testMethod` too: it is only the name of an activity, so pass the class, or the merged test that has the part.

A new UI test follows the conventions that brought the suite there (#236). Wait with the helpers in `BodegasNYCUITests/UITestWaits.swift` (`waitUntilExists`, `waitUntilGone`, `waitUntil(label:)`, `waitUntil(value:)`, `waitUntilEnabled`, `waitUntilHittable`, and `waitUntil(_:timeout:_:)` for any other condition), never `waitForExistence` or a predicate expectation: XCUITest's own waits first check about a second in, even when the element is already there, while the helpers check at once and then every 0.1 s up to the same timeout. Tap a floating map button or a bottom card's button with `tapAtRest()` from the same file, not `tap()`: a card that slides in moves the buttons (a SwiftUI animation, which `-UITestNoAnimations` leaves on), and a tap sent meanwhile is lost without an error (#300). Go back from a pushed screen with `tapBack(app, from:to:)`, which taps that screen's own Back button and asserts the screen it returns to, never `app.navigationBars.buttons.element(boundBy: 0)`: under a sheet that query is the map's covered Filters button, and the tap only reaches Back while the two happen to overlap (#305). Two more from that file cover what those old waits used to give by accident: set the orientation with `rotate(app, to:)`, which waits until the window has the new shape, sits at the origin and has stopped moving (elements that exist in both orientations exist at once, mid-rotation); and when asserting that something does not appear or change after a wait, use `staysFalse(for: 1) { ... }`, which fails if the condition holds at any point in that second, instead of a bare `XCTAssertFalse(x.exists)` that now runs milliseconds after the wait. Launch with `UITestLaunch.noAnimations` from `BodegasNYCUITests/UITestLaunch.swift`, which passes `-UITestNoAnimations` (DEBUG and `-UITestFixtures` only: `UIView.setAnimationsEnabled(false)`), so the wait for the app to go idle after a tap is about 0 s instead of 0.7 to 2.3 s. Tests that start from the same launch arguments can share one launch, each old test a part in an `XCTContext.runActivity` named after it, so a failure still names the part: every part but the last must leave the screen and state as a fresh launch has them, and a part that leaves state behind (a sheet up, a menu open) goes last. A merged test stops at its first failed part (`continueAfterFailure = false`), so the parts after it do not report until that one is fixed. A part whose launch belongs to another class is a static function of an enum beside its old tests (`FloatingButtonsParts`, `TopBarParts`, `RewindParts`, `DataPointsParts`, `BottomCardParts`, `RegionParts`, `SettingsMenuParts`, `MilestonesParts`, `MilestoneNotificationParts`, `NeighborhoodMilestoneParts`). States that each took a launch can share one too (#328): `leaveAndReturn(app)` from `UITestWaits.swift` sends the app to the background and back in about a second, and the DEBUG `-UITest...OnReturn` arguments change what it comes back to (`-UITestMilestoneCardOnReturn`, `-UITestMapCenterOnReturn`, `-UITestImportAgainOnReturn`). A check of what the app reads at launch keeps a launch of its own. Ask for a row that opens something with `app.buttons[id]`, not `app.descendants(matching: .any)[id]`: the button and its label can both carry the identifier, and `isHittable` on two matches is false without an error. `scripts/ui-test-profile.py <bundle.xcresult>` prints where a run's time went, per class and by kind (launch, waits, taps, gestures), with timelines for named tests.

Unit tests run one at a time too, so a slow one costs every run (#311). Cases that each build their own store or matcher go through `inParallel` in `BodegasNYCTests/TestSupport.swift`, which runs them side by side inside one test; not bodies that only run the matcher, which got slower that way (2.9 s to 14.5 s and 12.7 s to 30.1 s on one shared grid, and 11.4 s to 14.2 s with a grid each; 2026-12-23). Read a bundled street file through the shared loader rather than parsing it again, unless the parse is what is tested.

The script holds the Mac's idle sleep and system sleep assertions for as long as it runs (`caffeinate -i -s -w` on its own process, gone when the script ends however it ends; `pmset -g assertions` showed both, 2026-12-27; #328), so a test run needs no `caffeinate` of its own. A closed lid can still put the Mac to sleep, which failed two runs on 2026-12-26: keep the lid open, or the Mac on an external display, during a run. It pins the test destination to a specific simulator UDID (avoids ambiguous-destination clone spam from having 5 runtimes installed), skips SPM package-plugin trust validation (`-skipPackagePluginValidation`, needed for SwiftLintPlugins to run headlessly), deletes leftover shut-down "Clone N of ..." simulators from xcodebuild's testing device set before and after the run (never booted ones: that set is shared by every project on the Mac), shuts the pinned device down when the run ends if the run booted it (one that was already booted stays booted), hard-caps the run via `timeout` (default 480s / 8min, 1200s / 20min with `--ui`; override with `TEST_TIMEOUT_SECONDS` or a trailing argument), serializes concurrent invocations from other worktrees via a lockfile, and builds into the checkout's own `build/dd` (gitignored) so a worktree's DerivedData is deleted with the worktree instead of piling up under `~/Library/Developer/Xcode/DerivedData`.

## Housekeeping

Builder and QA worktrees under `.claude/worktrees` are not removed automatically once they have
commits, and nothing removes them when their PR merges, so finished worktrees (some left locked)
accumulate. At the start of any orchestration session, and again after merging a batch of PRs,
run:

```sh
scripts/cleanup-worktrees.sh          # dry run: lists what would be removed and what is kept, and why
scripts/cleanup-worktrees.sh --apply  # unlocks + removes them, deletes their local branches, simulators and orphaned DerivedData
```

Only worktrees whose branch has a merged or closed PR (per `gh pr list`) are removed; a worktree
with an open PR, no PR, uncommitted tracked changes, or git activity in the last two hours (a
builder lane that has not committed yet looks like "no PR, tip on main") is kept and listed. Even
so, do not run `--apply` while a builder worktree is minutes old: wait for its first commit. Untracked `build/`
output does not count as uncommitted work. Squash merges mean commit ancestry proves nothing, so
PR state is the source of truth. The script also deletes `worktree-agent-*` scratch branches that
point at commits already on `main` and runs `scripts/sim-for-branch.sh delete` for each removed
branch. It never deletes remote branches. It also sweeps DerivedData folders (under
`~/Library/Developer/Xcode/DerivedData` and `~/Library/Developer/MobileBuildMCP/workspaces/*/DerivedData`)
whose recorded project path was a worktree of this repo that no longer exists; folders belonging to
other projects are left alone. Do not wire `--apply` into a SessionStart hook; the dry run is the
right thing to automate, the removal stays behind an explicit command.

## Orchestration and model routing

Work is tracked as GitHub issues (`gh issue list`). There is no Notion planning pipeline; ignore
references to "Claude Plans" / Routines in older docs.

Before a new body of work is briefed to a builder, it goes through gstack: `/spec` to turn the
intent into a spec, then `/plan-eng-review` and `/plan-design-review` (accept their "outside
voices" second-model passes). Attach the resulting spec/report to the GitHub issue. Small,
mechanical follow-ups to an already-reviewed spec don't need a fresh pass.

**Batch the review questions.** The owner almost always accepts the recommended option in
`/spec`, `/plan-eng-review`, and `/plan-design-review`, so do not walk them through decision
briefs one at a time. Run the skill's analysis to completion first, collect every decision it
would raise, and present them together: as few `AskUserQuestion` calls as possible (up to 4
questions per call), recommended option first and marked `(Recommended)`, each with a one-line
reason. A reply of "accept all" means take the recommended option for every item and continue
without re-asking. Two exceptions still get asked on their own: anything gstack classifies as
one-way (destructive ops, data-model or architecture forks) and any question whose answer
changes which later questions exist. Where the skill fires a question mid-phase and the rest of
the phase genuinely depends on it, batch what you can and say what is deferred.

When Claude Code orchestrates work with subagents:

- The orchestrator runs on the session's own model (Fable). It plans, briefs, reviews results,
  and merges. It does not implement features itself when a builder subagent is in flight on them.
- **Builder subagents run on Opus** (`model: "opus"`), one per issue, each in its own git
  worktree (`isolation: "worktree"`), branching from `main`. Use a cheaper model only for
  trivially mechanical tasks (doc moves, renames). Builders run their area's UI test classes
  with `scripts/run-tests.sh --only <classes>`, not the full `--ui` suite (see "Running tests").
- **QA subagents run on Sonnet** (`model: "sonnet"`) unless the review genuinely needs more
  (deep concurrency reasoning, security). QA reviews the diff against the issue, runs
  `scripts/run-tests.sh` (the full `--ui` suite, once, before merge), builds the app, and
  reports findings; it does not land fixes.
- Every feature lands as a PR that references its issue (`Closes #N`), with the "Summary / Bugs
  found / Test plan" body shape used by past PRs. The orchestrator opens the PR once QA is clean
  and tests pass, waits for the automated Claude review in CI to finish, addresses its findings
  (or says in the PR why one is dismissed), then **squash-merges it** with
  `gh pr merge --squash --delete-branch` and runs `scripts/cleanup-worktrees.sh --apply`. The
  owner does not gate merges and should not be made a bottleneck; the only things that wait on
  them are `needs-decision` issues and anything one-way (schema migrations against the hosted
  database, deleting data, anything that cannot be reverted with a follow-up PR).
- `.github/workflows/claude-code-review.yml` runs an automated Claude review on every PR as a
  second set of eyes, except docs-only PRs (every changed file under `docs/` or `README.md`),
  where the job reports the required `review` check green in seconds without calling the
  model; `CLAUDE.md` and `DESIGN.md` always get the full review. When reviewing in CI (Linux runner, no Xcode): read the diff against the
  conventions in this file and `docs/PRD.md`; do not try to run `xcodebuild`, the test script, or
  a simulator.
- Items that touch the same view (e.g. all three bodega-detail actions) are built as a stack:
  each later branch is based on the previous one and its PR targets that branch, so GitHub
  retargets to `main` as earlier PRs merge. Merge a stack bottom-up, one PR at a time, and let
  GitHub retarget the next PR before merging it. Independent items branch from `main` in
  parallel.

## Simulators for live runs

Unit tests always go through `scripts/run-tests.sh` (pinned device, lockfile). For anything that
launches the app — `build_run_sim`, screenshots, manual QA — each branch/worktree uses its own
simulator so parallel runs never overwrite each other's install:

```sh
UDID=$(scripts/sim-for-branch.sh udid)        # creates + boots "BodegasNYC-<branch>" if needed
scripts/sim-for-branch.sh delete               # when the PR is merged or abandoned
```

Pass the UDID as the simulator id to MobileBuildMCP or `-destination "platform=iOS Simulator,id=$UDID"`.
Never run the app on the test script's pinned "iPhone 17 Pro" device.

Machine-wide build cap: `~/.claude/CLAUDE.md` caps concurrent `xcodebuild` runs at two across every
session and project on this Mac (wait for a slot before `run-tests.sh` or any MobileBuildMCP build or
test call; the script's lockfile serializes only this project's runs) and keeps a simulator booted
only while its branch is building, installing or doing QA.

`.mobilebuildmcp/config.yaml` enables MobileBuildMCP's `ui-automation` workflow (snapshot_ui,
tap, type_text, swipe, long_press) so QA agents can drive the app, not just screenshot it. The
server reads it at startup; after changing it, reconnect the MCP server (`/mcp`) or restart the
session.

### Test account for live QA

Debug builds can sign in with email/password so authenticated flows can be exercised in the
Simulator without Sign in with Apple. Copy `~/.config/bodegasnyc/test-account.xcconfig` to
`Local.xcconfig` at the repo root (or symlink it: `ln -s ~/.config/bodegasnyc/test-account.xcconfig Local.xcconfig`),
then rebuild Debug: the sign-in sheet gains a "Sign in with test account" button. QA agents use
this instead of Sign in with Apple. `Local.xcconfig` is gitignored and pulled in by
`Config/Debug.xcconfig` via `#include?`, so without it the button is simply hidden; never commit
or print the credentials. The whole path is `#if DEBUG` and absent from Release builds.
The password must not contain `//` or `$`: xcconfig treats `//` as the start of a comment and
`$` as a variable expansion, so the value would be silently truncated or rewritten.

## Design System

Read `DESIGN.md` before visual or UI work: it defines the fonts, colors, spacing, and aesthetic
direction. Ask the user before departing from it. When reviewing or QA-ing UI, flag code that
doesn't match `DESIGN.md`. It supersedes the DD1 to DD16 comments on #21/#22/#24/#25 where they
differ (D5 amends DD1's title weight and width).
