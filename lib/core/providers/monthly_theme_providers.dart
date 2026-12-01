import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/monthly_theme.dart';
import '../../repositories/monthly_theme_repository.dart';
import 'firebase_providers.dart';

/// Today's date, as a function so that tests can set it.
final themeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The poster to show before anyone has signed in: only one that came with the
/// app, for the current month (typed-in themes are for signed-in people).
final loginPosterProvider = Provider<MonthlyTheme?>((ref) {
  final theme = MonthlyTheme.shownOn(ref.watch(themeClockProvider)(), null);
  return theme != null && theme.posterAsset.isNotEmpty ? theme : null;
});

final monthlyThemeRepositoryProvider = Provider<MonthlyThemeRepository>(
  (ref) => MonthlyThemeRepository(ref.watch(firestoreProvider)),
);

/// The saved theme, whichever month it is for (null before the first one).
final monthlyThemeProvider = StreamProvider.autoDispose<MonthlyTheme?>(
  (ref) => ref.watch(monthlyThemeRepositoryProvider).watch(),
);
