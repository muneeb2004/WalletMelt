---
type: roadmap
status: proposed
priority: high
created: 2026-11-22
updated: 2026-12-23
domain: build
related:
  - "[[Database-Migration-Guide]]"
  - "[[ADR-0009-Complete-Backup-v2-and-Safe-Full-Replace]]"
  - "[[Database-and-Drift-Architecture]]"
  - "[[Build-and-Release-Pipeline]]"
  - "[[Work-Tracker]]"
---

# Dependency upgrade roadmap

Goal: bring every package to its latest version **without any existing user losing data, PIN, ledger integrity or the ability to restore an old backup.** Snapshot taken 2026-11-22 from `flutter pub outdated` (Flutter 3.44.2 / Dart 3.12.2). Phase -1 is done (2026-12-23); no package has been upgraded. The app has moved to 1.12.2 since the snapshot, so re-run `flutter pub outdated` before Phase 0.

## 1. Data-safety invariants (every phase must keep all of them)

1. **DB path never changes.** `wallet_melt_database.dart` resolves the file as `getDatabasesPath()` (from `sqflite`) + `wallet_melt.db`. `sqflite` is used for nothing else in `lib/`. Removing sqflite, or switching to `drift_flutter`'s default `driftDatabase()`, can point at a different folder and create an empty DB beside the real one, which users would see as total data loss. Any removal needs its own ADR with a file-move migration. Until then keep `sqflite`; `test/database/database_path_test.dart` pins the resolved path.
2. **Schema stays at version 14.** No dependency release bumps `schemaVersion`. Regenerating `.g.dart` after a `drift`/`drift_dev` bump must produce no table or column diff (there is no `drift_schemas/` folder, so capture a schema dump before and after by hand).
3. **Secure storage keeps reading old values.** `FlutterSecureStorage()` is created with default options in `pin_storage.dart`, `ledger_integrity_service.dart` and `settings_service.dart`. A change to defaults, backend or cipher in a major version can make old keys unreadable, which would lock users out or trip the ledger-tamper check. Verify what each caller does when a read throws.
4. **Old encrypted backups still restore.** Backup crypto is custom (PBKDF2, AES-256-CTR, HMAC-SHA256 on top of `crypto`), archived with `archive`. `test/services/export/backup_fixture_test.dart` restores a frozen v1.12.0 backup (`test/fixtures/backups/`); it must pass after every phase.
5. **No downgrade path.** Android blocks downgrades without an uninstall, which wipes data. A release that migrates forward cannot be rolled back, so the upgrade gate below must pass before release.
6. **Per-release rules still apply:** version bump and plain-language What's New for each release, vault update, the 5-APK build.

## 2. Release gate (run before every phase ships)

1. Install the **current production** APK (same applicationId and signing key).
2. Add data, set a PIN, enable biometrics, make an encrypted backup, attach a receipt.
3. Install the candidate over it: `adb install -r`.
4. Check: data present, PIN and biometric unlock work, ledger integrity passes, receipts show, the old backup restores, new backup round-trips.
5. `flutter analyze`, `flutter test` and the token-guard ratchet pass.
6. For data-tier phases, also take an on-device DB copy before first open (generalise `createPreV2BackupImpl`, which today only fires for schema versions below 5).

## 3. Phases

### Phase 0: lockfile bumps within current constraints (low risk)
`flutter pub upgrade` only. Covers about 50 in-range bumps: `archive` 4.7.1, `crypto` 3.0.8, `drift` 2.35.4, `fl_chart` 1.3.1, `flutter_svg` 2.5.0, `image_picker` 1.2.4, `share_plus` 13.3.1, `shared_preferences` 2.5.6, `sqflite` 2.4.6, `flutter_riverpod` 3.5.0, plus transitive patches.
- `drift` and `drift_dev` (2.35.3) go together: regenerate with `build_runner`, diff the generated schema, run `drift_migration_test.dart`.
- `archive` 4.2 to 4.7 touches backup read/write: run the fixture restore.
- One release, ideally split in two: Phase 0a (everything except drift/archive), Phase 0b (drift + archive).

### Phase 1: UI-only majors (medium risk, no stored data)
`animations` 3.0.0, `cupertino_icons` 2.0.0, `skeletonizer` 3.0.0, `go_router` 18.1.4, `xml` 7.0.1.
- Edit constraints in `pubspec.yaml`, fix compile and behaviour breaks, then smoke-test navigation (the 4-branch `StatefulShellRoute`, top-level routes, redirects) and the sheets from ADR-0018.
- `xml` is used by SVG customisation; check ADR-0007 overrides still load.
- Batch into one release, or two if `go_router` needs real fixes.

### Phase 2: data-tier majors, one family per release
Order, each its own release with the full gate:
1. **`flutter_secure_storage` 10 to 11.2.0** (highest user risk). *Verify before execution:* read the 11.0.0 changelog and migration notes; confirm Android storage backend, cipher, and any wipe-on-failure option; confirm values written by 10.x are read back by 11.x on a real device. Decide whether to pass explicit options.
2. **`local_auth` 2 to 3.0.2.** Affects unlock only, not stored data, but breaking unlock is a lockout. *Verify:* Android activity requirements (`FlutterFragmentActivity`), API renames, and the fail-closed behaviour in ADR-0004.
3. **`file_picker` 12 to 13.4.1.** Currently a beta constraint. Backup import and export depend on it: test import, export and share end to end on a device.
4. **`sqlite3` / `sqlite3_flutter_libs`.** `sqlite3_flutter_libs ^0.6.0+eol` is end-of-life and `sqlite3` 3.x moves to build hooks and native assets. *Verify:* the migration plan from the `sqlite3` and `drift` docs. Highest build-system risk; treat as its own project. Gate includes an unchanged DB file opening and a SQLite version change check.

### Phase 3: blocked or deferred (find the blocker first)
`flex_color_scheme` 9.0.0, `google_fonts` 9.0.0, `flutter_slidable` 5.2.0, `sqlite3` 3.9.1 and `xml` 7.1.0 are not resolvable today. Record the real cause per package with `flutter pub deps` / a dry-run on a scratch branch (likely a constraint in another package, not necessarily the SDK). Revisit when the blocker moves.
- `flex_color_scheme` and `google_fonts` affect the theme and the design-token guard (ADR-0010): visual regression check against screenshots.

### Phase 4: dev tooling and transitive majors
`build_runner` 2.17.1, `analyzer` / `_fe_analyzer_shared` and `test` follow `drift_dev`; `flutter_lints` check. These ship no code to users, but regenerate and review `.g.dart` diffs.

## 4. Before starting
- Re-run `flutter pub outdated` (the 109 figure includes dev and transitive packages; only the direct list above is actionable).
- Phase "-1" (done, no user-visible change): DB-path test and frozen v1.12.0 encrypted backup fixture. Limits: the path test mocks `getDatabasesPath`, so it cannot catch `sqflite` itself returning a different folder on a device; neither test covers secure storage or an in-place upgrade. The release gate still covers those.
- Work on a branch per phase; do not combine a data-tier family with anything else.
