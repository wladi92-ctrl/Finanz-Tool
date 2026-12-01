import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';

import '../../core/crypto/backup_crypto.dart';
import '../../core/ids/ids.dart';
import '../db/database.dart';

typedef TableDump = Map<String, List<Map<String, Object?>>>;

class ImportResult {
  const ImportResult({required this.inserted, required this.updated, required this.skipped});
  final int inserted;
  final int updated;
  final int skipped;
}

/// Export/Import der kompletten Daten als verschlüsselte Datei.
///
/// Import führt zusammen statt zu überschreiben: Pro Datensatz (UUID) gewinnt
/// der neuere `updated_at`. Gelöschte Datensätze (Soft-Delete) werden mit
/// übertragen. Der Import läuft in einer Transaktion – bei Fehlern wird
/// nichts übernommen.
class BackupService {
  BackupService(this.db, {this.kdf = const KdfParams(), Clock clock = systemClock}) : _clock = clock;

  final AppDatabase db;
  final KdfParams kdf;
  final Clock _clock;

  Future<TableDump> dumpTables() async {
    final result = <String, List<Map<String, Object?>>>{};
    for (final name in db.syncTableNames) {
      final rows = await db.customSelect('SELECT * FROM $name ORDER BY id').get();
      result[name] = [for (final r in rows) Map<String, Object?>.of(r.data)];
    }
    return result;
  }

  Future<Uint8List> export(String password) async {
    final dump = await dumpTables();
    return BackupCrypto.encrypt(
      plaintext: utf8.encode(jsonEncode({'tables': dump})),
      password: password,
      kdf: kdf,
      meta: {
        'app': 'finanztool',
        'schemaVersion': db.schemaVersion,
        'exportedAt': _clock().toUtc().toIso8601String(),
      },
    );
  }

  /// Wirft [WrongPasswordException] oder [BackupFormatException].
  Future<ImportResult> import(List<int> fileBytes, String password) async {
    final decrypted = await BackupCrypto.decrypt(fileBytes, password);
    final version = decrypted.header['schemaVersion'];
    if (version is! int) {
      throw const BackupFormatException('Backup ohne Schemaversion.');
    }
    if (version > db.schemaVersion) {
      throw const BackupFormatException(
          'Das Backup stammt aus einer neueren App-Version. Bitte zuerst die App aktualisieren.');
    }
    if (version < db.schemaVersion) {
      // TODO(phase2): ältere Backups beim Import auf das aktuelle Schema heben.
      throw const BackupFormatException('Backup-Schema ist veraltet und wird noch nicht unterstützt.');
    }
    final TableDump tables;
    try {
      final json = (jsonDecode(utf8.decode(decrypted.plaintext)) as Map).cast<String, Object?>();
      final rawTables = (json['tables']! as Map).cast<String, Object?>();
      tables = {
        for (final e in rawTables.entries)
          e.key: [
            for (final row in e.value! as List) (row as Map).cast<String, Object?>(),
          ],
      };
    } catch (_) {
      throw const BackupFormatException('Backup-Inhalt ist beschädigt.');
    }
    return merge(tables);
  }

  /// Führt [tables] in die Datenbank zusammen (neuester `updated_at` gewinnt).
  Future<ImportResult> merge(TableDump tables) async {
    final columnsByTable = {
      for (final t in db.allTables) t.actualTableName: {for (final c in t.$columns) c.$name},
    };

    // Erst komplett prüfen, dann schreiben.
    for (final entry in tables.entries) {
      final columns = columnsByTable[entry.key];
      if (columns == null) {
        throw BackupFormatException('Unbekannte Tabelle im Backup: ${entry.key}');
      }
      for (final row in entry.value) {
        if (row['id'] is! String || row['updated_at'] is! int || row['created_at'] is! int) {
          throw BackupFormatException('Ungültiger Datensatz in ${entry.key}.');
        }
        for (final key in row.keys) {
          if (!columns.contains(key)) {
            throw BackupFormatException('Unbekannte Spalte $key in ${entry.key}.');
          }
        }
        for (final value in row.values) {
          if (value != null && value is! int && value is! String && value is! bool) {
            throw BackupFormatException('Ungültiger Wert in ${entry.key}.');
          }
        }
      }
    }

    var inserted = 0;
    var updated = 0;
    var skipped = 0;
    await db.transaction(() async {
      for (final entry in tables.entries) {
        final table = entry.key;
        for (final row in entry.value) {
          final id = row['id']! as String;
          final incomingUpdated = row['updated_at']! as int;
          final existing = await db
              .customSelect('SELECT updated_at FROM $table WHERE id = ?',
                  variables: [Variable.withString(id)])
              .getSingleOrNull();
          if (existing != null && existing.read<int>('updated_at') >= incomingUpdated) {
            skipped++;
            continue;
          }
          final keys = row.keys.toList();
          final placeholders = List.filled(keys.length, '?').join(', ');
          await db.customStatement(
            'INSERT OR REPLACE INTO $table (${keys.join(', ')}) VALUES ($placeholders)',
            [
              for (final k in keys)
                switch (row[k]) {
                  final bool b => b ? 1 : 0,
                  final other => other,
                },
            ],
          );
          if (existing == null) {
            inserted++;
          } else {
            updated++;
          }
        }
      }
    });
    db.notifyUpdates({for (final t in db.allTables) TableUpdate.onTable(t)});
    return ImportResult(inserted: inserted, updated: updated, skipped: skipped);
  }
}
