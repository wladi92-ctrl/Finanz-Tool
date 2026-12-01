import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanztool/core/crypto/backup_crypto.dart';
import 'package:finanztool/core/crypto/pin.dart';
import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/core/time/year_month.dart';
import 'package:finanztool/data/backup/backup_service.dart';
import 'package:finanztool/data/db/database.dart';
import 'package:finanztool/data/device/device_controller.dart';
import 'package:finanztool/data/device/device_settings.dart';
import 'package:finanztool/data/repositories/budget_repository.dart';
import 'package:finanztool/data/sync/folder_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _fastKdf = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);
const _fastPin = PinHasher(memoryKiB: 64, iterations: 1);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('PIN', () {
    test('Validierung', () {
      expect(validatePin('1234'), isNull);
      expect(validatePin('12345678'), isNull);
      expect(validatePin('123'), isNotNull);
      expect(validatePin('12a4'), isNotNull);
      expect(validatePin('123456789'), isNotNull);
    });

    test('Hash prüft richtig und falsch', () async {
      final salt = PinHasher.newSalt();
      final hash = await _fastPin.hash('2468', salt);
      expect(await _fastPin.verify('2468', salt, hash), isTrue);
      expect(await _fastPin.verify('2469', salt, hash), isFalse);
      expect(hash, isNot(contains('2468')));
    });

    test('Wartezeit wächst ab dem 5. Fehlversuch', () {
      expect(lockoutAfter(4), Duration.zero);
      expect(lockoutAfter(5), const Duration(seconds: 30));
      expect(lockoutAfter(6), const Duration(seconds: 60));
      expect(lockoutAfter(100), const Duration(minutes: 15));
    });

    test('Controller: Fehlversuche führen zur Sperre, richtiger PIN setzt zurück', () async {
      final dir = await Directory.systemTemp.createTemp('device');
      addTearDown(() => dir.delete(recursive: true));
      final container = ProviderContainer(overrides: [
        deviceSettingsStoreProvider.overrideWithValue(DeviceSettingsStore(() async => dir)),
        pinHasherProvider.overrideWithValue(_fastPin),
      ]);
      addTearDown(container.dispose);
      final controller = container.read(deviceControllerProvider.notifier);
      await container.read(deviceControllerProvider.future);
      await controller.setPin('1357');
      final t0 = DateTime(2027, 1, 1, 12);
      for (var i = 0; i < 4; i++) {
        expect(await controller.checkPin('0000', now: t0), PinCheck.wrong);
      }
      expect(await controller.checkPin('0000', now: t0), PinCheck.lockedOut);
      // Auch der richtige PIN wird während der Wartezeit abgewiesen.
      expect(await controller.checkPin('1357', now: t0.add(const Duration(seconds: 10))), PinCheck.lockedOut);
      expect(await controller.checkPin('1357', now: t0.add(const Duration(seconds: 31))), PinCheck.ok);
      // Persistiert und zurückgesetzt.
      final stored = await DeviceSettingsStore(() async => dir).load();
      expect(stored.hasPin, isTrue);
      expect(stored.pinFailures, 0);
      await controller.removePin();
      expect((await DeviceSettingsStore(() async => dir).load()).hasPin, isFalse);
    });
  });

  group('Ordner-Sync', () {
    test('zwei Geräte gleichen sich über den Ordner ab, inkl. Konfliktkopie', () async {
      final folder = await Directory.systemTemp.createTemp('sync');
      addTearDown(() => folder.delete(recursive: true));
      final pc = AppDatabase(NativeDatabase.memory());
      final laptop = AppDatabase(NativeDatabase.memory());
      addTearDown(pc.close);
      addTearDown(laptop.close);

      await BudgetRepository(pc).savePerson(name: 'A');
      final pcSync = FolderSync(BackupService(pc, kdf: _fastKdf));
      final laptopSync = FolderSync(BackupService(laptop, kdf: _fastKdf));

      await pcSync.sync(folder.path, 'gemeinsam1');
      await BudgetRepository(laptop).savePerson(name: 'B');
      final r = await laptopSync.sync(folder.path, 'gemeinsam1');
      expect(r.inserted, greaterThan(0));
      await pcSync.sync(folder.path, 'gemeinsam1');

      final names = {for (final p in (await BudgetRepository(pc).load()).persons) p.name};
      expect(names, {'A', 'B'});

      // Konfliktkopie eines Cloud-Clients wird mit eingelesen.
      final third = AppDatabase(NativeDatabase.memory());
      addTearDown(third.close);
      await BudgetRepository(third).saveCategory(name: 'Nur auf Gerät 3');
      await File('${folder.path}${Platform.pathSeparator}finanztool-sync-GERAET3.ftbackup')
          .writeAsBytes(await BackupService(third, kdf: _fastKdf).export('gemeinsam1'));
      await pcSync.sync(folder.path, 'gemeinsam1');
      final cats = (await BudgetRepository(pc).load()).categories.map((c) => c.name);
      expect(cats, contains('Nur auf Gerät 3'));
    });

    test('falsches Passwort bricht ab, ohne etwas zu überschreiben', () async {
      final folder = await Directory.systemTemp.createTemp('sync');
      addTearDown(() => folder.delete(recursive: true));
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = BudgetRepository(db);
      await repo.saveIncome(sampleIncome(await repo.savePerson(name: 'A')));
      final sync = FolderSync(BackupService(db, kdf: _fastKdf));
      await sync.sync(folder.path, 'richtig123');
      final file = File('${folder.path}${Platform.pathSeparator}${FolderSync.fileName}');
      final before = await file.readAsBytes();
      await expectLater(sync.sync(folder.path, 'falsch'), throwsA(isA<WrongPasswordException>()));
      expect(await file.readAsBytes(), before);
    });
  });
}

IncomeDraft sampleIncome(String personId) => IncomeDraft(
      personId: personId,
      name: 'Test',
      amount: const Money(100000),
      from: const YearMonth(2027, 1),
    );
