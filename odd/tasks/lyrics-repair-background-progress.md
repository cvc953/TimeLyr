# Background lyrics repair with live counters and notifications

## Objective

Make the "Reparar letras dañadas" process report what it finds and repairs
while it runs, keep running after the progress dialog is dismissed, and show
ongoing/completion notifications.

## Problem

- `MoreScreen._fixBadLyrics` only updates `currentSong` from the callback; it
  assigns found/repaired totals only after the whole run finishes, so the title
  stays "Buscando letras dañadas..." and users cannot see incremental counts.
- Closing the dialog does not provide a way to observe the running repair, and
  no repair notification is posted.
- Repairs run sequentially and KPoE fallback requests have no timeout, so one
  stalled request can keep the process running indefinitely.
- `fixBadLyricsFiles` only reports bad songs, not scanned progress or incremental
  found/repaired counts.

## Scope

- Add an immutable `LyricsRepairProgress` snapshot and call `onProgress` during
  the scan/repair loop for every song check and whenever found/repaired counts
  change.
- Add a singleton `LyricsRepairManager` that owns one active run, exposes live
  progress to the UI, prevents duplicate runs, and posts throttled local
  progress notifications plus a final completion/error notification when
  notifications are enabled.
- Generalize `LocalNotificationService` for a progress notification channel
  while preserving the existing download notification API/behavior.
- Update `MoreScreen` to show a determinate progress bar, scanned/total count,
  found/repaired LRC and TTML counters, and current song. While running, allow
  "Segundo plano" to close the dialog without cancelling; the tile shows live
  status and reopening the tile shows current progress.
- Add a request timeout to `KpoeRemoteService.fetchFromKpoe` so a stalled
  fallback request cannot hang repair indefinitely.
- Keep LRC source handling and TTML timing validation unchanged.

## Tasks

- [x] T1 Add incremental repair progress snapshots and callbacks.
- [x] T2 Add background repair manager with live state and notifications.
- [x] T3 Generalize local progress notifications and add repair text/channel.
- [x] T4 Update MoreScreen dialog and tile for live counters/background mode.
- [x] T5 Add KPoE request timeout. (commit `1048d1e`)
- [x] T6 Add focused progress test; run analyzer/tests and work-unit commit.

## Route

- Delegated direct: progress model/service, manager, notification, UI, timeout
  and tests touch multiple files; one bounded writer with parent verification.
- Verification evidence:
  - Focused tests (`lyrics_repair_progress_test`, `lyrics_repair_test`,
    `ttml_timing_test`, `lrc_red_service_test`): 30 passed (parent re-run).
  - Full `flutter test --no-pub`: 51 passed, 3 known pre-existing failures
    (`kpoe_remote_service_format_test` x2, `widget_test` counter smoke test).
  - `flutter analyze --no-pub` on touched files: no errors/warnings, only
    pre-existing infos and the file's existing `print` style.
  - `git diff --check`: clean.
  - Device UI/notification channel delivery not exercised in widget/unit tests.

## Acceptance criteria

- Counters for found LRC/TTML and repaired LRC/TTML update while processing,
  not only at the end.
- Dialog title switches to repairing once damage is found; progress bar reflects
  scanned songs/total.
- Closing the dialog ("Segundo plano") lets the repair finish, and MoreScreen
  shows live status until completion; notifications update when enabled.
- KPoE requests time out instead of hanging forever.
- Existing download notification behavior and LRC/TTML source separation remain
  intact.

## Checks

- Focused repair tests including incremental progress.
- `flutter analyze --no-pub` on touched files.
- Full `flutter test --no-pub`, noting the 3 pre-existing failures.
- `git diff --check`.
