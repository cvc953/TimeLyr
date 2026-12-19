# Keep LRCLib LRC separate from TTML fallbacks

## Objective

Restore manual and LRCLib LRC selection as the only `.lrc` writer, keep the
`.lrc` source label as `LRCLib.net`, and reject TTML from any source whose
timing does not match the local song.

## Problem

- `FileService._saveTTMLContent` converts KPoE TTML with paragraphs lacking
  spans into `.lrc`, overwriting the user's manual/LRCLib LRC and labeling it
  `Lyrics+`.
- `LyricsService` derives `.lrc` from lrc.red/KPoE TTML when LRCLib misses,
  blurring the distinct lrc.red (TTML) and LRCLib (LRC) APIs.
- TTML timing validation only checked the maximum timestamp against
  `duration + 10s`, so a shorter wrong-version TTML (or a KPoE TTML, which was
  never validated) could still be saved.
- Existing wrong-timing TTML stayed on disk and could block replacements.

## Scope

- Keep `.lrc` writes exclusively for LRCLib auto and manual results, always
  labeled `[source:LRCLib.net]`.
- Stop deriving `.lrc` files from TTML; make the viewer read valid TTML in
  memory when no LRC exists.
- Validate timing for both lrc.red and KPoE TTML using declared `<body dur>`
  plus maximum timestamps before saving.
- Make KPoE JSON-to-TTML output valid TTML (span-wrapped lines) instead of
  converting it into an LRC fallback.
- Update repair to repair LRC through LRCLib only.
- Add regression tests.

## Tasks

- [x] T1 Separate LRC writer from TTML sources and remove `Lyrics+` source.
- [x] T2 Validate timing for all TTML sources using declared duration.
- [x] T3 Update viewer/repair flows for LRC-only LRCLib and TTML display.
- [x] T4 Add/update regression tests and run focused checks.
- [x] T5 Work-unit commit.

## Route

- Delegated direct: multi-file service + UI changes require one bounded writer
  for implementation, followed by focused verification.
- Parent completed the extra manual-result regression test and verification.

## Evidence

- `test/ttml_timing_test.dart`, `test/lyrics_repair_test.dart`,
  `test/lrc_red_service_test.dart`: 27 focused tests pass.
- `test/kpoe_remote_service_format_test.dart`: new span regression test passes;
  the same 2 pre-existing failures remain.
- `flutter analyze --no-pub` on touched files: no errors; only pre-existing
  style/print infos.
- `flutter test --no-pub`: 35 passed; the same 3 pre-existing failures remain
  (`test/kpoe_remote_service_format_test.dart` x2, `test/widget_test.dart` x1).
- `git diff --check`: clean.

## Checks

- Focused tests for timing, repair, and source preservation.
- `flutter analyze --no-pub`.
- `flutter test --no-pub` noting the 3 pre-existing failures.
