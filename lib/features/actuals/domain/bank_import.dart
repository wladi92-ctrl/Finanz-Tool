import 'dart:convert';

import '../../../core/csv/csv.dart';
import '../../../core/money/money.dart';

/// Speicherbares Spalten-Mapping für Kontoumsatz-CSVs.
class CsvMapping {
  const CsvMapping({
    required this.name,
    required this.delimiter,
    required this.headerRow,
    required this.dateColumn,
    required this.amountColumn,
    this.textColumns = const [],
    this.ignoreIncoming = true,
  });

  final String name;
  final String delimiter;

  /// Index der Kopfzeile (Zeilen davor sind Vorspann der Bank).
  final int headerRow;
  final int dateColumn;
  final int amountColumn;

  /// Spalten, die zum Buchungstext zusammengesetzt werden (Empfänger, Zweck …).
  final List<int> textColumns;

  /// Gutschriften (positive Beträge) nicht als Ausgaben importieren.
  final bool ignoreIncoming;

  CsvMapping copyWith({
    String? name,
    int? headerRow,
    int? dateColumn,
    int? amountColumn,
    List<int>? textColumns,
    bool? ignoreIncoming,
  }) =>
      CsvMapping(
        name: name ?? this.name,
        delimiter: delimiter,
        headerRow: headerRow ?? this.headerRow,
        dateColumn: dateColumn ?? this.dateColumn,
        amountColumn: amountColumn ?? this.amountColumn,
        textColumns: textColumns ?? this.textColumns,
        ignoreIncoming: ignoreIncoming ?? this.ignoreIncoming,
      );

  String toJson() => jsonEncode({
        'name': name,
        'delimiter': delimiter,
        'headerRow': headerRow,
        'dateColumn': dateColumn,
        'amountColumn': amountColumn,
        'textColumns': textColumns,
        'ignoreIncoming': ignoreIncoming,
      });

  static CsvMapping? fromJson(String raw) {
    try {
      final m = (jsonDecode(raw) as Map).cast<String, Object?>();
      return CsvMapping(
        name: m['name']! as String,
        delimiter: m['delimiter']! as String,
        headerRow: m['headerRow']! as int,
        dateColumn: m['dateColumn']! as int,
        amountColumn: m['amountColumn']! as int,
        textColumns: [for (final v in m['textColumns']! as List) v as int],
        ignoreIncoming: m['ignoreIncoming']! as bool,
      );
    } catch (_) {
      return null;
    }
  }
}

class ParsedTransaction {
  const ParsedTransaction({required this.date, required this.amount, required this.text, required this.hash});
  final DateTime date;

  /// Ausgabe positiv, Gutschrift negativ.
  final Money amount;
  final String text;
  final String hash;
}

class ImportPreview {
  const ImportPreview({required this.transactions, required this.skipped, required this.incomingIgnored});
  final List<ParsedTransaction> transactions;

  /// Zeilen ohne lesbares Datum/Betrag.
  final int skipped;
  final int incomingIgnored;
}

/// Kopfzeile finden: erste Zeile mit ≥ 3 Spalten, deren Spaltenzahl auch die
/// Folgezeilen haben (Bank-Vorspann wie Kontonummer/Zeitraum wird übersprungen).
int guessHeaderRow(List<List<String>> rows) {
  for (var i = 0; i < rows.length; i++) {
    final n = rows[i].length;
    if (n < 3) continue;
    final next = rows.skip(i + 1).take(3).toList();
    if (next.isNotEmpty && next.every((r) => r.length == n)) return i;
  }
  return 0;
}

int _find(List<String> headers, List<String> keywords) {
  final lower = [for (final h in headers) h.toLowerCase()];
  for (final k in keywords) {
    for (var i = 0; i < lower.length; i++) {
      if (lower[i].contains(k)) return i;
    }
  }
  return -1;
}

/// Vorschlag für gängige deutsche Bankformate (Sparkasse, DKB, ING, Volksbank, comdirect …).
CsvMapping guessMapping(List<List<String>> rows, String delimiter) {
  final header = guessHeaderRow(rows);
  final headers = rows.isEmpty ? <String>[] : rows[header];
  var date = _find(headers, ['buchungstag', 'buchungsdatum', 'buchung', 'datum', 'valuta', 'date']);
  var amount = _find(headers, ['betrag', 'umsatz', 'amount']);
  final text = <int>[
    for (final k in [
      ['empfänger', 'auftraggeber', 'begünstigter', 'beguenstigter', 'zahlungspflichtiger', 'name'],
      ['verwendungszweck', 'buchungstext', 'beschreibung', 'vorgang'],
    ])
      if (_find(headers, k) case final i when i >= 0) i,
  ];
  if (date < 0) date = 0;
  if (amount < 0) amount = headers.length > 1 ? headers.length - 1 : 0;
  return CsvMapping(
    name: 'Neues Format',
    delimiter: delimiter,
    headerRow: header,
    dateColumn: date,
    amountColumn: amount,
    textColumns: text.toSet().toList(),
  );
}

DateTime? parseBankDate(String raw) {
  final s = raw.trim();
  final de = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{2,4})$').firstMatch(s);
  if (de != null) {
    var year = int.parse(de.group(3)!);
    if (year < 100) year += 2000;
    return _validDate(year, int.parse(de.group(2)!), int.parse(de.group(1)!));
  }
  final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (iso != null) {
    return _validDate(int.parse(iso.group(1)!), int.parse(iso.group(2)!), int.parse(iso.group(3)!));
  }
  return null;
}

DateTime? _validDate(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final date = DateTime(y, m, d);
  return date.month == m ? date : null;
}

/// Wendet das Mapping an. Bankbeträge: negativ = Abbuchung -> Ausgabe positiv.
/// Der Hash berücksichtigt gleiche Buchungen innerhalb der Datei (Zähler),
/// damit z. B. zwei identische Kaffee-Käufe am selben Tag nicht verschmelzen.
ImportPreview applyMapping(List<List<String>> rows, CsvMapping mapping) {
  final result = <ParsedTransaction>[];
  final seen = <String, int>{};
  var skipped = 0;
  var incoming = 0;
  for (final row in rows.skip(mapping.headerRow + 1)) {
    if (mapping.dateColumn >= row.length || mapping.amountColumn >= row.length) {
      skipped++;
      continue;
    }
    final date = parseBankDate(row[mapping.dateColumn]);
    final bank = Money.tryParse(row[mapping.amountColumn].replaceAll(RegExp(r'[A-Za-z]'), ''));
    if (date == null || bank == null) {
      skipped++;
      continue;
    }
    if (mapping.ignoreIncoming && !bank.isNegative) {
      incoming++;
      continue;
    }
    final text = [
      for (final c in mapping.textColumns)
        if (c < row.length && row[c].trim().isNotEmpty) row[c].trim(),
    ].join(' · ');
    final key = '${date.year}-${date.month}-${date.day}|${bank.cents}|${text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';
    final n = (seen[key] ?? 0) + 1;
    seen[key] = n;
    result.add(ParsedTransaction(date: date, amount: -bank, text: text, hash: fnv1a64('$key|$n')));
  }
  return ImportPreview(transactions: result, skipped: skipped, incomingIgnored: incoming);
}
