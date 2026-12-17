# Fix lrc.red wrong-song and wrong-timing matches

## Objective

Stop lrc.red from attaching lyrics from another song with the same title or from
a different version whose timing does not fit the local file, and treat
wrong-timing TTML as damaged so repair/re-download replaces it.

## Problem

- `LrcRedService.scoreTrack` lets a title-only match pass the `0.7` threshold
  when the duration is close (`0.6 + 0.15 = 0.75`), even if the artist is wrong.
- Duration mismatches only subtract `0.10`, so a different version with the
  same title/artist still wins with `0.8`.
- `_versionMarker` strips `live`/`acoustic`, merging versions with different
  timing into the same match.
- Fetched TTML is never checked against the local song duration.
- Existing TTML with wrong timing is treated as valid, so repair and re-download
  keep it.

## Scope

- Require compatible artist and duration in lrc.red candidate selection.
- Make title matching stricter and keep version-sensitive markers.
- Validate TTML timing against the local song duration before saving and when
  checking if an existing TTML is damaged.
- Repair should flag and replace wrong-timing TTML.
- Add focused tests.

## Tasks

- [x] T1 Tighten lrc.red matching (artist, duration, title, versions).
- [x] T2 Add TTML timing validation and wire it into save/repair flows.
- [x] T3 Add focused tests for wrong artist/version/timing.
- [x] T4 Run static checks and tests.
- [ ] T5 Work-unit commit.

## Evidence

- `test/lrc_red_service_test.dart`, `test/ttml_timing_test.dart`,
  `test/lyrics_repair_test.dart`: 22 focused tests pass.
- `flutter analyze --no-pub`: only pre-existing `avoid_print` and style infos
  in touched files; no errors or new warnings.
- `flutter test --no-pub`: 29 passed; the same 3 pre-existing failures remain
  (`test/kpoe_remote_service_format_test.dart` x2, `test/widget_test.dart` x1).
- `git diff --check`: clean.

## Checks

- Focused tests for lrc.red matching and TTML timing validation.
- `flutter analyze --no-pub` for touched files.
- `flutter test --no-pub` noting pre-existing failures.
- `git diff --check`.
