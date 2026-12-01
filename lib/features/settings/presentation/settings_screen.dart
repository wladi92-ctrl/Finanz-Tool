import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/crypto/backup_crypto.dart';
import '../../../core/money/money.dart';
import '../../../core/time/year_month.dart';
import '../../../core/zip/zip_writer.dart';
import '../../../data/providers.dart';
import '../../../data/repositories/budget_repository.dart';
import '../../../shared/widgets/common.dart';
import '../../budget/domain/models.dart';
import '../../reports/domain/csv_export.dart';
import '../../security/presentation/app_lock.dart';
import '../../../core/crypto/pin.dart';
import '../../../data/device/device_controller.dart';
import '../../../data/sync/folder_sync.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: AsyncDataView(
        value: ref.watch(budgetDataProvider),
        builder: (data) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const _Header('Personen'),
            for (final p in data.persons)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(p.name),
                subtitle: Text([
                  if (p.id == data.selfPersonId) 'Ich',
                  if (p.id == data.restCentPersonId) 'bekommt Rest-Cent',
                ].join(' · ')),
                onTap: () => _editPerson(context, ref, data, p),
              ),
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: const Text('Person hinzufügen'),
              onTap: () => _editPerson(context, ref, data, null),
            ),
            if (data.persons.length > 1) ...[
              _PersonChoice(
                label: '„Ich“-Perspektive',
                value: data.selfPersonId,
                persons: data.persons,
                onChanged: (id) => ref.read(budgetRepositoryProvider).setSetting(SettingKeys.selfPersonId, id),
              ),
              _PersonChoice(
                label: 'Rest-Cent bei Aufteilungen an',
                value: data.restCentPersonId,
                persons: data.persons,
                onChanged: (id) =>
                    ref.read(budgetRepositoryProvider).setSetting(SettingKeys.restCentPersonId, id),
              ),
            ],
            const _Header('Anzeige'),
            ListTile(
              leading: const Icon(Icons.warning_amber_outlined),
              title: const Text('Schwellwert „knapper Monat“'),
              subtitle: Text(data.settings.tightThreshold == null
                  ? 'nicht gesetzt – nur negative Monate werden markiert'
                  : 'unter ${data.settings.tightThreshold!.format()} freier Verfügung'),
              onTap: () => _editThreshold(context, ref, data.settings.tightThreshold),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'system', label: Text('System'), icon: Icon(Icons.brightness_auto)),
                  ButtonSegment(value: 'light', label: Text('Hell'), icon: Icon(Icons.light_mode)),
                  ButtonSegment(value: 'dark', label: Text('Dunkel'), icon: Icon(Icons.dark_mode)),
                ],
                selected: {data.settings.themeMode},
                onSelectionChanged: (s) =>
                    ref.read(budgetRepositoryProvider).setSetting(SettingKeys.themeMode, s.first),
              ),
            ),
            const _Header('Kategorien'),
            for (final c in data.categories)
              ListTile(
                dense: true,
                title: Text(c.name),
                onTap: () => _editCategory(context, ref, c),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Kategorie hinzufügen'),
              onTap: () => _editCategory(context, ref, null),
            ),
            const _Header('Sicherheit'),
            const _SecuritySection(),
            const _Header('Sync zwischen Geräten'),
            const _SyncSection(),
            const _Header('Daten'),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Backup exportieren'),
              subtitle: const Text('Verschlüsselte Datei (AES-256-GCM, Argon2id)'),
              onTap: () => _export(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Backup importieren'),
              subtitle: const Text('Führt zusammen: pro Eintrag gewinnt die neueste Änderung'),
              onTap: () => _import(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.table_view),
              title: const Text('CSV-Export aller Tabellen'),
              subtitle: const Text('ZIP mit Positionen, Matrix, Einkommen, Schulden, Sparplänen, Ist, Ausgleich, Geschenken'),
              onTap: () => _exportCsv(context, ref, data),
            ),
            ListTile(
              leading: const Icon(Icons.date_range),
              title: const Text('Planungshorizont'),
              subtitle: Text('${data.settings.horizonYears} Jahre'),
              onTap: () => _editHorizon(context, ref, data.settings.horizonYears),
            ),
            if (data.hasDemoData)
              ListTile(
                leading: const Icon(Icons.science_outlined),
                title: const Text('Demo-Daten löschen'),
                onTap: () async {
                  final ok = await confirm(context, 'Demo-Daten löschen?',
                      'Alle als Demo markierten Datensätze werden endgültig entfernt.');
                  if (ok) await ref.read(budgetRepositoryProvider).deleteDemoData();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<String?> _askText(BuildContext context, String title, String initial, {String? deleteLabel}) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          if (deleteLabel != null)
            TextButton(onPressed: () => Navigator.of(context).pop('\u0000delete'), child: Text(deleteLabel)),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: const Text('Speichern')),
        ],
      ),
    );
  }

  Future<void> _editPerson(BuildContext context, WidgetRef ref, BudgetData data, Person? person) async {
    final repo = ref.read(budgetRepositoryProvider);
    final result = await _askText(
      context,
      person == null ? 'Person hinzufügen' : 'Person bearbeiten',
      person?.name ?? '',
      deleteLabel: person != null && data.persons.length > 1 ? 'Löschen' : null,
    );
    if (result == null) return;
    if (result == '\u0000delete' && person != null) {
      final error = await repo.deletePerson(person.id);
      if (error != null && context.mounted) showMessage(context, error);
      return;
    }
    if (result.trim().isEmpty) return;
    await repo.savePerson(id: person?.id, name: result);
  }

  Future<void> _editCategory(BuildContext context, WidgetRef ref, Category? category) async {
    final repo = ref.read(budgetRepositoryProvider);
    final result = await _askText(
      context,
      category == null ? 'Kategorie hinzufügen' : 'Kategorie bearbeiten',
      category?.name ?? '',
      deleteLabel: category == null ? null : 'Löschen',
    );
    if (result == null) return;
    if (result == '\u0000delete' && category != null) {
      await repo.deleteCategory(category.id);
      return;
    }
    if (result.trim().isEmpty) return;
    await repo.saveCategory(id: category?.id, name: result);
  }

  Future<void> _editThreshold(BuildContext context, WidgetRef ref, Money? current) async {
    final controller = TextEditingController(text: moneyInputText(current));
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Schwellwert „knapp“'),
        content: Form(
          key: formKey,
          child: MoneyField(controller: controller, label: 'Freie Verfügung unter', allowEmpty: true, autofocus: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop('\u0000clear'), child: const Text('Entfernen')),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.of(context).pop(controller.text);
            },
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (result == null) return;
    final repo = ref.read(budgetRepositoryProvider);
    final money = result == '\u0000clear' ? null : Money.tryParse(result);
    await repo.setSetting(SettingKeys.tightThresholdCents, money?.cents.toString());
  }

  Future<String?> _askPassword(BuildContext context, {required bool confirmTwice}) {
    final first = TextEditingController();
    final second = TextEditingController();
    final formKey = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(confirmTwice ? 'Backup-Passwort festlegen' : 'Backup-Passwort'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: first,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Passwort'),
                validator: (v) {
                  if ((v ?? '').isEmpty) return 'Bitte Passwort eingeben';
                  if (confirmTwice && v!.length < 8) return 'Mindestens 8 Zeichen';
                  return null;
                },
              ),
              if (confirmTwice)
                TextFormField(
                  controller: second,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Passwort wiederholen'),
                  validator: (v) => v != first.text ? 'Passwörter stimmen nicht überein' : null,
                ),
              if (confirmTwice)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Ohne dieses Passwort lässt sich das Backup nicht wiederherstellen.'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.of(context).pop(first.text);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final password = await _askPassword(context, confirmTwice: true);
    if (password == null || !context.mounted) return;
    final service = ref.read(backupServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await service.export(password);
      final now = DateTime.now();
      final name = 'finanztool-backup-${now.year}${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}.ftbackup';
      final uri = await FilePicker.saveFile(fileName: name, bytes: bytes);
      if (uri == null) return;
      await _ensureWritten(uri, bytes);
      messenger.showSnackBar(const SnackBar(content: Text('Backup gespeichert.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export fehlgeschlagen: $e')));
    }
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref, BudgetData data) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final now = DateTime.now();
      final zip = buildZip(buildCsvExport(data, YearMonth.fromDate(now)));
      final name = 'finanztool-csv-${now.year}${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}.zip';
      final uri = await FilePicker.saveFile(fileName: name, bytes: zip);
      if (uri == null) return;
      await _ensureWritten(uri, zip);
      messenger.showSnackBar(const SnackBar(content: Text('CSV-Export gespeichert.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export fehlgeschlagen: $e')));
    }
  }

  Future<void> _editHorizon(BuildContext context, WidgetRef ref, int current) async {
    final years = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Planungshorizont'),
        children: [
          for (final y in const [10, 15, 20, 25, 30])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(y),
              child: Text('$y Jahre${y == current ? ' (aktuell)' : ''}'),
            ),
        ],
      ),
    );
    if (years == null) return;
    await ref.read(budgetRepositoryProvider).setSetting(SettingKeys.horizonYears, '$years');
  }

  /// Auf dem Desktop schreibt das Plugin je nach Version nicht selbst –
  /// dann die Datei hier schreiben.
  Future<void> _ensureWritten(Uri uri, List<int> bytes) async {
    if (uri.scheme != 'file') return;
    final file = File.fromUri(uri);
    if (!await file.exists() || await file.length() != bytes.length) {
      await file.writeAsBytes(bytes, flush: true);
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final file = await FilePicker.pickFile();
    if (file == null || !context.mounted) return;
    final password = await _askPassword(context, confirmTwice: false);
    if (password == null) return;
    try {
      final bytes = await file.readAsBytes();
      final result = await ref.read(backupServiceProvider).import(bytes, password);
      messenger.showSnackBar(SnackBar(
        content: Text('Import fertig: ${result.inserted} neu, ${result.updated} aktualisiert, '
            '${result.skipped} unverändert.'),
      ));
    } on WrongPasswordException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    } on BackupFormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import abgebrochen: ${e.message}')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import fehlgeschlagen: $e')));
    }
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _PersonChoice extends StatelessWidget {
  const _PersonChoice({
    required this.label,
    required this.value,
    required this.persons,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<Person> persons;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: DropdownButtonFormField<String>(
        key: ValueKey('$label-$value'),
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (final p in persons) DropdownMenuItem(value: p.id, child: Text(p.name))],
        onChanged: onChanged,
      ),
    );
  }
}

