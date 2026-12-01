import 'dart:io';

import '../backup/backup_service.dart';

class SyncResult {
  const SyncResult({required this.importedFiles, required this.inserted, required this.updated, required this.path});
  final int importedFiles;
  final int inserted;
  final int updated;
  final String path;
}

/// Sync über einen Ordner, den der Nutzer selbst synchronisiert (OneDrive,
/// Nextcloud, Syncthing …). Ablauf: alle Sync-Dateien im Ordner einlesen und
/// zusammenführen (inkl. Konfliktkopien des Cloud-Clients), dann den
/// gemeinsamen Stand verschlüsselt zurückschreiben. Pro Datensatz gewinnt die
/// neueste Änderung.
class FolderSync {
  FolderSync(this.backup);

  final BackupService backup;

  static const String fileName = 'finanztool-sync.ftbackup';

  Future<SyncResult> sync(String folder, String password) async {
    final dir = Directory(folder);
    if (!await dir.exists()) {
      throw FileSystemException('Sync-Ordner nicht gefunden', folder);
    }
    final candidates = await dir
        .list()
        .where((e) => e is File)
        .cast<File>()
        .where((f) {
          final name = f.uri.pathSegments.last.toLowerCase();
          return name.startsWith('finanztool-sync') && name.endsWith('.ftbackup');
        })
        .toList();

    var inserted = 0;
    var updated = 0;
    for (final file in candidates) {
      final result = await backup.import(await file.readAsBytes(), password);
      inserted += result.inserted;
      updated += result.updated;
    }

    final target = File('${dir.path}${Platform.pathSeparator}$fileName');
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(await backup.export(password), flush: true);
    await tmp.rename(target.path);
    return SyncResult(
      importedFiles: candidates.length,
      inserted: inserted,
      updated: updated,
      path: target.path,
    );
  }
}
