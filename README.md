# Finanztool

Finanzübersicht und -planung für Mehrpersonen-Haushalte. Läuft auf Windows 10/11 und Android (ab 8.0, minSdk 26). Eine Flutter-Codebasis, alle Daten liegen lokal und offline (SQLite). Kein Konto, kein Server, keine Werbung.

## Stand: v1 (Phasen 0–4)

Monatsbudget mit Intervallen, Overrides und Matrix. Einkommen, Aufteilung und Ausgleich zwischen Personen. Schuldentilgung (Zins, Pausen, Sondertilgung, Schlussrate). Sparplan (Phasen, Entnahmen, Ziele). Szenarien als Overlays. Soll/Ist mit Schnelleingabe und Kontoumsatz-Import. Diagramme, Geschenke, CSV-Export. Verschlüsseltes Backup und Ordner-Sync. App-Sperre mit PIN und Biometrie.

Bedienung: siehe [docs/Kurzanleitung.md](docs/Kurzanleitung.md).

## Bauen

Die Builds laufen über GitHub Actions (`.github/workflows/ci.yml`): Analyse, Tests, Android-APK/AAB (signiert über die Secrets `ANDROID_KEYSTORE_BASE64` und `ANDROID_KEYSTORE_PASSWORD`), Windows-Installer (Inno Setup) und portable Windows-Version. Die fertigen Dateien liegen im jeweiligen Lauf unter **Actions → Lauf → Artifacts**.

Optionale DB-Verschlüsselung: Das Paket `sqlite3` kann über eine Hook-Option SQLCipher statt SQLite bündeln. Dann in `lib/data/db/connection.dart` nach dem Öffnen `PRAGMA key` setzen. Der Schlüssel müsste aus dem PIN oder dem System-Schlüsselspeicher kommen. Das ist vorbereitet, aber nicht aktiv.

Lokal (Flutter stable installiert):

```bash
flutter pub get
dart run build_runner build
flutter analyze
flutter test
flutter build apk --release      # Android
flutter build windows --release  # Windows (Visual Studio mit C++-Workload nötig)
```

## Architektur

```
lib/
  app/          App, Theme, Navigation
  core/         Money (Cent, int), YearMonth, Verschlüsselung, IDs
  data/         drift-Datenbank (Schema v1), Repository, Backup
  features/<x>/ domain (reines Dart, rechnet) · data · presentation (zeigt nur an)
test/           Unit-Tests der Domain, DB- und Backup-Tests
```

Designregeln: Geld nur als Integer-Cent. Jede Position existiert genau einmal, Matrix, Übersicht und Auswertungen lesen dieselben Daten. Die Oberfläche rechnet nichts. Alle Tabellen haben UUID, `updated_at` und Soft-Delete, damit später ein Sync möglich ist.
