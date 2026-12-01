# Finanztool – Kurzanleitung

## Installation

**Windows 10/11**
1. Lade im letzten grünen Lauf unter *Actions → Artifacts* die Datei `finanztool-windows-setup` herunter und entpacke sie.
2. Starte `Finanztool-Setup-….exe`. Die Installation braucht keine Adminrechte und landet unter `%LOCALAPPDATA%\Programs\Finanztool`.
3. Windows SmartScreen warnt, weil das Programm nicht gekauft-signiert ist: *Weitere Informationen → Trotzdem ausführen*.
4. Für Updates einfach den neuen Installer drüber installieren, die Daten bleiben erhalten.

Ohne Installation geht es mit `finanztool-windows-portable`: entpacken, `finanztool.exe` starten.

**Android (ab 8.0)**
1. Lade `finanztool-android` herunter, entpacke die ZIP-Datei und kopiere `app-release.apk` aufs Handy.
2. Öffne die APK und erlaube die Installation aus dieser Quelle.
3. Updates installierst du genauso über die alte Version drüber. Das klappt, weil jede APK mit demselben Schlüssel signiert ist.

## Wo liegen meine Daten?

- **Windows:** `%APPDATA%\de.finanztool\finanztool\finanztool.sqlite`. Der Ordner kann je nach Build leicht anders heißen; Suchbegriff „finanztool.sqlite“.
- **Android:** im internen App-Speicher. Andere Apps haben keinen Zugriff darauf.
- Die Daten liegen nur auf dem Gerät. Es gibt keinen Server und kein Konto.

## Erste Schritte

1. Die **Einrichtung** fragt nach Personen, dem Ich-Profil, dem Einkommen, den Fixkosten, Schulden und Sparkonten. Alles außer den Personen ist optional.
2. Wenn du dich erst umsehen willst, nimm **Mit Demo-Daten ausprobieren**. Die Demo-Daten sind erfunden, oben steht ein Hinweisbalken, und *Löschen* entfernt sie vollständig.
3. Unter **Einstellungen** kannst du dann noch Folgendes einstellen:
   - Schwellwert für „knappe“ Monate
   - Planungshorizont
   - Person, die bei Aufteilungen die Rest-Cent bekommt
   - App-Sperre

## Bereiche

| Bereich | Wofür |
|---|---|
| Übersicht | Aktueller Monat (Haushalt und „Ich“), Ausgleich, 12-Monats-Vorschau, Termine der nächsten 30 Tage, Schulden und Sparen |
| Matrix | Positionen × Monate. Antippen = Monatswert überschreiben, zurücksetzen oder eine Notiz/Erinnerung anlegen |
| Soll/Ist | Tatsächliche Ausgaben gegen den Plan, CSV-Import von Kontoumsätzen |
| Ausgleich | Wer schuldet wem wie viel, pro Monat als „ausgeglichen“ markierbar |
| Schulden | Tilgungspläne mit Zins, Pausen, Sondertilgungen und Schlussrate |
| Sparen | Spartöpfe mit Phasen, Entnahmen, Zielen und Diagramm |
| Szenarien | „Was wäre, wenn“ gegen den Basisplan, beliebig viele nebeneinander |
| Auswertungen | Diagramme zu Kategorien, freier Verfügung, Sparsaldo und Tilgung |
| Geschenke | Anlässe mit Budget, fließen in die Position „Geschenke“ |
| Positionen / Einkommen | Grunddaten pflegen |

**Schnelleingabe:** Tippe auf **Ausgabe** (Übersicht oder Soll/Ist), gib den Betrag ein und tippe die Kategorie an. Damit ist die Ausgabe gespeichert.

**Wichtig:** Sparraten und Tilgungsraten pflegst du entweder in der Matrix oder im jeweiligen Bereich (Sparen bzw. Schulden). Beide Stellen zeigen dieselben Zahlen.

## Aufteilung zwischen Personen

Jede Position hat einen **Zahler** (von wessen Konto) und eine **Aufteilung** (wer sie trägt). Daraus ergibt sich unter *Ausgleich*, wer wem wie viel überweist.

Quartals- und Jahreskosten können „monatlich geglättet“ abgerechnet werden. Im Budget belasten sie dann weiter den Fälligkeitsmonat, in der Verrechnung zwischen den Personen zählt aber jeden Monat ein gleich großer Anteil.

## Sicherheit

- **App-Sperre:** unter *Einstellungen → Sicherheit*. Der PIN hat 4 bis 8 Ziffern. Ab dem 5. Fehlversuch muss man warten, und die Wartezeit wird mit jedem weiteren Fehlversuch länger.
- Auf Android kannst du zusätzlich mit **Fingerabdruck oder Gesicht** entsperren.
- PIN und Sync-Passwort gelten **nur für das jeweilige Gerät**. Sie landen weder im Backup noch im Sync.

## Backup und Sync

- **Backup:** *Einstellungen → Backup exportieren* erzeugt eine mit AES-256-GCM verschlüsselte Datei. Ohne das Passwort lässt sie sich nicht wiederherstellen.
- **Import führt zusammen**, er überschreibt nicht. Bei jedem Eintrag gewinnt die neueste Änderung. Gelöschtes bleibt gelöscht.
- **Sync unter Windows:** Wähle unter *Sync zwischen Geräten* einen Ordner, der von einem Cloud-Dienst synchronisiert wird (OneDrive, Nextcloud o. ä.), und lege ein Passwort fest. Die App gleicht dann automatisch beim Start, beim Minimieren und beim Beenden ab. Konfliktkopien des Cloud-Clients werden mit eingelesen.
- **Sync auf Android:** *Mit Sync-Datei abgleichen*. Wähle dort `finanztool-sync.ftbackup`, z. B. über den OneDrive- oder Drive-Eintrag im Dateidialog. Die App führt beide Stände zusammen und fragt dann, wo der gemeinsame Stand gespeichert werden soll. Speichere ihn an derselben Stelle.
- Alle Geräte müssen **dasselbe Sync-Passwort** verwenden.

## Kontoumsätze importieren (CSV)

1. Lade im Online-Banking die Umsätze als CSV herunter.
2. Öffne *Soll/Ist → Import-Symbol* und wähle die Datei.
3. Kopfzeile und Spalten erkennt die App selbst. Prüfe die Vorschau und korrigiere die Zuordnung, falls nötig.
4. Speichere das Format unter einem Namen, z. B. „Sparkasse Giro“. Beim nächsten Import wird es automatisch genutzt.
5. Bereits importierte Buchungen werden übersprungen.

## Export

*Einstellungen → CSV-Export* erzeugt eine ZIP-Datei mit allen Tabellen. Die Dateien sind im deutschen Excel-Format und lassen sich per Doppelklick öffnen.
