#!/usr/bin/python3
"""Where a UI test run's time goes (#236), read from an .xcresult bundle.

Usage:
  /usr/bin/python3 scripts/ui-test-profile.py <bundle.xcresult> [--titles] [test ...]

  <bundle>   a result bundle, e.g. the newest under build/dd/Logs/Test/
  --titles   also print the time by activity title prefix (first two words)
  test ...   print a timeline for these tests: a method name
             ("testLosAngelesScreens"), Class/method, or a class name

Prints the UI tests' time per class, then their top-level activity time by
kind. An activity's time is the gap to the next top-level activity's start
(the last one runs to the test's end), so a kind's total includes the
XCUITest bookkeeping between steps. Kinds:

  launch  "Open <bundle id>": terminate, automation session, wait for idle
  waits   "Waiting ...": waitForExistence, predicate expectations and the
          shared helpers in BodegasNYCUITests/UITestWaits.swift
  taps    "Tap ...": find, synthesize, then wait for the app to idle
  holds   "Checking for N s that ...": staysFalse, a negative check held
          for a fixed window after a wait that returned at once
  gesture swipes, drags, typing, presses, orientation changes
  setup   "Start Test", "Set Up", "Tear Down"
  other   reads (labels, frames, existence checks), attachments, the rest

Uses `xcrun xcresulttool get test-results` only: read-only on the bundle.
"""

import collections
import json
import re
import os
import subprocess
import sys

UI_BUNDLE = "BodegasNYCUITests"


def xcresult(*args):
    out = subprocess.run(
        ["xcrun", "xcresulttool", "get", "test-results", *args],
        capture_output=True, text=True, check=True,
    ).stdout
    return json.loads(out)


def ui_tests(tests):
    found = []

    def walk(node, in_ui):
        in_ui = in_ui or node.get("name") == UI_BUNDLE
        if node.get("nodeType") == "Test Case" and in_ui:
            # A test run once per UI configuration (the launch tests) has an "Arguments" child per run.
            runs = [c for c in node.get("children", []) if c.get("nodeType") == "Arguments"]
            duration = sum(c.get("durationInSeconds", 0.0) for c in runs) if runs else node.get("durationInSeconds", 0.0)
            found.append((node["nodeIdentifier"], duration, node.get("result", ""), max(1, len(runs))))
        for child in node.get("children", []):
            walk(child, in_ui)

    for node in tests["testNodes"]:
        walk(node, False)
    return found


def kind(title):
    if title.startswith("Open "):
        return "launch"
    if title.startswith("Waiting "):
        return "waits"
    if re.match(r"Checking for [0-9.]+s that ", title):
        return "holds"
    if title.startswith(("Tap ", "Double tap ")):
        return "taps"
    if title.startswith(("Swipe ", "Type ", "Press ", "Drag ", "Setting device", "Set device")):
        return "gesture"
    if title.startswith(("Start Test", "Set Up", "Tear Down")):
        return "setup"
    return "other"


def steps(activities):
    """Top-level activities, with a merged test's parts (activities named after the old tests,
    "test...", #236) replaced by the steps inside them."""
    out = []
    for act in activities:
        if act.get("title", "").startswith("test") and act.get("childActivities"):
            out.extend(steps(act["childActivities"]))
        else:
            out.append(act)
    return out


def title_key(title):
    return " ".join(title.split(" ")[:2])


def matches(test_id, wanted):
    cls, method = test_id.split("/", 1)
    name = method.rstrip("()")
    return any(w in (test_id, cls, name, f"{cls}/{name}") for w in wanted)


def timeline(activities):
    rows = []

    def flat(acts, depth):
        for act in acts:
            rows.append((depth, act.get("title", ""), act.get("startTime")))
            flat(act.get("childActivities", []), depth + 1)

    flat(activities, 0)
    starts = [s for _, _, s in rows if s is not None]
    if not starts:
        return
    t0 = starts[0]
    for depth, title, start in rows:
        if depth <= 3:
            offset = f"{start - t0:7.2f}" if start is not None else "      ?"
            print(f"{offset} {'  ' * depth}{title[:110]}")


