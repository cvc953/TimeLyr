# Fix damaged-lyrics repair: storage access, TTML timing and failure reasons

## Objective

Make "Reparar letras dañadas" actually repair files on Android devices where it
currently reports found files but 0 repaired: require all-files write access,
stop rejecting TTML lyrics that end before the audio, surface per-song failure
reasons, and drop dead KPoE mirrors.

## Problem

- On Android 11+, writing next to music files under
  `/storage/emulated/0/Music/**` fails with
  `PathAccessException: ... (OS Error: Permission denied, errno = 13)`
  because `MANAGE_EXTERNAL_STORAGE` is declared in the manifest but never
  requested; `AppPermissions.requestStorage()` only requests read permissions.
- `FileService.isTtmlTimingCompatible` rejects any TTML whose declared
  `body dur` or max timestamp differs from the local song duration beyond
  tolerance. lrc.red and KPoE commonly set `body dur` to the last lyric line
  instead of the track duration, so correct lyrics are marked bad, re-downloaded
  and rejected again forever.
- Per-song repair failures are only printed; the dialog/notification reports
  nothing.
- Several KPoE mirrors consistently fail (HTTP 530, TLS error, HTTP 402) and add
  ~20 seconds of timeouts per song.

## Scope

- Request `MANAGE_EXTERNAL_STORAGE` ("Acceso a todos los archivos") on Android,
  check write access before repairing/writing, and show a permission prompt in
  the repair flow.
- Make `isTtmlTimingCompatible` reject only TTMLs that extend past the local
  song duration (plus tolerance); lyrics ending earlier are valid.
- Return a structured TTML save result with failure reasons and propagate
  LRC/TTML repair failure reasons into repair progress, dialog, tile and
  notification.
- Remove dead KPoE mirrors and keep only working ones.
- Keep `.lrc` writes LRCLib-only and keep TTML validation for overlong lyrics.

## Out of scope

- Metadata-search fallback when a direct ISRC TTML is timing-incompatible.
- Device UI/notification verification (requires a physical Android device).

## Tasks

- [x] T1 Accept TTML lyrics that end before the song duration; update
  `test/ttml_timing_test.dart`.
- [x] T2 Add all-files write access helpers in `AppPermissions`, request/guide
  in the repair flow, and guard file writes without permission.
- [x] T3 Add TTML save result with failure reason; propagate LRC/TTML failure
  reasons through `fixBadLyricsFiles`, `LyricsRepairProgress`,
  `LyricsRepairManager` and `MoreScreen` (dialog, tile, notifications).
- [x] T4 Remove dead KPoE mirrors.
- [x] T5 Add/update focused tests, run checks and commit.

## Route

- Delegated direct: touches multiple non-trivial files (permissions, file
  service, lyrics service, manager, screens, tests); one bounded writer with
  parent verification.

## Acceptance criteria

- A TTML whose declared duration/timestamps end before the local duration is
  considered compatible and is not flagged as damaged.
- A TTML whose timestamps run past `durationSeconds + tolerance` is still
  rejected.
- On Android, storage permission flow requests all-files access; repair does
  not attempt writes without it and reports a permission reason instead.
- Failed per-song repairs increment failed counters and expose the song title +
  reason in progress, dialog/tile and notification.
- Only working KPoE mirrors are queried.
- Existing LRC source separation and unrelated dirty files remain untouched.

## Checks

- `flutter test --no-pub test/ttml_timing_test.dart test/lyrics_repair_progress_test.dart test/lyrics_repair_test.dart test/lrc_red_service_test.dart test/local_isrc_reader_test.dart`
- `flutter analyze --no-pub lib/utils/permissions.dart lib/services/file_service.dart lib/services/lyrics_service.dart lib/services/lyrics_repair_manager.dart lib/screens/more_screen.dart lib/screens/library_screen.dart lib/services/kpoe_remote_service.dart test/ttml_timing_test.dart test/lyrics_repair_progress_test.dart`
- `flutter test --no-pub` (full suite; same 3 pre-existing failures allowed)
- `git diff --check`

## Progress

- Created 2026-12-19 from Android debug log evidence: write `Permission denied`
  errors and timing rejections on valid matches; 3 LRC + 262 TTML found, 0
  repaired.
- T1-T4 implemented in one delegated writer pass; parent reviewed diff and
  re-ran focused tests. Checked in commit `4fa23f2`.
- Verification:
  - Focused tests (`ttml_timing`, `lyrics_repair_progress`, `lyrics_repair`,
    `lrc_red_service`, `local_isrc_reader`): 44 passed (parent re-run).
  - Full `flutter test --no-pub`: 52 passed, 3 known pre-existing failures
    (`kpoe_remote_service_format_test` x2, `widget_test` counter smoke test).
  - `flutter analyze --no-pub` on touched files: no errors/warnings; only
    pre-existing infos.
  - `git diff --check`: clean.
- Device permission dialog, actual Android write and notification rendering
  were not exercised on host; they require a physical device.
