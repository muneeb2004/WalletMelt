---
type: roadmap
status: proposed
priority: high
created: 2026-11-22
updated: 2026-12-24
domain: build
related:
  - "[[Database-Migration-Guide]]"
  - "[[ADR-0009-Complete-Backup-v2-and-Safe-Full-Replace]]"
  - "[[Database-and-Drift-Architecture]]"
  - "[[Build-and-Release-Pipeline]]"
  - "[[Work-Tracker]]"
---

# Dependency upgrade roadmap

Goal: bring every package to its latest version **without any existing user losing data, PIN, ledger integrity or the ability to restore an old backup.** Snapshot taken 2026-11-22 from `flutter pub outdated` (Flutter 3.44.2 / Dart 3.12.2). Phase -1 is done (2026-12-23); Phase 2 is upgraded in code but not released. The app has moved to 1.12.2 since the snapshot, so re-run `flutter pub outdated` before Phase 0.

## 1. Data-safety invariants (every phase must keep all of them)

1. **DB path never changes.** `wallet_melt_database.dart` resolves the file as `getDatabasesPath()` (from `sqflite`) + `wallet_melt.db`. `sqflite` is used for nothing else in `lib/`. Removing sqflite, or switching to `drift_flutter`'s default `driftDatabase()`, can point at a different folder and create an empty DB beside the real one, which users would see as total data loss. Any removal needs its own ADR with a file-move migration. Until then keep `sqflite`; `test/database/database_path_test.dart` pins the resolved path.
2. **Schema stays at version 14.** No dependency release bumps `schemaVersion`. Regenerating `.g.dart` after a `drift`/`drift_dev` bump must produce no table or column diff (there is no `drift_schemas/` folder, so capture a schema dump before and after by hand).
3. **Secure storage keeps reading old values.** `FlutterSecureStorage()` is created with default options in `pin_storage.dart` (PIN hash, salt, biometric flag, lockout) and `settings_service.dart` (`settings.monthlyBudgetAmount`). The Dart default is `resetOnError: true`: if the store cannot be decrypted the plugin deletes it instead of throwing, so the app opens with no PIN and no budget amount and looks healthy (TD-012).
4. **Old encrypted backups still restore.** Backup crypto is custom (PBKDF2, AES-256-CTR, HMAC-SHA256 on top of `crypto`), archived with `archive`. `test/services/export/backup_fixture_test.dart` restores a frozen v1.12.0 backup (`test/fixtures/backups/`); it must pass after every phase.
5. **No downgrade path.** Android blocks downgrades without an uninstall, which wipes data. A release that migrates forward cannot be rolled back, so the upgrade gate below must pass before release.
6. **Per-release rules still apply:** version bump and plain-language What's New for each release, vault update, the 5-APK build.

## 2. Release gate (run before every phase ships)

1. Install the **current production** APK (same applicationId and signing key).
2. Add data, set a PIN, enable biometrics, make an encrypted backup, attach a receipt.
3. Install the candidate over it: `adb install -r`.
4. Cold start and check: the lock screen appears, a wrong PIN is refused, the right PIN and biometrics unlock, the monthly budget amount is unchanged, data and receipts show, the old backup restores, a new backup round-trips. For secure-storage changes also search logcat for `resetOnError is enabled. Deleting`, `Migration failed` and `Key mismatch`; any hit fails.
5. `flutter analyze`, `flutter test` and the token-guard ratchet pass.
6. For data-tier phases, also take an on-device DB copy before first open (generalise `createPreV2BackupImpl`, which today only fires for schema versions below 5).

Device check notes (2026-12-23):
- `adb install` also installs into secondary profiles (Samsung Dual App). A key generated there by the empty copy is not a reset.
- Split APKs carry a higher versionCode (arm64: 2000 + build) than the universal APK. A phone on a split build cannot be updated with the universal one; send it the matching split APK. Never uninstall to get around this.
- **Stale Dart code (found 2026-12-24):** Gradle treated the JNI merge step as up to date after Flutter wrote a new `libapp.so`, so APKs built here after 2026-11-09 kept 1.12.0 Dart code under newer version numbers. `android/app/build.gradle.kts` now always reruns that step. Before any gate, check the version string inside `libapp.so`, not just the APK's version name.
- After restoring `pubspec.yaml` from a copy, run `flutter pub get` before building, and confirm the plugin version inside the APK.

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

### Phase 2: data-tier majors
Planned as one release each; the user later chose one PR for 2b to 2d (below). Phases 0 and 1 were skipped by decision on 2026-12-23 and are still open.

**2a status:** the 2026-12-23 phone check is **invalid**: both APKs carried stale 1.12.0 Dart code (see the build note in section 2), so new native code ran with old Dart code. Only the three `flutter_secure_storage*` packages changed in the lockfile. Rechecked on an emulator on 2026-12-24 with correct code (below); not rechecked on a phone, not released.