Future<String?> _askNewPin(BuildContext context) {
  final first = TextEditingController();
  final second = TextEditingController();
  final formKey = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('PIN festlegen'),
      content: Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: first,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Neuer PIN (4–8 Ziffern)'),
              validator: (v) => validatePin(v ?? ''),
            ),
            TextFormField(
              controller: second,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'PIN wiederholen'),
              validator: (v) => v != first.text ? 'PINs stimmen nicht überein' : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          onPressed: () {
            if (formKey.currentState!.validate()) Navigator.of(context).pop(first.text);
          },
          child: const Text('Speichern'),
        ),
      ],
    ),
  );
}

Future<bool> _confirmCurrentPin(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  final pin = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Aktuellen PIN eingeben'),
      content: TextField(
        controller: controller,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.of(context).pop(controller.text), child: const Text('OK')),
      ],
    ),
  );
  if (pin == null) return false;
  final result = await ref.read(deviceControllerProvider.notifier).checkPin(pin);
  if (result != PinCheck.ok && context.mounted) {
    showMessage(context, result == PinCheck.lockedOut ? 'Zu viele Fehlversuche – bitte warten.' : 'Falscher PIN');
  }
  return result == PinCheck.ok;
}

class _SecuritySection extends ConsumerWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceControllerProvider).value;
    if (device == null) return const SizedBox.shrink();
    final controller = ref.read(deviceControllerProvider.notifier);
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.pin_outlined),
          title: Text(device.hasPin ? 'PIN ändern' : 'App-Sperre mit PIN einrichten'),
          subtitle: const Text('Der PIN gilt nur für dieses Gerät und wird nicht gesichert.'),
          onTap: () async {
            if (device.hasPin && !await _confirmCurrentPin(context, ref)) return;
            if (!context.mounted) return;
            final pin = await _askNewPin(context);
            if (pin == null) return;
            ref.read(lockControllerProvider.notifier).unlock();
            await controller.setPin(pin);
          },
        ),
        if (device.hasPin) ...[
          ListTile(
            leading: const Icon(Icons.lock_open),
            title: const Text('App-Sperre entfernen'),
            onTap: () async {
              if (!await _confirmCurrentPin(context, ref)) return;
              await controller.removePin();
            },
          ),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('Sperren nach'),
            trailing: DropdownButton<int>(
              value: const [0, 60, 300, 900].contains(device.lockAfterSeconds) ? device.lockAfterSeconds : 60,
              items: const [
                DropdownMenuItem(value: 0, child: Text('sofort')),
                DropdownMenuItem(value: 60, child: Text('1 Minute')),
                DropdownMenuItem(value: 300, child: Text('5 Minuten')),
                DropdownMenuItem(value: 900, child: Text('15 Minuten')),
              ],
              onChanged: (v) => controller.setLockAfter(v ?? 60),
            ),
          ),
          if (Platform.isAndroid)
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Mit Fingerabdruck/Gesicht entsperren'),
              subtitle: const Text('PIN bleibt als Rückfall.'),
              value: device.biometrics,
              onChanged: (v) => controller.setBiometrics(v),
            ),
          ListTile(
            leading: const Icon(Icons.lock),
            title: const Text('Jetzt sperren'),
            onTap: () => ref.read(lockControllerProvider.notifier).lock(),
          ),
        ],
      ],
    );
  }
}