def main(argv):
    show_titles = "--titles" in argv
    args = [a for a in argv if a != "--titles"]
    if not args:
        print(__doc__)
        return 2
    bundle, wanted = args[0], args[1:]
    if not os.path.isdir(bundle):
        print(f"ui-test-profile.py: no result bundle at {bundle}", file=sys.stderr)
        return 1
    try:
        return profile(bundle, wanted, show_titles)
    except subprocess.CalledProcessError as error:
        detail = (error.stderr or "").strip().splitlines()
        print(f"ui-test-profile.py: xcresulttool could not read {bundle}"
              + (f": {detail[0]}" if detail else ""), file=sys.stderr)
        return 1
    except (json.JSONDecodeError, KeyError) as error:
        print(f"ui-test-profile.py: unexpected xcresulttool output for {bundle}: {error!r}", file=sys.stderr)
        return 1


def profile(bundle, wanted, show_titles):
    tests = ui_tests(xcresult("tests", "--path", bundle))
    if not tests:
        print("no UI tests in", bundle)
        return 1

    per_class = collections.defaultdict(lambda: [0, 0.0])
    by_kind = collections.Counter()
    kind_counts = collections.Counter()
    by_title = collections.Counter()
    title_counts = collections.Counter()
    failed = []
    matched = set()
    for test_id, duration, result, run_count in tests:
        cls = test_id.split("/", 1)[0]
        per_class[cls][0] += run_count
        per_class[cls][1] += duration
        if result and result != "Passed":
            failed.append(f"{test_id} ({result})")
        runs = xcresult("activities", "--path", bundle, "--test-id", test_id).get("testRuns", [])
        # A test that ran once per UI configuration (the launch tests) has a run per configuration.
        for run in runs:
            top = [a for a in steps(run.get("activities", [])) if a.get("startTime") is not None]
            if not top:
                continue
            end = top[0]["startTime"] + duration / max(1, len(runs))
            for i, act in enumerate(top):
                nxt = top[i + 1]["startTime"] if i + 1 < len(top) else max(end, act["startTime"])
                title = act.get("title", "")
                by_kind[kind(title)] += nxt - act["startTime"]
                kind_counts[kind(title)] += 1
                by_title[title_key(title)] += nxt - act["startTime"]
                title_counts[title_key(title)] += 1
            if wanted and matches(test_id, wanted):
                matched.update(w for w in wanted if matches(test_id, [w]))
                print(f"== {test_id}  {duration:.1f} s  {result}")
                timeline(run.get("activities", []))
                print()

    unmatched = [w for w in wanted if w not in matched]
    if unmatched:
        # A merged test's old name is an activity inside it now, not a test (#236).
        print("no test matches: " + ", ".join(unmatched), file=sys.stderr)
    total = sum(t[1] for t in tests)
    print(f"{sum(t[3] for t in tests)} UI tests, {total:.0f} s")
    if failed:
        print("not passed:", ", ".join(failed))
    print()
    print(f"{'class':<32} {'tests':>5} {'seconds':>8}")
    for cls, (count, seconds) in sorted(per_class.items(), key=lambda kv: -kv[1][1]):
        print(f"{cls:<32} {count:>5} {seconds:>8.1f}")
    print()
    print(f"{'kind':<8} {'count':>6} {'seconds':>8} {'each':>6} {'share':>6}")
    kinds_total = sum(by_kind.values()) or 1
    for name in ["launch", "waits", "holds", "taps", "gesture", "setup", "other"]:
        count, seconds = kind_counts[name], by_kind[name]
        each = seconds / count if count else 0
        print(f"{name:<8} {count:>6} {seconds:>8.1f} {each:>6.2f} {seconds / kinds_total:>6.0%}")
    if show_titles:
        print()
        print(f"{'title prefix':<40} {'count':>6} {'seconds':>8}")
        for key, seconds in by_title.most_common(40):
            print(f"{key[:40]:<40} {title_counts[key]:>6} {seconds:>8.1f}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
