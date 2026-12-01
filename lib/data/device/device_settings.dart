import 'dart:convert';
import 'dart:io';

/// Geräte-lokale Einstellungen. Liegen bewusst NICHT in der Datenbank:
/// Sie werden nicht gesichert und nicht synchronisiert (PIN, Sync-Ordner).
class DeviceSettings {
  const DeviceSettings({
    this.pinHash,
    this.pinSalt,
    this.pinFailures = 0,
    this.lockedUntilMs,
    this.biometrics = false,
    this.lockAfterSeconds = 60,
    this.syncFolder,
    this.syncPassword,
    this.autoSync = false,
    this.lastSyncMs,
  });

  final String? pinHash;
  final String? pinSalt;
  final int pinFailures;
  final int? lockedUntilMs;
  final bool biometrics;

  /// Sperre nach so vielen Sekunden im Hintergrund (0 = sofort).
  final int lockAfterSeconds;

  /// Sync-Ordner (Desktop), z. B. ein OneDrive-Ordner.
  final String? syncFolder;

  /// Backup-Passwort für den automatischen Sync – nur lokal gespeichert.
  final String? syncPassword;
  final bool autoSync;
  final int? lastSyncMs;

  bool get hasPin => pinHash != null && pinSalt != null;
  bool get syncConfigured => syncFolder != null && syncPassword != null;

  DeviceSettings copyWith({
    String? Function()? pinHash,
    String? Function()? pinSalt,
    int? pinFailures,
    int? Function()? lockedUntilMs,
    bool? biometrics,
    int? lockAfterSeconds,
    String? Function()? syncFolder,
    String? Function()? syncPassword,
    bool? autoSync,
    int? Function()? lastSyncMs,
  }) =>
      DeviceSettings(
        pinHash: pinHash == null ? this.pinHash : pinHash(),
        pinSalt: pinSalt == null ? this.pinSalt : pinSalt(),
        pinFailures: pinFailures ?? this.pinFailures,
        lockedUntilMs: lockedUntilMs == null ? this.lockedUntilMs : lockedUntilMs(),
        biometrics: biometrics ?? this.biometrics,
        lockAfterSeconds: lockAfterSeconds ?? this.lockAfterSeconds,
        syncFolder: syncFolder == null ? this.syncFolder : syncFolder(),
        syncPassword: syncPassword == null ? this.syncPassword : syncPassword(),
        autoSync: autoSync ?? this.autoSync,
        lastSyncMs: lastSyncMs == null ? this.lastSyncMs : lastSyncMs(),
      );

  Map<String, Object?> toJson() => {
        'pinHash': pinHash,
        'pinSalt': pinSalt,
        'pinFailures': pinFailures,
        'lockedUntilMs': lockedUntilMs,
        'biometrics': biometrics,
        'lockAfterSeconds': lockAfterSeconds,
        'syncFolder': syncFolder,
        'syncPassword': syncPassword,
        'autoSync': autoSync,
        'lastSyncMs': lastSyncMs,
      };

  static DeviceSettings fromJson(Map<String, Object?> j) => DeviceSettings(
        pinHash: j['pinHash'] as String?,
        pinSalt: j['pinSalt'] as String?,
        pinFailures: (j['pinFailures'] as int?) ?? 0,
        lockedUntilMs: j['lockedUntilMs'] as int?,
        biometrics: (j['biometrics'] as bool?) ?? false,
        lockAfterSeconds: (j['lockAfterSeconds'] as int?) ?? 60,
        syncFolder: j['syncFolder'] as String?,
        syncPassword: j['syncPassword'] as String?,
        autoSync: (j['autoSync'] as bool?) ?? false,
        lastSyncMs: j['lastSyncMs'] as int?,
      );
}

/// Speichert [DeviceSettings] als JSON-Datei im App-Datenverzeichnis.
class DeviceSettingsStore {
  DeviceSettingsStore(this.directory);

  /// Liefert das Verzeichnis (in der App: getApplicationSupportDirectory).
  final Future<Directory> Function() directory;

  Future<File> _file() async {
    final dir = await directory();
    await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}device.json');
  }

  Future<DeviceSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const DeviceSettings();
      final json = (jsonDecode(await file.readAsString()) as Map).cast<String, Object?>();
      return DeviceSettings.fromJson(json);
    } catch (_) {
      return const DeviceSettings();
    }
  }

  Future<void> save(DeviceSettings settings) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await tmp.rename(file.path);
  }
}
