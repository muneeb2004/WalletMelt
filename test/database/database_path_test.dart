import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:wallet_melt/src/data/local/wallet_melt_database.dart';

/// Pins where the production database lives. If this fails, existing users
/// would open an empty database and see their data as lost. See
/// WalletMelt/06-Knowledge/Dependency-Upgrade-Roadmap.md, invariant 1.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const sqflite = MethodChannel('com.tekartik.sqflite');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;

  setUp(() {
    databaseFactory = databaseFactorySqflitePlugin;
    dir = Directory.systemTemp.createTempSync('wm_db_path_');
    messenger.setMockMethodCallHandler(sqflite,
        (call) async => call.method == 'getDatabasesPath' ? dir.path : null);
    WalletMeltDatabase.resetSingletonForTesting();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(sqflite, null);
    WalletMeltDatabase.resetSingletonForTesting();
    dir.deleteSync(recursive: true);
  });

  test('open() uses <sqflite databases path>/wallet_melt.db and keeps its data',
      () async {
    final file = File(p.join(dir.path, 'wallet_melt.db'));

    var db = await WalletMeltDatabase.open();
    await db.customStatement(
        "INSERT INTO categories (id, name, icon, color, isDefault, createdAt, updatedAt) VALUES ('keep','Keep','i','#000000',0,'2026-01-01','2026-01-01');");
    expect(file.existsSync(), isTrue);
    await db.close();

    db = await WalletMeltDatabase.open();
    final rows = await db
        .customSelect("SELECT name FROM categories WHERE id='keep'")
        .get();
    expect(rows.single.read<String>('name'), 'Keep');
    await db.close();
  });
}
