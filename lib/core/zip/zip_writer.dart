import 'dart:convert';
import 'dart:typed_data';

/// Minimaler ZIP-Schreiber (Methode „stored“, ohne Kompression) – reicht für
/// CSV-Exporte und braucht keine zusätzliche Abhängigkeit.
Uint8List buildZip(Map<String, List<int>> files, {DateTime? timestamp}) {
  final time = timestamp ?? DateTime.now();
  final dosTime = (time.hour << 11) | (time.minute << 5) | (time.second ~/ 2);
  final dosDate = ((time.year - 1980) << 9) | (time.month << 5) | time.day;

  final out = BytesBuilder();
  final central = BytesBuilder();
  var offset = 0;

  for (final entry in files.entries) {
    final name = utf8.encode(entry.key);
    final data = entry.value;
    final crc = crc32(data);

    final local = ByteData(30);
    local.setUint32(0, 0x04034b50, Endian.little);
    local.setUint16(4, 20, Endian.little); // Version
    local.setUint16(6, 0x0800, Endian.little); // UTF-8-Dateinamen
    local.setUint16(8, 0, Endian.little); // stored
    local.setUint16(10, dosTime, Endian.little);
    local.setUint16(12, dosDate, Endian.little);
    local.setUint32(14, crc, Endian.little);
    local.setUint32(18, data.length, Endian.little);
    local.setUint32(22, data.length, Endian.little);
    local.setUint16(26, name.length, Endian.little);
    local.setUint16(28, 0, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(name);
    out.add(data);

    final dir = ByteData(46);
    dir.setUint32(0, 0x02014b50, Endian.little);
    dir.setUint16(4, 20, Endian.little);
    dir.setUint16(6, 20, Endian.little);
    dir.setUint16(8, 0x0800, Endian.little);
    dir.setUint16(10, 0, Endian.little);
    dir.setUint16(12, dosTime, Endian.little);
    dir.setUint16(14, dosDate, Endian.little);
    dir.setUint32(16, crc, Endian.little);
    dir.setUint32(20, data.length, Endian.little);
    dir.setUint32(24, data.length, Endian.little);
    dir.setUint16(28, name.length, Endian.little);
    dir.setUint16(30, 0, Endian.little);
    dir.setUint16(32, 0, Endian.little);
    dir.setUint16(34, 0, Endian.little);
    dir.setUint16(36, 0, Endian.little);
    dir.setUint32(38, 0, Endian.little);
    dir.setUint32(42, offset, Endian.little);
    central.add(dir.buffer.asUint8List());
    central.add(name);

    offset += 30 + name.length + data.length;
  }

  final centralBytes = central.toBytes();
  out.add(centralBytes);
  final end = ByteData(22);
  end.setUint32(0, 0x06054b50, Endian.little);
  end.setUint16(4, 0, Endian.little);
  end.setUint16(6, 0, Endian.little);
  end.setUint16(8, files.length, Endian.little);
  end.setUint16(10, files.length, Endian.little);
  end.setUint32(12, centralBytes.length, Endian.little);
  end.setUint32(16, offset, Endian.little);
  end.setUint16(20, 0, Endian.little);
  out.add(end.buffer.asUint8List());
  return out.toBytes();
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final b in data) {
    crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}
