import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Lokale SQLite-Datei im App-Datenverzeichnis.
// TODO(phase4): SQLCipher-Verschlüsselung (sqlite3 Hook-Option) aktivieren.
QueryExecutor openAppConnection() => driftDatabase(name: 'finanztool');
