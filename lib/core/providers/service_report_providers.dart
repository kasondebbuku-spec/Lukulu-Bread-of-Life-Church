import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/service_report.dart';
import '../../repositories/service_report_repository.dart';
import 'firebase_providers.dart';
import 'user_role_provider.dart';

final serviceReportRepositoryProvider = Provider<ServiceReportRepository>(
  (ref) => ServiceReportRepository(ref.watch(firestoreProvider)),
);

/// The Sunday Service Reports, newest first (empty for anyone who may not see
/// them).
final serviceReportsProvider =
    StreamProvider.autoDispose<List<ServiceReport>>((ref) {
  final access = ref.watch(userRoleProvider).asData?.value;
  if (access?.canViewServiceReports != true) return Stream.value(const []);
  return ref.watch(serviceReportRepositoryProvider).watchAll();
});

/// The special services' reports that everyone signed in may read (without the
/// collections, special offering, notifications list or signatures).
final sharedServiceReportsProvider =
    StreamProvider.autoDispose<List<ServiceReport>>((ref) {
  final user = ref.watch(authStateChangesProvider).valueOrNull;
  if (user == null) return Stream.value(const []);
  return ref.watch(serviceReportRepositoryProvider).watchShared();
});

/// Shares special services' reports that were saved before sharing existed. It
/// runs for the people who write reports, when they open their reports, and is
/// harmless to repeat.
final sharedReportsSyncProvider = FutureProvider.autoDispose<int>((ref) async {
  final access = ref.watch(userRoleProvider).valueOrNull;
  if (access?.canWriteServiceReports != true) return 0;
  try {
    final reports = await ref.watch(serviceReportsProvider.future);
    return await ref
        .read(serviceReportRepositoryProvider)
        .publishMissingShared(reports);
  } catch (_) {
    return 0;
  }
});
