# Finanztool

Finanzübersicht und -planung für Mehrpersonen-Haushalte. Läuft auf Windows 10/11 und Android (ab 8.0, minSdk 26). Eine Flutter-Codebasis, alle Daten liegen lokal und offline (SQLite). Kein Konto, kein Server, keine Werbung.

## Stand: Phase 1 (MVP)

- Onboarding (Personen, Einkommen, Fixkosten) und optional ein klar markierter Demo-Datensatz
- Monatsbudget mit Intervallen (monatlich, quartalsweise mit frei wählbarem Startmonat, jährlich, einmalig, gewählte Monate), Betragsänderungen ab Monat
- Monatsmatrix (12 Monate, blätterbar). Monatswerte lassen sich überschreiben, sind markiert und einzeln zurücksetzbar. Notizen und Erinnerungen pro Monat und Position
- Einkommen je Person mit Gehaltsänderungen und Sonderzahlungen
- Freie Verfügung für den Haushalt und je Person („Ich“-Perspektive). Knappe und negative Monate werden farbig markiert, der Schwellwert ist einstellbar
- Aufteilung je Position (eine Person, gleichmäßig, Prozent, Festbetrag) mit Rest-Cent-Regel. Quartals- und Jahreskosten lassen sich bei der Abrechnung glätten
- Dashboard mit aktuellem Monat, Ausgleich zwischen den Personen, 12-Monats-Vorschau und Terminen der nächsten 30 Tage
- Verschlüsseltes Backup (AES-256-GCM, Argon2id). Der Import führt zusammen: pro Datensatz gewinnt die neueste Änderung

## Bauen

Die Builds laufen über GitHub Actions (`.github/workflows/ci.yml`): Analyse, Tests, Android-APK und Windows-Build. Die fertigen Dateien liegen im jeweiligen Lauf unter **Actions → Lauf → Artifacts**.

Lokal (Flutter stable installiert):

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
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
