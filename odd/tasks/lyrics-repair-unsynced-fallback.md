# Fallback to LRCLib when damaged TTML sources only return unsynced lyrics

## Objective

Stop damaged-lyrics repair from looping on TTML files whose upstream sources
only provide untimed lyrics: detect untimed TTML explicitly, fall back to
LRCLib LRC, and remove the invalid TTML so the app uses the saved LRC.

## Problem

Device log after the previous fix still shows:

- `lrc.red TTML rejected: timing does not match song duration`
- `Lyrics+ TTML rejected: timing does not match song duration`

For those songs, lrc.red metadata reports `sync: none` and KPoE returns TTML
with `itunes:timing="None"`, `body dur="00:00.000"` and every `begin`/`end`
equal to `00:00.000`. `isTtmlTimingCompatible` rejects them because
`maxTtmlTimestampSeconds <= 0`, and `isBadTtmlFile` marks the local TTML as
damaged, so repair downloads it again and fails in a loop.

LRCLib has synced lyrics for some of these songs (for example
`Cielo Di Settembre`) and plain lyrics for others (`Brain Machine`).

## Scope

- Add a distinct `TtmlSaveFailure.untimed` result and accurate log/message for
  TTMLs without timing.
- When TTML repair gets only untimed lyrics from lrc.red/KPoE, fall back to
  LRCLib: save the `.lrc` through the existing LRCLib-only path, then delete
  the damaged `.ttml`.
- Do not delete the `.ttml` if LRCLib fails or the LRC cannot be written.
- Recheck LRC validity before running the LRC repairer so a fallback that
  already saved a valid LRC is not overwritten by a second download.
- Keep `.lrc` writes LRCLib-only and keep existing timing validation for
  overlong TTML.

## Out of scope

- Accepting unsynced TTML as a valid synced lyrics file.
- Saving untimed TTML.
- Physical-device verification.

## Tasks

- [x] T1 Detect untimed TTML distinctly in `FileService` and expose
  `deleteTtmlForSong` with write-permission guard.
- [x] T2 Add LRCLib fallback for `TtmlSaveFailure.untimed` in
  `LyricsService.fixBadLyricsFiles`, with safe ordering (save LRC, then delete
  TTML) and injectable dependencies for tests.
- [x] T3 Recheck bad LRC state before repairing LRC so fallback-saved LRC is
  counted as fixed and not overwritten.
- [x] T4 Add focused tests for timing detection and fallback success/failure.
- [x] T5 Run checks and commit.

## Route

- Delegated direct: multiple non-trivial files; one bounded writer with parent
  verification and commit.

## Acceptance criteria

- Untimed TTML produces `TtmlSaveFailure.untimed` and message
  "La letra disponible no está sincronizada." instead of timing mismatch.
- When LRCLib returns lyrics for an untimed-TTML repair, a valid `.lrc` is
  saved with LRCLib source and the damaged `.ttml` is deleted; repair counts
  it as fixed.
- When LRCLib has no lyrics or saving fails, the damaged `.ttml` remains and
  repair reports a failure reason.
- Existing LRC-only/TTML timing behavior stays intact.

## Checks

- `flutter test --no-pub test/ttml_timing_test.dart test/lyrics_repair_progress_test.dart test/lyrics_repair_untimed_fallback_test.dart test/lyrics_repair_test.dart`
- `flutter analyze --no-pub lib/services/file_service.dart lib/services/lyrics_service.dart test/ttml_timing_test.dart test/lyrics_repair_progress_test.dart test/lyrics_repair_untimed_fallback_test.dart`
- `git diff --check`
- `flutter test --no-pub` (full suite; same 3 known pre-existing failures allowed)

## Progress

- Created 2026-12-20 after device log and host inspection showed lrc.red/KPoE
  return `sync: none` / all-zero timing TTML for the failing songs.
- T1-T4 implemented by one delegated writer; parent inspected diff and re-ran
  focused tests. Checked in commit `a76e045`.
- RDD assessment on `6f6462b..a76e045`: `risk: medium`, `changed_lines: 397`,
  `review_due: false`, `review_due_reason: under_budget`.
- Verification:
  - Focused tests (`ttml_timing`, `lyrics_repair_progress`,
    `lyrics_repair_untimed_fallback`, `lyrics_repair`): 21 passed (parent
    re-run).
  - Full `flutter test --no-pub`: 56 passed, 3 known pre-existing failures
    (`kpoe_remote_service_format_test` x2, `widget_test` counter smoke test).
  - `flutter analyze --no-pub` on touched files: no errors/warnings; only
    pre-existing `avoid_print` infos plus the required new diagnostic logs.
  - `git diff --check`: clean.
- Device interaction with LRCLib fallback and file deletion was not exercised
  on host; verified through deterministic unit tests with temp files.
