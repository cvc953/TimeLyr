# Repair damaged LRC and TTML lyrics

## Objective

Make the "repair damaged lyrics" action actually repair broken LRC files and also detect and repair broken TTML files.

## Problem

- The current repair flow only looks for LRC files whose timestamps are all `[00:00.00]`.
- When LRCLib has no result, `saveTTMLForSong` sees an existing TTML as valid and returns success without regenerating the damaged LRC.
- TTML files are never checked by the repair action.
- The dialog can remain in the "searching" state when no damaged file is found.

## Scope

- Add structural validation for TTML files.
- Add a way to regenerate an LRC from an existing valid TTML.
- Repair both LRC and TTML, with separate counts.
- Update the repair dialog and menu labels.
- Add focused tests for validation and LRC regeneration.

## Tasks

- [x] T1 Add TTML validity detection and LRC regeneration helpers.
- [x] T2 Rewrite the repair flow to repair LRC and TTML and report counts.
- [x] T3 Update the More screen dialog and labels.
- [x] T4 Add focused tests.
- [x] T5 Run static checks and tests.
- [x] T6 Work-unit commit.

## Evidence

- `test/lyrics_repair_test.dart`: 5 focused tests pass.
- `flutter analyze --no-pub`: no new findings in the modified files (only pre-existing
  `avoid_print` and Material deprecation infos).
- `flutter test --no-pub`: 19 passed; 3 pre-existing failures in
  `test/kpoe_remote_service_format_test.dart` and `test/widget_test.dart` remain.
- `git diff --check`: clean.

## Acceptance criteria

- A damaged LRC with all timestamps at `[00:00.00]` is regenerated from a valid TTML when available.
- If no valid TTML exists, the repair flow falls back to the normal network download path.
- A damaged or structurally invalid TTML is re-downloaded.
- The repair dialog reports separate LRC and TTML totals.
- When no damaged files exist, the dialog finishes and says so instead of staying in the searching state.
- Existing unrelated working-tree changes are not committed.

## Checks

- `flutter test` for focused tests.
- `flutter analyze` when available.
- `git diff --check`.
