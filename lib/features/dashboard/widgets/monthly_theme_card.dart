import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/monthly_theme_providers.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/monthly_theme.dart';
import '../../../repositories/repository_providers.dart';
import 'monthly_theme_dialog.dart';
import 'theme_poster.dart';

/// This month's theme at the top of Home.
///
/// The church's poster runs the full width of the screen. A theme typed into the
/// app, or the ask to type one, sits within the page's margins. Those who may set
/// it are asked to when the month has none; everyone else sees nothing until
/// then. A theme that came with the app shows even before the database has
/// answered.
class MonthlyThemeCard extends ConsumerWidget {
  const MonthlyThemeCard({super.key});

  /// Keeps text cards in line with the rest of Home.
  static Widget _within(Widget child) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        child: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200), child: child),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(monthlyThemeProvider);
    final answered = saved.hasValue && !saved.hasError;
    final now = ref.watch(dashboardClockProvider).valueOrNull ?? DateTime.now();
    final canSet =
        ref.watch(userRoleProvider).valueOrNull?.canSetMonthlyTheme ?? false;
    final current =
        MonthlyTheme.shownOn(now, answered ? saved.value : null);

    if (current == null) {
      // Only once the database has said there is none.
      if (!canSet || !answered) return const SizedBox.shrink();
      return _within(Card(
        child: ListTile(
          key: const Key('add-theme'),
          leading: const Icon(Icons.auto_awesome_outlined,
              color: AppColors.secondaryDark),
          title: Text('Add the theme for ${MonthlyTheme.monthName(now.month)}'),
          subtitle: const Text('Everyone will see it here on Home'),
          trailing: const Icon(Icons.add),
          onTap: () => showMonthlyThemeDialog(context, month: now),
        ),
      ));
    }

    // The church's own poster is shown whole, with nothing drawn over it.
    if (current.posterAsset.isNotEmpty) {
      final screen = MediaQuery.sizeOf(context).height;
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: ThemePoster(
          theme: current,
          maxHeight: screen * 0.7 < 560 ? screen * 0.7 : 560,
          fallback: (context) => _words(context, current, now, false),
        ),
      );
    }

    return _within(_words(context, current, now, canSet));
  }

  /// The theme set out in the app's own lettering.
  static Widget _words(BuildContext context, MonthlyTheme current, DateTime now,
      bool canSet) {
    const light = Colors.white;
    return Container(
      key: const Key('monthly-theme'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 20),
      decoration: BoxDecoration(
        color: AppColors.primaryDark,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.secondary, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'THEME FOR ${current.monthLabel.toUpperCase()}',
                  style: const TextStyle(
                      color: AppColors.secondary,
                      fontSize: 12,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w700),
                ),
              ),
              if (canSet)
                IconButton(
                  key: const Key('edit-theme'),
                  tooltip: 'Change the theme',
                  icon: const Icon(Icons.edit_outlined, color: light),
                  onPressed: () => showMonthlyThemeDialog(context,
                      month: now, existing: current),
                )
              else
                const SizedBox(height: 40),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current.theme,
                  style: const TextStyle(
                      color: light,
                      fontSize: 24,
                      height: 1.25,
                      fontWeight: FontWeight.bold),
                ),
                if (current.message.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(current.message,
                      style: const TextStyle(color: light, height: 1.4)),
                ],
                if (current.scripture.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(current.scripture,
                      style: const TextStyle(
                          color: AppColors.secondary,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
