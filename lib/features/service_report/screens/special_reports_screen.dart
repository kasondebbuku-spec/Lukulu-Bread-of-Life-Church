import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/service_report_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/empty_state.dart';
import 'service_report_detail_screen.dart';

/// The reports of special services, for every member and leader. It shows the
/// programme, message, testimonies, attendance, visitors and next week's
/// leaders; the collections and other money details are not here.
class SpecialReportsScreen extends ConsumerWidget {
  const SpecialReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(sharedServiceReportsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Special Service Reports')),
      body: reports.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) =>
            const Center(child: Text('The reports could not be loaded.')),
        data: (all) => all.isEmpty
            ? const EmptyState(
                icon: Icons.description_outlined,
                message: 'No special service reports yet.\nThey appear here after the service.')
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: all.length,
                itemBuilder: (context, i) {
                  final r = all[i];
                  final details = [
                    if (r.occasion.isNotEmpty) r.occasion,
                    if (r.preacher.isNotEmpty) 'Preacher: ${r.preacher}',
                    if (r.attendanceTotal > 0) 'Attendance: ${r.attendanceTotal}',
                  ];
                  return Card(
                    child: ListTile(
                      key: Key('special-report-${r.id}'),
                      leading: const Icon(Icons.description_outlined,
                          color: AppColors.primary),
                      title: Text(formatDateWithDay(r.date)),
                      subtitle: details.isEmpty ? null : Text(details.join('\n')),
                      isThreeLine: details.length > 1,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => ServiceReportDetailScreen(
                                  report: r, sharedView: true))),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
