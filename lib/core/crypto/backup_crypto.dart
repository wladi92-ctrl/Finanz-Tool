import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Parameter für Argon2id. Standard nach OWASP-Empfehlung (19 MiB, t=2, p=1).
class KdfParams {
  const KdfParams({
    this.memoryKiB = 19456,
    this.iterations = 2,
    this.parallelism = 1,
  });

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  Map<String, Object?> toJson(List<int> salt) => {
        'alg': 'argon2id',
        'memoryKiB': memoryKiB,
        'iterations': iterations,
        'parallelism': parallelism,
        'salt': base64Encode(salt),
      };
}

class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

class WrongPasswordException implements Exception {
  const WrongPasswordException();
  @override
  String toString() =>
      'Falsches Passwort oder beschädigte Datei. Es wurde nichts importiert.';
}

class DecryptedBackup {
  const DecryptedBackup({required this.header, required this.plaintext});
  final Map<String, Object?> header;
  final List<int> plaintext;
}

/// Verschlüsselte Backup-Datei:
/// JSON `{format, version, header (String), ciphertext, mac}`.
/// Der Header-String (Schemaversion, KDF, Salt, Nonce) ist als AAD
/// authentifiziert, Manipulation fällt also auf.
class BackupCrypto {
  static const String formatId = 'finanztool-backup';
  static const int formatVersion = 1;

  static Future<Uint8List> encrypt({
    required List<int> plaintext,
    required String password,
    required Map<String, Object?> meta,
    KdfParams kdf = const KdfParams(),
    Random? random,
  }) async {
    if (password.isEmpty) {
      throw const BackupFormatException('Passwort darf nicht leer sein.');
    }
    final rnd = random ?? Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final nonce = List<int>.generate(12, (_) => rnd.nextInt(256));
    final header = <String, Object?>{
      ...meta,
      'kdf': kdf.toJson(salt),
      'cipher': {'alg': 'aes-256-gcm', 'nonce': base64Encode(nonce)},
    };
    final headerString = jsonEncode(header);
    final key = await _deriveKey(password, salt, kdf);
    final box = await AesGcm.with256bits().encrypt(
      plaintext,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: utf8.encode(headerString),
    );
    final file = <String, Object?>{
      'format': formatId,
      'version': formatVersion,
      'header': headerString,
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(file)));
  }

  static Future<DecryptedBackup> decrypt(List<int> fileBytes, String password) async {
    final Map<String, Object?> file;
    final Map<String, Object?> header;
    final String headerString;
    final List<int> salt;
    final List<int> nonce;
    final List<int> cipherText;
    final List<int> mac;
    final KdfParams kdf;
    try {
      file = (jsonDecode(utf8.decode(fileBytes)) as Map).cast<String, Object?>();
      if (file['format'] != formatId) {
        throw const BackupFormatException('Keine Finanztool-Backup-Datei.');
      }
      if (file['version'] != formatVersion) {
        throw const BackupFormatException('Unbekannte Backup-Formatversion.');
      }
      headerString = file['header']! as String;
      header = (jsonDecode(headerString) as Map).cast<String, Object?>();
      final kdfJson = (header['kdf']! as Map).cast<String, Object?>();
      if (kdfJson['alg'] != 'argon2id') {
        throw const BackupFormatException('Unbekanntes KDF-Verfahren.');
      }
      kdf = KdfParams(
        memoryKiB: kdfJson['memoryKiB']! as int,
        iterations: kdfJson['iterations']! as int,
        parallelism: kdfJson['parallelism']! as int,
      );
      salt = base64Decode(kdfJson['salt']! as String);
      final cipherJson = (header['cipher']! as Map).cast<String, Object?>();
      if (cipherJson['alg'] != 'aes-256-gcm') {
        throw const BackupFormatException('Unbekanntes Verschlüsselungsverfahren.');
      }
      nonce = base64Decode(cipherJson['nonce']! as String);
      cipherText = base64Decode(file['ciphertext']! as String);
      mac = base64Decode(file['mac']! as String);
    } on BackupFormatException {
      rethrow;
    } catch (_) {
      throw const BackupFormatException('Datei ist kein gültiges Backup.');
    }

    final key = await _deriveKey(password, salt, kdf);
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: SecretKey(key),
        aad: utf8.encode(headerString),
      );
      return DecryptedBackup(header: header, plaintext: clear);
    } catch (_) {
      throw const WrongPasswordException();
    }
  }

  static Future<List<int>> _deriveKey(String password, List<int> salt, KdfParams kdf) {
    // Argon2id ist absichtlich teuer – im Hintergrund-Isolate rechnen,
    // damit die Oberfläche nicht einfriert.
    final memory = kdf.memoryKiB;
    final iterations = kdf.iterations;
    final parallelism = kdf.parallelism;
    return Isolate.run(() async {
      final algorithm = Argon2id(
        memory: memory,
        iterations: iterations,
        parallelism: parallelism,
        hashLength: 32,
      );
      final key = await algorithm.deriveKeyFromPassword(
        password: password,
        nonce: salt,
      );
      return key.extractBytes();
    });
  }
}
