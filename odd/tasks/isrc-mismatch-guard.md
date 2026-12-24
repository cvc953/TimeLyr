# Block lyrics downloads when the ISRC mismatches

## Objective

Do not download or save lyrics (TTML/word-synced or manual selection) when
the local song carries a valid ISRC and the provider result refers to a
different ISRC. Keep existing matching behavior when no ISRC is available and
when remote metadata cannot confirm an ISRC.

## Problem

- `LrcRedService.fetchTtmlForSong` tries the local ISRC, then falls back to a
  title/artist search whose selected track may have another ISRC.
- `WordSyncProviders._lrcRed` does the same fallback for manual word-synced
  searches, and `_variants` repeats searches without enforcing the local ISRC.
- KPoE returns `processingTime.selectedSongMetadata.songISRC` (v1) and
  `metadata.sourceUrl` with `/s/{isrc}` (v2); a mismatched track can be saved
  blindly. Automatic KPoE fallback did not send the local ISRC.
- Manual `saveManualTtml` accepted any result whose ISRC differed from the
  local file's tag.
- The manual TTML search only passed local ISRC/duration when the typed title
  and artist exactly matched the initial values, so edited searches lost the
  strict match.

## Scope

- Add a shared known-mismatch rule on `LocalIsrcReader`.
- Enforce strict ISRC matching in lrc.red candidate scoring and stop fuzzy
  fallback to other ISRCs when a local ISRC is known.
- Send the local ISRC to KPoE requests, extract returned ISRC metadata, and
  reject mismatches in automatic and manual word-sync flows.
- Reject known mismatches when saving a manual TTML result.
- Always use the local ISRC/duration in manual TTML search.
- Add focused offline tests and record evidence.

## Constraints

- Keep `.lrc` writes LRCLib-only; no new dependencies.
- Unknown remote ISRC (provider exposes no ISRC) is not a mismatch and keeps
  existing behavior.
- Do not touch unrelated dirty files (`analysis_options.yaml`,
  `pubspec.lock`, Android files, `.atl/`).
- New UI failure messages stay Spanish; code/comments/test artifacts English.

## Authorized scope

- `lib/services/local_isrc_reader.dart`
- `lib/services/lrc_red_service.dart`
- `lib/services/kpoe_remote_service.dart`
- `lib/services/word_sync_providers.dart`
- `lib/services/file_service.dart`
- `lib/screens/search_screen.dart`
- `test/lrc_red_service_test.dart`
- `test/local_isrc_reader_test.dart`
- `test/word_sync_providers_test.dart`

## Tasks

- [x] T1 Add `LocalIsrcReader.isMismatch` and strict lrc.red ISRC matching
  (`scoreTrack`/`selectBest`/`findBest`, direct-only `fetchTtmlForSong` when
  local ISRC is known).
- [x] T2 Propagate/verify ISRC in KPoE requests and automatic fallback
  (`extractIsrc`, `fetchFromKpoe` param, `TtmlSaveFailure.isrcMismatch`,
  definitive miss handling).
- [x] T3 Propagate/verify ISRC in word-sync providers and manual save/search
  (`WordSyncResult.isrc`, `_lrcRed`, `_lyricsPlus`, manual providers where
  available, `saveManualTtml`, `SearchScreen` always sending local ISRC).
- [x] T4 Add focused tests (TDD RED then GREEN), run analyzer and full suite.
- [x] T5 Work-unit commit and record evidence.

## Route

- Delegated direct: multi-file service + UI implementation and tests need one
  bounded writer; parent verifies, updates this document, and commits.

## Acceptance criteria

- With a known local ISRC, lrc.red and KPoE results carrying another ISRC are
  rejected and nothing is written.
- KPoE requests include the local ISRC when present and mismatches are blocked
  before saving in automatic and manual paths.
- Manual save rejects a result with a known different ISRC.
- Manual TTML search always sends the local ISRC and duration.
- Missing/unknown ISRC keeps existing title/artist/duration behavior.
- Focused tests pass; analyzer shows no errors/warnings; full suite matches
  known pre-existing failures.

## Checks

