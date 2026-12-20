# Port TimeLyr-Remix features without losing local fixes

## Objective

Port the user-selected features from `hackkboi2020/TimeLyr-Remix` into the
local TimeLyr app while preserving the local lrc.red/ISRC TTML pipeline,
LRCLib-only `.lrc` writes, repair manager, Android all-files permission
handling, Spanish UI copy, separate LRC/TTML indicators, and existing tests.

## Source and exclusions

- Fork clone: `/tmp/opencode/TimeLyr-Remix` at `3e28202`.
- Include: themes/custom themes/accent color picker, artwork accent, viewer
  sync badge and cleaned display, library A-Z scroller, advanced
  album/artist/genre/year filters, refresh button, genre/year metadata,
  lyric status tags + hide toggle, grouped More screen, backup export/import,
  retry missing TTML, manual LRC/TTML search with word-synced providers and
  TTML preview, release workflow/signing config.
- Exclude per user request: folder view and excluded folders (and the folder
  filter bar/FolderIndex).
- Exclude: English translation (keep Spanish UI copy), applicationId/label
  changes (keep `com.cvc953.lyrio` / TimeLyr), old fork `saveTTMLForSong`,
  old fork repair dialog, old fork notification service, old fork KPoE mirror
  list, and direct non-LRCLib `.lrc` writes.

## Constraints

- `.lrc` writes remain LRCLib-only (automatic and manual LRCLib results).
  Word-synced Enhanced LRC results from other providers must be converted to
  TTML and saved as `.ttml`.
- Manual TTML saves must validate timing (`hasTtmlTiming` and
  `isTtmlTimingCompatible`) and respect `AppPermissions.hasStorageWriteAccess`
  and overwrite confirmation.
- Keep the local automatic TTML pipeline (lrc.red with ISRC + KPoE fallback)
  and local repair fallback behavior intact.
- New UI strings are Spanish, matching existing app copy. Technical
  identifiers/comments remain English.
- No new pubspec dependencies; do not touch unrelated dirty files
  (`analysis_options.yaml`, `pubspec.lock`, Android prefs/report, `.atl/`).
- Do not commit; parent verifies and commits each work unit.

## Tasks

### P1 — Theme, view settings, viewer polish

- [x] T1.1 Port `AppTheme` presets, custom theme, accent override,
  persistence, `load()`, `restoreCustom`, and `mytheme`; load in `main.dart`.
- [x] T1.2 Port `ColorPickerDialog`, `GradientBackground` using
  `AppTheme.gradient`, and `ViewSettings` with `artworkAccent` and
  `statusTags` only (no folder view/excluded folders); load in `main.dart`.
- [x] T1.3 Port `ArtworkAccent` and extend `lyrics_utils.dart` with
  `cleanTrackTitle`, `searchArtist`, `cleanLyricsForDisplay`, and a
  `hasWordTags` helper.
- [x] T1.4 Adopt `AppTheme` colors in existing screens/widgets (home, main,
  library, lyrics viewer, more, search, about, lyric preview, scan music,
  select directory, toggle notifications) keeping local Spanish copy and
  existing behavior.
- [x] T1.5 Update `LyricsViewer` with fork sync badge (word/line/plain),
  cleaned LRC/TTML display, artwork accent, AppTheme colors, and preserve
  local TTML-in-memory fallback and manual search handling.

### P2 — Library UX and metadata

- [x] T2.1 Add `genre` and `year` to `Song`, `FileService` scan, and Android
  `MetadataReaderPlugin.kt` (API 30+ genre column, older Genres table).
- [x] T2.2 Port A-Z `AlphabetScroller`, letter buckets, fixed row extent,
  refresh button, and advanced album/artist/genre/year filter sheet using
  Spanish labels; adapt to local list layout.
- [x] T2.3 Port lyric status semantics and status-tag hide toggle while
  keeping local separate LRC/TTML download indicators and local download
  flows/notifications/permission handling.
- [x] T2.4 Search blob includes genre/year; filter state and refresh work
  with local library updates.

### P3 — More screen, backup, miss cache

- [x] T3.1 Port `BackupService` (settings + relative lyric export/import,
  import never overwrites existing lyrics) adapted to AppTheme/AppStorage/
  NotificationSettings and Spanish messages; include `artworkAccent` and
  `statusTags` settings, exclude folder-view keys.
- [x] T3.2 Port `TtmlMissCache` and integrate it safely with local automatic
  TTML lookups: honor cache in background lookups, bypass cache in explicit
  retry/repair/manual TTML downloads, record only definitive misses, clear on
  successful save.
- [x] T3.3 Regroup More screen into categories (Apariencia, Biblioteca,
  Letras y descargas, Copia de seguridad, Acerca de) with theme dialog/custom
  editor, artwork accent toggle, status tags toggle, storage, scan music,
  launch scan toggle, notifications, local repair tile/dialog/permission
  flow, retry missing TTML, backup export/import, about.
- [x] T3.4 Keep local repair manager progress/dialog/permission flow
  unchanged and verify backup import/export messages and permission errors.

### P4 — Manual LRC/TTML search and word-synced providers

- [x] T4.1 Port `WordSyncProviders` with local cleaned KPoE servers, local
  lrc.red service or equivalent validation, word-tag detection,
  `kpoeJsonToElrc`, and TTML word-level check; avoid dead fork mirrors.
