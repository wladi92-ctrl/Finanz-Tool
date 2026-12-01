import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/device/device_controller.dart';
import '../../../data/providers.dart';
import '../../../data/sync/folder_sync.dart';

bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Letzter Sync-Status für die Anzeige in den Einstellungen.
class SyncStatus extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? message) => state = message;
}

final syncStatusProvider = NotifierProvider<SyncStatus, String?>(SyncStatus.new);

/// Führt den Ordner-Sync aus, wenn er eingerichtet ist. Fehler landen im Status.
Future<SyncResult?> runFolderSync(WidgetRef ref) async {
  final settings = await ref.read(deviceControllerProvider.future);
  final folder = settings.syncFolder;
  final password = settings.syncPassword;
  if (folder == null || password == null) return null;
  try {
    final result = await FolderSync(ref.read(backupServiceProvider)).sync(folder, password);
    final now = DateTime.now();
    await ref.read(deviceControllerProvider.notifier).markSynced(now);
    ref.read(syncStatusProvider.notifier).set(
        'Synchronisiert ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} – '
        '${result.inserted} neu, ${result.updated} aktualisiert');
    return result;
  } catch (e) {
    ref.read(syncStatusProvider.notifier).set('Sync fehlgeschlagen: $e');
    return null;
  }
}

/// Sperrt die App per PIN (und auf Android per Biometrie) beim Start und
/// nach Rückkehr aus dem Hintergrund. Auf dem Desktop läuft hier auch der
/// automatische Ordner-Sync beim Start, Minimieren und Beenden.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> {
  AppLifecycleListener? _listener;
  DateTime? _hiddenAt;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onHide: _onHide,
      onShow: _onShow,
      onExitRequested: _onExitRequested,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoSync());
  }

  @override
  void dispose() {
    _listener?.dispose();
    super.dispose();
  }

  Future<void> _autoSync() async {
    if (!isDesktop || _syncing) return;
    final settings = await ref.read(deviceControllerProvider.future);
    if (!settings.autoSync || !settings.syncConfigured) return;
    _syncing = true;
    try {
      await runFolderSync(ref);
    } finally {
      _syncing = false;
    }
  }

  void _onHide() {
    _hiddenAt = DateTime.now();
    unawaited(_autoSync());
  }

  void _onShow() {
    final hidden = _hiddenAt;
    _hiddenAt = null;
    final settings = ref.read(deviceControllerProvider).value;
    if (hidden == null || settings == null || !settings.hasPin) return;
    if (DateTime.now().difference(hidden).inSeconds >= settings.lockAfterSeconds) {
      ref.read(lockControllerProvider.notifier).lock();
    }
  }

  Future<AppExitResponse> _onExitRequested() async {
    await _autoSync();
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {
    final device = ref.watch(deviceControllerProvider);
    final locked = ref.watch(lockControllerProvider);
    return switch (device) {
      AsyncData(:final value) when value.hasPin && locked => const LockScreen(),
      AsyncData() => widget.child,
      AsyncError() => widget.child,
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  final _pin = TextEditingController();
  final _auth = LocalAuthentication();
  String? _error;
  bool _busy = false;
  bool _biometricsAvailable = false;

  @override
  void initState() {
    super.initState();
    _initBiometrics();
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _initBiometrics() async {
    if (!Platform.isAndroid) return;
    final settings = await ref.read(deviceControllerProvider.future);
    if (!settings.biometrics) return;
    try {
      final available = await _auth.canCheckBiometrics && (await _auth.getAvailableBiometrics()).isNotEmpty;
      if (!mounted) return;
      setState(() => _biometricsAvailable = available);
      if (available) await _biometric();
    } catch (_) {
      // Ohne Biometrie bleibt der PIN.
    }
  }

  Future<void> _biometric() async {
    try {
      final ok = await _auth.authenticate(localizedReason: 'Finanztool entsperren', biometricOnly: true);
      if (ok && mounted) ref.read(lockControllerProvider.notifier).unlock();
    } catch (_) {
      if (mounted) setState(() => _error = 'Biometrie nicht möglich – bitte PIN eingeben.');
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref.read(deviceControllerProvider.notifier).checkPin(_pin.text);
    if (!mounted) return;
    _pin.clear();
    switch (result) {
      case PinCheck.ok:
        ref.read(lockControllerProvider.notifier).unlock();
      case PinCheck.wrong:
        setState(() => _error = 'Falscher PIN');
      case PinCheck.lockedOut:
        final until = ref.read(deviceControllerProvider).value?.lockedUntilMs;
        final seconds = until == null ? 0 : ((until - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
        setState(() => _error = 'Zu viele Fehlversuche – bitte ${seconds > 0 ? seconds : 30} s warten.');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text('Finanztool ist gesperrt', style: theme.textTheme.titleLarge),
                const SizedBox(height: 24),
                TextField(
                  controller: _pin,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 8,
                  style: theme.textTheme.headlineSmall,
                  decoration: InputDecoration(labelText: 'PIN', errorText: _error, counterText: ''),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Entsperren'),
                  ),
                ),
                if (_biometricsAvailable) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _biometric,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Mit Biometrie entsperren'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