- `flutter test --no-pub test/local_isrc_reader_test.dart test/lrc_red_service_test.dart test/word_sync_providers_test.dart test/ttml_timing_test.dart test/lyrics_repair_test.dart`
- `flutter analyze --no-pub lib/services/local_isrc_reader.dart lib/services/lrc_red_service.dart lib/services/kpoe_remote_service.dart lib/services/word_sync_providers.dart lib/services/file_service.dart lib/screens/search_screen.dart test/local_isrc_reader_test.dart test/lrc_red_service_test.dart test/word_sync_providers_test.dart`
- `flutter test --no-pub` (note known pre-existing failures)
- `git diff --check`

## Progress

- Created before implementation. Forecast authored changed lines: ~360
  (implementation + focused tests).
- T1-T4 implemented by one delegated writer on `feat/lrc-red-ttml`; parent
  inspected the diff, re-ran focused tests, and recorded evidence.
- T5: work-unit commit `d76d767` (`fix(lyrics): reject downloads when
  ISRC mismatches`) on `feat/lrc-red-ttml`; unrelated dirty files and `.atl/`
  left untouched.
- Actual authored changed lines (implementation + tests): 487
  (+3/-9 `search_screen.dart`, +25 `file_service.dart`, +91/-1
  `kpoe_remote_service.dart`, +10 `local_isrc_reader.dart`, +12
  `lrc_red_service.dart`, +27/-3 `word_sync_providers.dart`, +38
  `local_isrc_reader_test.dart`, +104 `lrc_red_service_test.dart`, +164
  `word_sync_providers_test.dart`). The overage is mostly deterministic tests
  covering the new rejection rules; no artificial splitting was applied.

## Evidence

- TDD baseline (three focused files): `+60: All tests passed!`.
- TDD RED after adding tests: targeted files failed to compile against the
  intended API (`LocalIsrcReader.isMismatch`,
  `KpoeRemoteService.extractIsrcFromJson`, `WordSyncResult.isrc`,
  `TtmlSaveFailure.isrcMismatch`): `+0 -3: Some tests failed.`
- TDD GREEN after implementation: `+61: All tests passed!`.
- Focused verification (writer, five files):
  `flutter test --no-pub test/local_isrc_reader_test.dart test/lrc_red_service_test.dart test/word_sync_providers_test.dart test/ttml_timing_test.dart test/lyrics_repair_test.dart`
  -> `+76: All tests passed!`.
- Parent spot check: 3 focused files -> `+61: All tests passed!`.
- Analyzer:
  `flutter analyze --no-pub lib/services/local_isrc_reader.dart lib/services/lrc_red_service.dart lib/services/kpoe_remote_service.dart lib/services/word_sync_providers.dart lib/services/file_service.dart lib/screens/search_screen.dart test/local_isrc_reader_test.dart test/lrc_red_service_test.dart test/word_sync_providers_test.dart`
  -> 27 issues, all `info` (pre-existing `avoid_print`, deprecated material
  import, interpolation style); no errors/warnings.
- Full suite: `flutter test --no-pub` -> `+106 -3`; the 3 failures are the
  known pre-existing ones (`kpoe_remote_service_format_test.dart` x2 and
  `widget_test.dart` counter smoke test).
- `git diff --check`: clean.
- Behavior: `LocalIsrcReader.isMismatch` blocks only known differing normalized
  ISRCs (unknown remote ISRC stays allowed). lrc.red uses direct-only fetch by
  local ISRC when known, with strict ISRC scoring in fallback selection. KPoE
  requests forward the local ISRC and extracted response ISRCs (v1
  `songISRC`, v2 `/s/{isrc}` URLs) are checked before saving. Manual search
  always sends the song's ISRC and duration; `saveManualTtml` rejects matched
  results carrying another ISRC before writing, and `isrcMismatch` records as
  a definitive miss.
- Native review preflight on the committed candidate: risk `medium`, 10
  files / 626 changed lines, consent offered for this candidate. The human
  selected the decline choice (`declined_this_candidate`): no review lineage or
  record was created. RDD assessment over `9aa4ea0..d76d767` reported
  `review_due: true` (`slice_budget_reached`), but the candidate-scoped
  decline routes verification through the ordinary tier. Medium tier requires
  writer self-verification plus the parent spot check, both observed above;
  delivery stays under ordinary repository policy.