class _SyncSection extends ConsumerWidget {
  const _SyncSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceControllerProvider).value;
    final status = ref.watch(syncStatusProvider);
    if (device == null) return const SizedBox.shrink();
    final controller = ref.read(deviceControllerProvider.notifier);
    if (!isDesktop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('Mit Sync-Datei abgleichen'),
            subtitle: const Text('Datei „finanztool-sync.ftbackup“ wählen (z. B. aus OneDrive/Google Drive): '
                'erst zusammenführen, dann den gemeinsamen Stand wieder speichern.'),
            onTap: () => _mobileSync(context, ref),
          ),
          if (status != null)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(status)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.folder_shared_outlined),
          title: const Text('Sync-Ordner'),
          subtitle: Text(device.syncFolder ?? 'nicht eingerichtet – z. B. einen Ordner in OneDrive wählen'),
          onTap: () async {
            final picked = await FilePicker.pickDirectory();
            if (picked == null || !context.mounted) return;
            final folder = picked.scheme == 'file' ? picked.toFilePath() : picked.toString();
            final password = await const SettingsScreen()._askPassword(context, confirmTwice: device.syncPassword == null);
            if (password == null) return;
            await controller.setSync(folder: folder, password: password, autoSync: true);
          },
        ),
        if (device.syncConfigured) ...[
          SwitchListTile(
            secondary: const Icon(Icons.sync),
            title: const Text('Automatisch synchronisieren'),
            subtitle: const Text('Beim Start, beim Minimieren und beim Beenden.'),
            value: device.autoSync,
            onChanged: (v) => controller.setAutoSync(v),
          ),
          ListTile(
            leading: const Icon(Icons.sync_alt),
            title: const Text('Jetzt synchronisieren'),
            subtitle: Text(status ??
                (device.lastSyncMs == null
                    ? 'Noch nie synchronisiert'
                    : 'Zuletzt ${formatDate(DateTime.fromMillisecondsSinceEpoch(device.lastSyncMs!))}')),
            onTap: () => runFolderSync(ref),
          ),
          ListTile(
            leading: const Icon(Icons.link_off),
            title: const Text('Sync-Ordner entfernen'),
            onTap: () => controller.setSync(folder: null, password: null, autoSync: false),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Die Sync-Datei ist mit dem Backup-Passwort verschlüsselt. Das Passwort ist nur auf diesem '
              'Gerät gespeichert, damit der automatische Sync ohne Nachfrage läuft.',
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _mobileSync(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final status = ref.read(syncStatusProvider.notifier);
    final service = ref.read(backupServiceProvider);
    final file = await FilePicker.pickFile();
    if (!context.mounted) return;
    final password = await const SettingsScreen()._askPassword(context, confirmTwice: file == null);
    if (password == null) return;
    try {
      var info = 'Nur exportiert';
      if (file != null) {
        final result = await service.import(await file.readAsBytes(), password);
        info = '${result.inserted} neu, ${result.updated} aktualisiert';
      }
      final bytes = await service.export(password);
      final uri = await FilePicker.saveFile(fileName: FolderSync.fileName, bytes: bytes);
      status.set('Abgeglichen: $info${uri == null ? ' (nicht zurückgespeichert)' : ''}');
      messenger.showSnackBar(SnackBar(content: Text('Abgleich fertig: $info')));
    } on WrongPasswordException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Abgleich fehlgeschlagen: $e')));
    }
  }
}