- [x] T4.2 Add Enhanced LRC to TTML conversion and manual TTML save in
  `FileService` with permission, timing, untimed, span validity, overwrite,
  and miss-cache clearing; never write non-LRCLib `.lrc`.
- [x] T4.3 Port `TtmlPreviewScreen` in Spanish with preview, word-level
  badge, overwrite confirmation, save as `.ttml`, and error/permission
  messages.
- [x] T4.4 Extend `SearchScreen` with LRC/TTML mode segmented control:
  LRC keeps LRCLib manual results; TTML searches word-sync providers and
  previews/saves `.ttml`. Update `LyricsViewer` navigation handling for both
  result types.
- [x] T4.5 Add focused offline tests for Enhanced LRC conversion, manual
  TTML timing validation/permission failure, and existing test suite passes.

### P5 — Release workflow and signing

- [x] T5.1 Port persistent release signing config to
  `android/app/build.gradle.kts` keeping `applicationId`.
- [x] T5.2 Port improved release workflow(s) adapted to TimeLyr naming and
  tag/build rules; keep existing workflow usable.

## Route

- Delegated direct per phase: one bounded writer per phase, parent inspects
  diff, runs focused/full checks, and commits each work unit on
  `feat/lrc-red-ttml`.

## Acceptance criteria

- Themes, custom theme editor, accent picker, artwork accent, viewer badge
  and clean text work and persist across restarts.
- Library has A-Z scroller, refresh, album/artist/genre/year filters, and
  status tags toggle while preserving LRC/TTML per-format download icons.
- More screen is grouped and contains backup export/import, retry missing
  TTML, theme/artwork/status settings, and local repair flow with permission
  handling.
- Manual search supports LRC (LRCLib) and TTML (word-sync providers); TTML
  results validate timing, require write permission, and save only `.ttml`.
- Local repair fallback and lrc.red/ISRC/KPoE pipeline tests still pass.
- New code has focused tests where deterministic; analyze has no errors or
  warnings; full suite keeps only the 3 known pre-existing failures.

## Checks

- Per phase: `flutter analyze --no-pub` on touched files, focused tests, full
  `flutter test --no-pub`, and `git diff --check`.
- Run native review preflight/assessment per served candidate when RDD is
  required before declaring completion.

## Progress

- Created 2026-12-20 after user authorized porting all fork features except
  folder view.

- P1 implemented in commit `ed0f36a`. Focused `test/lyrics_utils_test.dart`
  passed (+8); full suite +64 -3 with the 3 known pre-existing failures;
  analyze on touched files had no errors/warnings; `git diff --check` clean.

- P2 implemented in commit `129a27e`. Library status chip was moved inside the
  title column as a compact FittedBox pill to fit the fixed 105px row beside
  the local LRC/TTML indicators; A-Z scroller, refresh, advanced filters, and
  genre/year metadata are in place. Focused tests +12; full suite +68 -3
  (known pre-existing failures); analyze no errors/warnings; diff check clean.

- P3 implemented in commit `feat(settings)` work unit. Added grouped More
  screen with theme/custom editor, ViewSettings switches, backup export/import
  with permission guard, TtmlMissCache with safe background/repair/explicit
  download integration. Focused tests +18 passed; full suite +72 -3 known;
  analyze no errors/warnings; diff check clean.

- P4 present in working tree (uncommitted): `lib/services/word_sync_providers.dart`,
  `lib/screens/ttml_preview_screen.dart`, `lib/services/file_service.dart`,
  `lib/screens/search_screen.dart`, and `test/word_sync_providers_test.dart`.
  Observed `flutter analyze --no-pub` on those 5 files: 0 errors, 0 warnings,
  9 info lints (`deprecated_member_use` on `material.dart` in `search_screen.dart`
  and `ttml_preview_screen.dart`, and 7 `avoid_print` infos in `file_service.dart`).
  Observed `flutter test --no-pub test/word_sync_providers_test.dart`: +18 all
  passed. Full test suite was not run in this step.

- P5 implemented in working tree (uncommitted): ported optional persistent
  release signing (`release.keystore` + `ANDROID_SIGNING_*` env vars with debug
  fallback) to `android/app/build.gradle.kts` keeping `applicationId =
  "com.cvc953.lyrio"`; updated `.github/workflows/flutter-android.yml` (`ubuntu-24.04`,
  `actions/checkout@v5`, `setup-java@v5`, optional signing, build-number/tag
  build-name, `build.log` error annotations, `build/app/outputs/flutter-apk/*.apk`
  release artifacts, tag-only GitHub Release named `TimeLyr <tag>`, `workflow_dispatch`
  builds artifacts without publishing a release); added `.github/workflows/release.yml`
  (`workflow_dispatch` with semver validation, `TimeLyr v<version>` release naming,
  `permissions: contents: write`, `GITHUB_TOKEN`, optional signing).
  Observed YAML validation via `yq` (PyYAML not installed) and `bash -n` on all
  workflow shell steps: all passed; version regex guard accepted `1.3.4`,
  `0.1.0-beta.1`, `1.2.3+45` and rejected empty, `v1.3.4`, `1.3`, `abc`, and
  shell-injection input.
