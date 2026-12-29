# Changelog and per-version release notes

## Objective

Add a Spanish changelog for TimeLyr and update both GitHub Actions release
paths so each GitHub Release shows the changelog entry for that version,
following the same release-notes approach used by LocalPlayer.

## Scope

- Create `CHANGELOG.md` in Keep a Changelog format, Spanish, with the
  unreleased section, the upcoming `1.1.1` entry, and a concise `1.1.0` entry.
- Add a shared release-notes extractor script that selects the changelog
  section for the requested version, supports pre-release fallback to the base
  version, and writes the complete GitHub Release body.
- Update `flutter-android.yml` (tag releases) and `release.yml`
  (`workflow_dispatch` releases) to pass the extracted body file to
  `ncipollo/release-action@v1` instead of `generateReleaseNotes: true`.
- Preserve tag/version behavior and existing signing/build steps.

## Constraints

- Do not touch unrelated dirty files (`analysis_options.yaml`,
  `android/.settings/org.buildship.core.prefs`, Android report,
  `pubspec.lock`, `lib/screens/more_screen.dart`, `.atl/`).
- Changelog and release body are Spanish, matching LocalPlayer's style;
  script comments and technical artifacts use English.
- No new dependencies and no changes to app Dart code.
- Do not push, tag, or open a PR; parent owns the work-unit commit.

## Authorized scope

- `CHANGELOG.md`
- `.github/scripts/extract_release_notes.sh`
- `.github/workflows/flutter-android.yml`
- `.github/workflows/release.yml`

## Tasks

- [x] T1 Create `CHANGELOG.md` with `[Sin publicar]`,
  `[1.1.1] - 2026-12-29`, and `[1.1.0] - 2026-06-08`.
- [x] T2 Add `.github/scripts/extract_release_notes.sh` using the LocalPlayer
  awk extraction pattern and build a release body file.
- [x] T3 Update both workflows to call the extractor and use the resulting body
  file for the GitHub Release.
- [x] T4 Validate extraction, shell syntax, workflow YAML, and diff checks.
- [x] T5 Work-unit commit on `feat/lrc-red-ttml` (`24a25c9`).

## Route

- Direct inline: after inspecting the LocalPlayer changelog and release
  workflow, the four surfaces are mechanical documentation and CI
  configuration changes plus a small extractor helper, with no application
  code or unresolved design work.

## Acceptance criteria

- `CHANGELOG.md` documents the upcoming 1.1.1 changes grouped as Añadido,
  Cambiado, and Corregido, plus a concise 1.1.0 history entry.
- The extractor returns the exact section for a normal version and falls back
  to the base version for a pre-release; a missing section fails clearly.
- Both workflows publish with `bodyFile` from the generated release notes and
  no longer use `generateReleaseNotes`.
- Generated release body includes the version heading, Spanish changes,
  download/installation notes, and a pre-release warning when applicable.
- Script syntax, extraction samples, YAML parsing, and `git diff --check`
  pass.

## Checks

- `bash -n .github/scripts/extract_release_notes.sh`
- Run the extractor for `1.1.1`, `1.1.1-beta.1`, and a missing version.
- Parse both workflow YAML files (for example with `ruby -e` or `yq`).
- `git diff --check` on the edited files.
- Confirm unrelated dirty files remain untouched.

## Progress

- Created 2026-12-29 before source edits.
- T1-T4 implemented 2026-12-29:
  - `CHANGELOG.md` has `[Sin publicar]`, `[1.1.1] - 2026-12-29` with
    Añadido/Cambiado/Corregido entries covering the work since v1.1.0, and
    `[1.1.0] - 2026-06-08`.
  - `.github/scripts/extract_release_notes.sh` extracts the exact version
    section, falls back to the base version for pre-releases, fails on a
    missing section, and writes the GitHub Release body.
  - Both `flutter-android.yml` and `release.yml` now call the extractor and
    pass `bodyFile: release/release_notes.md`, set `prerelease`, and no longer
    use `generateReleaseNotes`.
- Verification:
  - `bash -n .github/scripts/extract_release_notes.sh`: passed.
  - Extractor run for `1.1.1`: produced the version heading, full 1.1.1
    changelog section, download/requirements/install/notes, and README link.
  - Extractor run for `1.1.1-beta.1`: added the pre-release warning and used
    the `[1.1.1]` changelog section.
  - Extractor run for missing `9.9.9`: exited non-zero with a clear
    `::error::` message.
  - `yq eval '.'` on both workflow YAML files: passed.
  - `git diff --check` on the edited files: clean.
  - Unrelated dirty files and `.atl/` were left untouched.
- T5: work-unit commit `24a25c9` (`ci(release): publish changelog notes
  with each release`) on `feat/lrc-red-ttml`.
- Review gate: RDD assessment over `9aa4ea0..24a25c9` reported
  `risk: high` and `review_due: true` (`high_risk`). The candidate consent
  was presented and the human chose to skip this candidate
  (`declined_this_candidate`); no review lineage or receipt was created.
  Under the high-risk RDD-off verification path, self-verification was
  completed above and independent verification was run against commit
  `24a25c9`.
- Independent verification: PASS. Re-ran `git show --check`, `bash -n`,
  extractor runs for `1.1.1`, `1.1.1-beta.1`, and missing `9.9.9`,
  `yq eval '.'` on both workflow files, confirmed `bodyFile`/`prerelease`
  wiring and absence of `generateReleaseNotes`, and confirmed the commit
  contains only the 5 intended files (no unrelated dirty files or `.atl/`).
- Follow-up 2026-12-29: the `v1.1.1` tag run failed because the changelog
  heading was still `[1.2.0]`. Renamed it to `[1.1.1]`, re-ran the extractor
  for `1.1.1`, and confirmed the generated body contains the 1.1.1 section.
  Fixed in commit `4d1fc28` (`fix(release): match changelog section to v1.1.1
  tag`). RDD assessment for `85844d4..4d1fc28` reported `risk: passive`,
  `review_due: false` (`passive`).
