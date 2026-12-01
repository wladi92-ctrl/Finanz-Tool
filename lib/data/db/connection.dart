import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

const String databaseFileName = 'finanztool.sqlite';

/// Lokale SQLite-Datei im App-Datenverzeichnis (Windows: %APPDATA%, Android:
/// interner App-Speicher). Bewusst nicht im Dokumente-Ordner, damit z. B.
/// OneDrive keine offene Datenbankdatei synchronisiert.
// Optionale DB-Verschlüsselung: sqlite3 kann per Hook-Option SQLCipher statt SQLite
// bündeln; dann hier nach dem Öffnen `PRAGMA key` setzen (siehe README).
QueryExecutor openAppConnection() => LazyDatabase(() async {
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}$databaseFileName');
      await _migrateFromDocuments(file);
      return NativeDatabase.createInBackground(file);
    });

/// Frühere Versionen lagen im Dokumente-Ordner – einmalig umziehen.
Future<void> _migrateFromDocuments(File target) async {
  if (await target.exists()) return;
  try {
    final docs = await getApplicationDocumentsDirectory();
    final old = File('${docs.path}${Platform.pathSeparator}$databaseFileName');
    if (!await old.exists()) return;
    await old.copy(target.path);
    for (final suffix in ['-wal', '-shm']) {
      final side = File('${old.path}$suffix');
      if (await side.exists()) await side.copy('${target.path}$suffix');
    }
    await old.rename('${old.path}.umgezogen');
  } catch (_) {
    // Umzug ist best effort; im Zweifel startet die App mit leerer Datenbank
    // und die alte Datei bleibt unangetastet.
  }
}
