import 'dart:convert';

/// CSV im deutschen Excel-Format: Semikolon, Anführungszeichen bei Bedarf,
/// CRLF, UTF-8 mit BOM.
String toCsv(List<List<String>> rows) {
  final buffer = StringBuffer('﻿');
  for (final row in rows) {
    buffer.write(row.map(_escape).join(';'));
    buffer.write('\r\n');
  }
  return buffer.toString();
}

String _escape(String value) {
  if (value.contains(';') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// Dekodiert Bankdateien: UTF-8 (mit/ohne BOM), sonst Latin-1/Windows-1252.
String decodeText(List<int> bytes) {
  var data = bytes;
  if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
    data = data.sublist(3);
  }
  try {
    return utf8.decode(data);
  } on FormatException {
    return latin1.decode(data, allowInvalid: true);
  }
}

/// Erkennt das Trennzeichen anhand der häufigsten Kandidaten.
String detectDelimiter(String text) {
  final sample = text.split('\n').take(30).join('\n');
  const candidates = [';', ',', '\t'];
  var best = ';';
  var bestCount = -1;
  for (final c in candidates) {
    final count = c.allMatches(sample).length;
    if (count > bestCount) {
      best = c;
      bestCount = count;
    }
  }
  return best;
}

/// RFC-4180-nahes Parsen (Anführungszeichen, verdoppelte Quotes, Umbrüche in Feldern).
List<List<String>> parseCsv(String text, {String? delimiter}) {
  final sep = delimiter ?? detectDelimiter(text);
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  final s = text.startsWith('﻿') ? text.substring(1) : text;

  void endField() {
    row.add(field.toString());
    field.clear();
  }

  void endRow() {
    endField();
    if (!(row.length == 1 && row.first.trim().isEmpty)) rows.add(row);
    row = <String>[];
  }

  while (i < s.length) {
    final ch = s[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == sep) {
      endField();
    } else if (ch == '\r') {
      // ignorieren, \n beendet die Zeile
    } else if (ch == '\n') {
      endRow();
    } else {
      field.write(ch);
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// Stabiler 64-Bit-FNV-1a-Hash (hex) für Duplikaterkennung.
/// Nutzt die 64-Bit-Ganzzahlarithmetik der nativen Dart-VM (Überlauf erwünscht).
String fnv1a64(String input) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(input)) {
    hash ^= byte;
    hash *= 0x100000001b3;
  }
  final hi = (hash >> 32) & 0xffffffff;
  final lo = hash & 0xffffffff;
  return hi.toRadixString(16).padLeft(8, '0') + lo.toRadixString(16).padLeft(8, '0');
}