- Not integration-tested offline: live KPoE query-string propagation and live
  word-sync provider HTTP flows; covered by unit tests for extraction,
  scoring, and save guards plus compilation.

## Follow-up 2026-12-23: automatic TTML requires a positive ISRC match

### New finding

- Live KPoE v1 check for "Till I Collapse" showed
  `processingTime.selectedSongMetadata.songISRC` echoes the query `isrc` for
  QQ Music results (same TTML with fake `USZZZ9999999`), while QQ Music
  metadata has no ISRC when the parameter is omitted. lrc.red direct
  `/s/USIR10211066.ttml` returns 404.
- Therefore the previous known-mismatch rule let an automatic TTML download
  proceed when the provider echoed the local ISRC or exposed no ISRC. The
  requested rule is stricter: automatic TTML downloads only with a verified
  matching ISRC; otherwise write nothing.

### Follow-up tasks

- [x] T6 Add `LocalIsrcReader.matches` (true only for two valid equal ISRCs)
  and make automatic `FileService.saveTTMLForSongResult` fail closed:
  require a local ISRC, reject KPoE results without a matching ISRC, and stop
  sending the local ISRC to KPoE v1 because the server copies it into
  untrusted metadata. Manual save keeps known-mismatch rejection.
- [x] T7 Add focused regression tests (TDD RED then GREEN) for strict match
  and automatic no-download behavior.
- [x] T8 Run focused checks, analyzer, full suite, update evidence, and commit
  the follow-up work unit.

### Follow-up route and scope

- Delegated direct: bounded writer for `lib/services/local_isrc_reader.dart`,
  `lib/services/file_service.dart`, `lib/services/kpoe_remote_service.dart`
  (comment/param contract only if needed), `test/local_isrc_reader_test.dart`,
  and `test/word_sync_providers_test.dart` (or a focused new test).
- Forecast: ~120 authored changed lines including tests.
- Acceptance:
  - Automatic TTML with local ISRC `USIR10211066` and a QQ Music payload
    lacking genuine ISRC writes nothing.
  - Automatic TTML with missing local ISRC writes nothing and makes no request.
  - Automatic TTML with an echoed/unknown ISRC never counts as a match.
  - Matching lrc.red direct ISRC path and manual known-mismatch guard keep
    their behavior; unknown remote ISRC stays allowed for manual selection.
  - `.lrc` writes stay LRCLib-only; unrelated dirty files stay untouched.

### Follow-up evidence

- TDD RED: `flutter test --no-pub test/local_isrc_reader_test.dart test/word_sync_providers_test.dart` failed against the missing `LocalIsrcReader.matches` and `TtmlSaveFailure.isrcUnverified` APIs: `+0 -2: Some tests failed.`
- TDD GREEN / focused verification: `flutter test --no-pub test/local_isrc_reader_test.dart test/word_sync_providers_test.dart test/ttml_timing_test.dart test/lyrics_repair_test.dart` -> `+63: All tests passed!`.
- Parent spot check: same focused command -> `+63: All tests passed!`.
- Analyzer:
  `flutter analyze --no-pub lib/services/local_isrc_reader.dart lib/services/kpoe_remote_service.dart lib/services/file_service.dart test/local_isrc_reader_test.dart test/word_sync_providers_test.dart`
  -> 27 pre-existing `info` issues only; no errors/warnings.
- Full suite: `flutter test --no-pub` -> `+111 -3`; only the known pre-existing failures (`kpoe_remote_service_format_test.dart` x2 and `widget_test.dart` counter smoke test).
- `git diff --check` on the edited source/test files: clean.
- Behavior: automatic `saveTTMLForSongResult` returns `isrcUnverified` before network when the local audio has no ISRC; KPoE v1 requests omit query ISRC (server no longer echoes it into metadata); KPoE payload requires strict `LocalIsrcReader.matches` (mismatch -> `isrcMismatch`, missing/unknown -> `isrcUnverified`) before writing. Manual save unchanged for unknown remote ISRC.
- Limitation: live provider HTTP flows were not re-tested offline; covered by unit tests for strict matching, extraction, and no-write fail-closed behavior.
- T8: work-unit commit `ca08253` (`fix(lyrics): require matching ISRC for automatic TTML`) on `feat/lrc-red-ttml`; unrelated dirty files and `.atl/` remain untouched.