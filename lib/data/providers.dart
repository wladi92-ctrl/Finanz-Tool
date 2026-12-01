import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/budget/domain/models.dart';
import 'backup/backup_service.dart';
import 'db/connection.dart';
import 'db/database.dart';
import 'repositories/budget_repository.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openAppConnection());
  ref.onDispose(db.close);
  return db;
});

final budgetRepositoryProvider =
    Provider<BudgetRepository>((ref) => BudgetRepository(ref.watch(databaseProvider)));

final backupServiceProvider =
    Provider<BackupService>((ref) => BackupService(ref.watch(databaseProvider)));

/// Aktueller Planungsstand, aktualisiert sich bei jeder DB-Änderung.
final budgetDataProvider =
    StreamProvider<BudgetData>((ref) => ref.watch(budgetRepositoryProvider).watch());

/// „Heute“ – in Tests überschreibbar.
final todayProvider = Provider<DateTime>((ref) => DateTime.now());
