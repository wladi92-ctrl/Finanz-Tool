import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/crypto/pin.dart';
import 'device_settings.dart';

final deviceSettingsStoreProvider =
    Provider<DeviceSettingsStore>((ref) => DeviceSettingsStore(getApplicationSupportDirectory));

final pinHasherProvider = Provider<PinHasher>((ref) => const PinHasher());

enum PinCheck { ok, wrong, lockedOut }

/// Geräte-Einstellungen (PIN, Biometrie, Sync) mit Persistenz.
class DeviceController extends AsyncNotifier<DeviceSettings> {
  @override
  Future<DeviceSettings> build() => ref.read(deviceSettingsStoreProvider).load();

  Future<DeviceSettings> _current() async => state.value ?? await future;

  Future<void> _save(DeviceSettings settings) async {
    await ref.read(deviceSettingsStoreProvider).save(settings);
    state = AsyncData(settings);
  }

  Future<void> setPin(String pin) async {
    final salt = PinHasher.newSalt();
    final hash = await ref.read(pinHasherProvider).hash(pin, salt);
    final current = await _current();
    await _save(current.copyWith(
      pinHash: () => hash,
      pinSalt: () => base64Encode(salt),
      pinFailures: 0,
      lockedUntilMs: () => null,
    ));
  }

  Future<void> removePin() async {
    final current = await _current();
    await _save(current.copyWith(
      pinHash: () => null,
      pinSalt: () => null,
      pinFailures: 0,
      lockedUntilMs: () => null,
      biometrics: false,
    ));
  }

  /// Prüft den PIN inkl. Wartezeit nach Fehlversuchen.
  Future<PinCheck> checkPin(String pin, {DateTime? now}) async {
    final current = await _current();
    final time = now ?? DateTime.now();
    final until = current.lockedUntilMs;
    if (until != null && time.millisecondsSinceEpoch < until) return PinCheck.lockedOut;
    final hash = current.pinHash;
    final salt = current.pinSalt;
    if (hash == null || salt == null) return PinCheck.ok;
    final ok = await ref.read(pinHasherProvider).verify(pin, base64Decode(salt), hash);
    if (ok) {
      await _save(current.copyWith(pinFailures: 0, lockedUntilMs: () => null));
      return PinCheck.ok;
    }
    final failures = current.pinFailures + 1;
    final wait = lockoutAfter(failures);
    await _save(current.copyWith(
      pinFailures: failures,
      lockedUntilMs: () => wait == Duration.zero ? null : time.add(wait).millisecondsSinceEpoch,
    ));
    return wait == Duration.zero ? PinCheck.wrong : PinCheck.lockedOut;
  }

  Future<void> setBiometrics(bool enabled) async =>
      _save((await _current()).copyWith(biometrics: enabled));

  Future<void> setLockAfter(int seconds) async =>
      _save((await _current()).copyWith(lockAfterSeconds: seconds));

  Future<void> setSync({required String? folder, required String? password, bool? autoSync}) async =>
      _save((await _current()).copyWith(
        syncFolder: () => folder,
        syncPassword: () => password,
        autoSync: autoSync,
      ));

  Future<void> setAutoSync(bool enabled) async => _save((await _current()).copyWith(autoSync: enabled));

  Future<void> markSynced(DateTime at) async =>
      _save((await _current()).copyWith(lastSyncMs: () => at.millisecondsSinceEpoch));
}

final deviceControllerProvider =
    AsyncNotifierProvider<DeviceController, DeviceSettings>(DeviceController.new);

/// Ist die App gerade gesperrt?
class LockController extends Notifier<bool> {
  @override
  bool build() => true;

  void unlock() => state = false;
  void lock() => state = true;
}

final lockControllerProvider = NotifierProvider<LockController, bool>(LockController.new);
