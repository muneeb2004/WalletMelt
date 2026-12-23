import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wallet_melt/src/data/local/wallet_melt_database.dart' as local;
import 'package:wallet_melt/src/services/export/backup_encryption_service.dart';
import 'package:wallet_melt/src/services/export/backup_zip_extractor.dart';
import 'package:wallet_melt/src/services/export/export_file_writer.dart';
import 'package:wallet_melt/src/services/export/wallet_melt_json_backup_conflict_service.dart';
import 'package:wallet_melt/src/services/export/wallet_melt_json_backup_validator.dart';
import 'package:wallet_melt/src/services/export/wallet_melt_json_restore_dry_run_planner.dart';
import 'package:wallet_melt/src/services/export/wallet_melt_json_restore_plan.dart';
import 'package:wallet_melt/src/services/export/wallet_melt_json_restore_service.dart';
import 'package:wallet_melt/src/services/settings/settings_service.dart';
import 'package:wallet_melt/src/services/svg/svg_customization_service.dart';
import 'package:wallet_melt/src/types/category.dart';
import 'package:wallet_melt/src/types/settings.dart';

/// An encrypted backup written by v1.12.0 must restore on every later build.
/// See test/fixtures/backups/README.md.
const _fixture = 'test/fixtures/backups/walletmelt_v1.12.0_encrypted.bin';
const _passphrase = 'fixture-passphrase';

const _expectedCounts = {
  'categories': 10,
  'expenses': 2,
  'grocery_items': 1,
  'category_budgets': 1,
  'monthly_budgets': 1,
  'units': 12,
  'payees': 1,
  'stores': 1,
  'items': 1,
  'item_aliases': 1,
  'debt_records': 1,
  'debt_repayments': 1,
  'grocery_templates': 1,
  'subscriptions': 1,
  'essential_expense_templates': 1,
  'fuel_template_components': 1,
  'expense_items': 2,
  'receipts': 1,
  'fuel_transactions': 1,
  'fuel_components': 1,
  'accounts': 2,
  'account_movements': 2,
  'incomes': 1,
  'income_schedules': 1,
  'savings_goals': 1,
  'savings_contributions': 1,
  'committees': 1,
  'committee_events': 1,
};

class _Settings extends SettingsService {
  @override
  Future<WalletMeltSettings> load() async => WalletMeltSettings.defaults;
  @override
  Future<void> save(WalletMeltSettings settings) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('wm_fixture_');
    messenger.setMockMethodCallHandler(pathProvider, (_) async => tmp.path);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(pathProvider, null);
    tmp.deleteSync(recursive: true);
  });

  test('wrong passphrase is refused', () async {
    final bytes = File(_fixture).readAsBytesSync();
    await expectLater(
      WalletMeltBackupFile.fromBytes(bytes, passphrase: 'wrong'),
      throwsA(isA<InvalidBackupPassphraseException>()),
    );
  });

  for (final mode in [RestoreMode.fullReplace, RestoreMode.safeMerge]) {
    test(
        'v1.12.0 encrypted backup restores every table, receipt and icon (${mode.name})',
        () async {
      final backup = await WalletMeltBackupFile.fromBytes(
          File(_fixture).readAsBytesSync(),
          passphrase: _passphrase);
      expect(backup.isZip, isTrue);
      final validation =
          const WalletMeltJsonBackupValidator().validate(backup.jsonText);
      expect(validation.isValid, isTrue, reason: validation.error);

      final extract = Directory(p.join(tmp.path, 'extract'))..createSync();
      extractBackupZip(BackupZipExtractArgs(backup.zipBytes!, extract.path));
      expect(
          File(p.join(extract.path, 'icons', 'uploads', 'fixture.svg'))
              .existsSync(),
          isTrue);

      final db = local.WalletMeltDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final safety = File(p.join(tmp.path, 'safety.json'))
        ..writeAsStringSync('{"s":1}');
      final plan = const WalletMeltJsonRestoreDryRunPlanner().plan(
        jsonText: backup.jsonText,
        // Like the app, the plan sees what is already on the device: a fresh
        // install holds only the seeded default categories.
        localSnapshot: LocalAppSnapshot(
          expenses: const [],
          deletedExpenses: const [],
          categories: [
            for (final c in await db.select(db.categories).get())
              Category(
                id: c.id,
                name: c.name,
                icon: c.icon,
                color: c.color,
                isDefault: c.isDefault,
                createdAt: c.createdAt,
                updatedAt: c.updatedAt,
              ),
          ],
          budgets: const [],
          groceryItems: const [],
          settings: WalletMeltSettings.defaults,
        ),
        conflictSummary: const BackupConflictSummary(),
        settingsImportSelected: false,
        mode: mode,
      );
      final service = WalletMeltJsonRestoreService(
          database: db, settingsService: _Settings());
      final restore = mode == RestoreMode.fullReplace
          ? service.restoreFullReplace
          : service.restoreSafeMerge;
      final result = await restore(
        jsonText: backup.jsonText,
        dryRunPlan: plan,
        options: WalletMeltJsonRestoreOptions(mode: mode, confirmed: true),
        safetyBackup: ExportFileResult(
          path: safety.path,
          fileName: 'safety.json',
          mimeType: ExportFileWriter.jsonMimeType,
          byteCount: 7,
          createdAt: DateTime(2026),
        ),
        zipExtractDir: extract,
      );
      expect(result.success, isTrue, reason: result.errorMessage);

      for (final entry in _expectedCounts.entries) {
        final row = await db
            .customSelect('SELECT COUNT(*) AS c FROM ${entry.key};')
            .getSingle();
        expect(row.read<int>('c'), entry.value, reason: entry.key);
      }
      expect(await db.customSelect('PRAGMA foreign_key_check;').get(), isEmpty);

      final expense = await db
          .customSelect(
              "SELECT amount, accountId, storeId, receiptImageUri FROM expenses WHERE id='e1'")
          .getSingle();
      expect(expense.read<double>('amount'), 1200);
      expect(expense.read<String?>('accountId'), 'a1');
      expect(expense.read<String?>('storeId'), 's1');
      final receipt = expense.read<String>('receiptImageUri');
      final receiptFile = receipt.startsWith('file:')
          ? File.fromUri(Uri.parse(receipt))
          : File(receipt);
      expect(p.isWithin(tmp.path, receiptFile.path), isTrue, reason: receipt);
      expect(receiptFile.readAsBytesSync(), List<int>.generate(64, (i) => i));
      final row = await db
          .customSelect("SELECT uri FROM receipts WHERE expenseId='e1'")
          .getSingle();
      expect(row.read<String>('uri'), receipt);

      // The same import step AppState runs after a successful restore.
      SvgCustomizationService.instance.setBaseDirForTesting(tmp.path);
      final icons = await SvgCustomizationService.instance
          .importFiles(extract, replace: mode == RestoreMode.fullReplace);
      expect(icons, 1);
      expect(
          File(p.join(tmp.path, 'custom_icons', 'fixture.svg'))
              .readAsStringSync(),
          contains('<path'));
    });
  }
}
