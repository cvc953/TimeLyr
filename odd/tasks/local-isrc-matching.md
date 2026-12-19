# Use local ISRC for lrc.red TTML matching

## Objective

When a local audio file exposes an ISRC in its tags, read it and fetch the
lrc.red TTML directly by that ISRC instead of searching by title/artist/duration.

## Problem

- `LrcRedService.fetchTtmlForSong` always searches by title/artist/album/duration.
- Local files may carry an ISRC (ID3v2 `TSRC`/`TRC`, Vorbis `ISRC`, MP4
  `----:com.apple.iTunes:ISRC`), but the app never reads it.
- lrc.red already exposes `/s/{isrc}.json` and `/s/{isrc}.ttml`, so an exact
  local ISRC can avoid fuzzy matching and wrong versions.

## Scope

- Add a minimal local ISRC reader (ID3v2 MP3, FLAC Vorbis comments, OGG
  Vorbis/Opus comments, MP4/M4A `ilst` ISRC atoms) that seeks instead of
  loading full files and normalizes/validates ISRCs.
- Cache read results in memory per path.
- In `FileService.saveTTMLForSong`, resolve the local ISRC and pass it to
  `LrcRedService.fetchTtmlForSong`.
- In `LrcRedService.fetchTtmlForSong`, accept optional `isrc`; when present,
  try direct `fetchTtml(isrc)` first and only fall back to the existing search
  when the direct file is absent. Keep normal network-error behavior.
- No new dependencies; no change to LRC source logic.

## Tasks

- [x] T1 Add local ISRC reader with unit tests.
- [x] T2 Wire local ISRC into lrc.red TTML fetch with search fallback.
- [x] T3 Run focused tests, analyzer, and full test suite.
- [x] T4 Work-unit commit.

## Route

- Delegated direct: new parser service plus integration in two services and
  tests; one bounded writer with parent verification.

## Evidence

- `test/local_isrc_reader_test.dart`, `test/lrc_red_service_test.dart`,
  `test/ttml_timing_test.dart`, `test/lyrics_repair_test.dart`: 41 focused tests
  pass.
- `flutter test --no-pub`: 49 passed; the same 3 pre-existing failures remain
  (`test/kpoe_remote_service_format_test.dart` x2, `test/widget_test.dart` x1).
- `flutter analyze --no-pub` on touched files: only 4 pre-existing `avoid_print`
  infos in `lib/services/file_service.dart`; no errors or new warnings.
- `git diff --check`: clean.

## Checks

- Focused parser and lrc.red tests.
- `flutter analyze --no-pub` on touched files.
- `flutter test --no-pub` noting the 3 pre-existing failures.
- `git diff --check`.
- Work-unit commit: `fix(lyrics): use local ISRC for lrc.red matching`.
