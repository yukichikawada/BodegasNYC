# The recorder journal

A small technical log the Streets Walked recorder keeps on the phone (#317), so a thin stretch in a drive can be traced to its cause: Core Location delivered little, the recorder's own filter threw the fixes away, or the process was not running. It ships in every build and is written only while recording is turned on, paused or not: with recording off no event is written, and a phone where it was never turned on has no journal. Nothing in the app reads it, no one using the app sees it, and nothing sends it anywhere.

It holds times, counts and fixed names. It never holds a position or anything computed from one beyond the counts and the two maxima below.

## Files

`Library/Application Support/recorder-journal/YYYY-MM-DD.log`, beside the walk store, one file per UTC day. A store in memory (UI test fixtures) has no journal.

- Kept: today and the 13 days before it, 2 MB (2,097,152 bytes) in all. Older days go at a process's first line and at each new UTC day, by file name, and with recording off when the app launches, comes forward or goes to the background, so an old journal still ages out. When the folder is full the oldest day goes first; if today alone fills it, today keeps its newest half.
- Clear History deletes the folder, and the counts not yet written. The next event starts it again.
- The folder is left out of backups. The files can be written while the phone is locked, but not between a restart and its first unlock: lines from that time are lost.
- A line that cannot be written is dropped. Recording never waits for the journal or hears of a failure.

## Copying it off a phone

```sh
xcrun devicectl device copy from --device <udid> --domain-type appDataContainer --domain-identifier Yukichi.BodegasNYC --source "Library/Application Support/recorder-journal" --destination <folder>
```

## Lines

```
2026-12-25T01:47:33Z run=13 <event> key=value ...
```

The time is UTC to the second. `run` counts the app's launches on this phone, so every line of one process has the same number. Launches with recording off count but leave no lines, so the numbers can skip.

| Event | Written when | Keys |
|---|---|---|
| `launch` | the first line a process writes with recording on: at launch, before the recorder resumes, or, when recording was off then, at the moment it is turned on (`start why=start` or `problem` follows). Once per process, so a file started after Clear History has none | `enabled` always 1, `build`, `os` |
| `start` | the recorder takes its location sessions. Core Location's flags begin clear at every `start`, whatever its `why`: an earlier `diagnostics` line no longer applies | `why=start` (Start Recording), `launch`, `activation` (the app came forward), `rebuild` |
| `stop` | it gives them up, or Stop Recording is tapped while it is paused | `why=stop` (Stop Recording; nothing is written after it until recording is turned on again), `notAlways`, `rebuild` |
| `stationary` | Core Location's stationary flag changes; also on a process's first delivery | `value=0/1` |
| `diagnostics` | Core Location's other flags change, counted from none at each `start` | `flags=` comma-joined (`insufficientlyInUse`, `locationUnavailable`, `serviceSessionRequired`, `authorizationRequestInProgress`) or `none` |
| `problem` | what the recorder card would say changes | `value=` `restricted`, `denied`, `servicesOff`, `preciseOff`, `needsAlways`, `saveFailed` or `none` |
| `streamEnded` | the update stream ended by itself; the next activation restarts it | |
| `threw` | the update stream threw | `type`, `code` |
| `saveFailed` | saving a fix threw, one line per fix | `type`, `code` |
| `scene` | the app came forward or went to the background | `value=active/background` |
| `memoryWarning` | iOS asked for memory back | |
| `terminate` | the app was told it is ending; iOS often ends it without telling | |
| `minute` | see below | see below |

`type` and `code` are what telemetry would report for the error (`Telemetry.typeName(of:)` and `Telemetry.code(of:)`), never its message. Where telemetry has no code for that type (Core Location, SwiftData), `code` is the `NSError` code.

### `minute`

While recording, one line about every 60 seconds:

| Key | Meaning |
|---|---|
| `secs` | how long the counts cover. Well over 60 means the tick came late: the process was suspended in between |
| `delivered` | updates handled |
| `located` | of those, updates with a location |
| `kept` | fixes saved |
| `inaccurate` | rejected: horizontal accuracy negative or over 50 m |
| `stale` | rejected: accuracy fine, timestamp more than 30 s from now |
| `close` | rejected: accurate and fresh, but within 15 m of the last saved fix (45 m above 7 m/s) |
| `unsaved` | passed the filter, but the save threw |
| `fast` | located updates above 7 m/s |
| `accMax` | largest horizontal accuracy, in whole metres rounded up; absent with `located=0` |
| `ageMax` | largest age, in whole seconds rounded up; absent with `located=0` |
| `partial=1` | the minute was cut short by a stop, by going to the background or by terminating |

`kept + inaccurate + stale + close + unsaved = located`.

A minute with nothing delivered is written only after one that had something, as the first of its process, or 10 minutes after the last `minute` line. So a recorder that is running and hearing nothing leaves a line every 10 to about 11 minutes. With recording off there are no `minute` lines.

## Who launched the app

The `launch` line does not say; what follows it does:

- a `scene value=active` line within a few seconds: a person opened the app;
- no `scene value=active` line after it: the system relaunched it in the background. One much later, with the same `run`, is a person opening the app that was already running.

A `launch` followed by `start why=start` was written when recording was turned on, so a person was there.

## Reading a thin stretch

- `minute` lines with a high `delivered` and `inaccurate` or `stale`: the fixes came and the filter rejected them. `accMax` and `ageMax` say by how much.
- `minute` lines with a low `delivered`: Core Location sent little. Look for `diagnostics`, `stationary` and `threw` around them.
- `stop why=stop` and then nothing: recording was turned off. That is not a gap.
- No lines for more than about 12 minutes while recording: a gap. Up to about 11 is an idle recorder. What follows it says what it was:
  - the same `run` goes on: the process was suspended. Its first `minute` line has the long `secs`;
  - a `launch` with a new `run`: the process died, and that is when it was started again (by whom: above);
  - nothing: undetermined.

The last lines before a process is suspended or killed can be missing, `terminate` and the `background` line among them.
