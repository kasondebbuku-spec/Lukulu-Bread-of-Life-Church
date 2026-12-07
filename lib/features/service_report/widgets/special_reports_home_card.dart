import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/service_report_providers.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../screens/special_reports_screen.dart';

/// On everyone's Home screen, once there is a special service report: the latest
/// one, one tap away. The people who see the full reports have those already.
class SpecialReportsHomeCard extends ConsumerWidget {
  const SpecialReportsHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(userRoleProvider).valueOrNull;
    if (access?.canViewServiceReports == true) return const SizedBox.shrink();
    final latest = ref.watch(sharedServiceReportsProvider).valueOrNull?.firstOrNull;
    if (latest == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        key: const Key('home-special-report'),
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.description_outlined, color: AppColors.primary),
          title: const Text('Special service report',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text([
            formatDateWithDay(latest.date),
            if (latest.occasion.isNotEmpty) latest.occasion,
          ].join('\n')),
          isThreeLine: latest.occasion.isNotEmpty,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const SpecialReportsScreen())),
        ),
      ),
    );
  }
}