The budget figure on screen comes from the database, so it does not prove the secure `monthlyBudgetAmount` value by itself; the PIN surviving in the same store does.

Open question: 11 cannot read data written before 10 unless a 10.x build opened it first. The app used 9.2.4 only at 0.1.1+2, before v1.0.0. Did any pre-1.0.0 APK reach anyone?
**2b to 2d (2026-12-23):** by the user's decision the rest of Phase 2 ships in one PR, one commit per package, instead of one release each.
- 2b `local_auth` 3.0.4: the plugin now throws `LocalAuthException`; `BiometricService.resultForException` maps every code and only a `true` result unlocks.
- 2c `file_picker` 13.6.3 (13.4.1 was superseded): no call-site changes. The app used none of the removed parameters. Backup import and receipt save swallow errors and look like a cancel, so only a device run proves them.
- 2d SQLite packaging: the app already ran `sqlite3` 3.5.2 (build hooks). Only the direct `sqlite3_flutter_libs` entry was removed; it is an empty end-of-life package and stays transitively through `drift_flutter`. `sqlite3` 3.9 is still not resolvable (Phase 3).

**Upgrade check, 2a to 2d together (2026-12-24, Android 17 emulator):** in-place upgrade from a 10.3.1 test build (1.12.0 app code, old plugins) to this branch, `screenshots` app ID. Passed: PIN survived, wrong PIN refused, fingerprint unlock, cancelling and backgrounding leave the app locked, lockout falls back to the system credential prompt and then still needs a fingerprint or the app PIN, data and budget unchanged, the old v1.12.0 backup (decrypted from the fixture) restores through the picker by safe merge, cancelling the picker is harmless, receipt save and SVG import work, no reset, migration or crash lines in logcat.

Not checked: a new backup round trip (export only offers the share sheet, which cannot save on the emulator), a physical phone, the production app ID, Android 7 or 8. One "not responding" dialog appeared while the arm64 build ran under the emulator's ARM translation; its cause is not known. With the native x86_64 build, the sequence before it (lockout, system PIN, cancel, app PIN, Settings, scroll) ran three times with no hang. The baseline's PIN storage and settings code matches 1.12.2 (`ae95e0f` to `f43917b` only moves PIN hashing to an isolate). `libsqlite3.so` (SQLite 3.53.4) is identical in baseline and corrected candidate.

1. **`flutter_secure_storage` 10 to 11.2.0** (highest user risk). *Verify before execution:* read the 11.0.0 changelog and migration notes; confirm Android storage backend, cipher, and any wipe-on-failure option; confirm values written by 10.x are read back by 11.x on a real device. Decide whether to pass explicit options.
2. **`local_auth` 2 to 3.0.4** (done in code). Affects unlock only, not stored data, but breaking unlock is a lockout. *Verify:* Android activity requirements (`FlutterFragmentActivity`), API renames, and the fail-closed behaviour in ADR-0004.
3. **`file_picker` 12 to 13.6.3** (done in code). Was a beta constraint. Backup import and export depend on it: test import, export and share end to end on a device.
4. **`sqlite3` / `sqlite3_flutter_libs`** (done in code). The move to `sqlite3` 3.x build hooks had already happened; see 2d above.

Android theme note: the `local_auth` README asks for a `Theme.AppCompat` `LaunchTheme` to avoid crashes on Android 8 and below. The app uses `Theme.Light/Black.NoTitleBar`. The 2.3.0 README said the same and the underlying `androidx.biometric` 1.1.0 is unchanged, so this upgrade does not change it. Biometric unlock has not been tried on Android 7 or 8.

### Phase 3: blocked or deferred (find the blocker first)
`flex_color_scheme` 9.0.0, `google_fonts` 9.0.0, `flutter_slidable` 5.2.0, `sqlite3` 3.9.1 and `xml` 7.1.0 are not resolvable today. Record the real cause per package with `flutter pub deps` / a dry-run on a scratch branch (likely a constraint in another package, not necessarily the SDK). Revisit when the blocker moves.
- `flex_color_scheme` and `google_fonts` affect the theme and the design-token guard (ADR-0010): visual regression check against screenshots.

### Phase 4: dev tooling and transitive majors
`build_runner` 2.17.1, `analyzer` / `_fe_analyzer_shared` and `test` follow `drift_dev`; `flutter_lints` check. These ship no code to users, but regenerate and review `.g.dart` diffs.

## 4. Before starting
- Re-run `flutter pub outdated` (the 109 figure includes dev and transitive packages; only the direct list above is actionable).
- Phase "-1" (done, no user-visible change): DB-path test and frozen v1.12.0 encrypted backup fixture. Limits: the path test mocks `getDatabasesPath`, so it cannot catch `sqflite` itself returning a different folder on a device; neither test covers secure storage or an in-place upgrade. The release gate still covers those.
- Work on a branch per phase; do not combine a data-tier family with anything else (exception: 2b to 2d share one PR by the user's decision on 2026-12-23).
