import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// PIN-Hashing mit Argon2id. Der PIN selbst wird nie gespeichert.
class PinHasher {
  const PinHasher({this.memoryKiB = 8192, this.iterations = 2});

  final int memoryKiB;
  final int iterations;

  static List<int> newSalt([Random? random]) {
    final rnd = random ?? Random.secure();
    return List<int>.generate(16, (_) => rnd.nextInt(256));
  }

  Future<String> hash(String pin, List<int> salt) {
    final memory = memoryKiB;
    final iter = iterations;
    return Isolate.run(() async {
      final algorithm = Argon2id(memory: memory, iterations: iter, parallelism: 1, hashLength: 32);
      final key = await algorithm.deriveKeyFromPassword(password: pin, nonce: salt);
      return base64Encode(await key.extractBytes());
    });
  }

  Future<bool> verify(String pin, List<int> salt, String expectedHash) async {
    final actual = await hash(pin, salt);
    // Vergleich ohne frühen Abbruch.
    if (actual.length != expectedHash.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// PIN muss 4–8 Ziffern haben.
String? validatePin(String pin) {
  if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) return 'PIN muss aus 4 bis 8 Ziffern bestehen';
  return null;
}

/// Wartezeit nach Fehlversuchen: ab dem 5. Fehlversuch 30 s, danach je
/// weiterem Fehlversuch 30 s mehr (max. 15 min).
Duration lockoutAfter(int failures) {
  if (failures < 5) return Duration.zero;
  final seconds = 30 * (failures - 4);
  return Duration(seconds: seconds > 900 ? 900 : seconds);
}
