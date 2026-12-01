import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/monthly_theme.dart';
import '../../repositories/monthly_theme_repository.dart';
import 'firebase_providers.dart';

final monthlyThemeRepositoryProvider = Provider<MonthlyThemeRepository>(
  (ref) => MonthlyThemeRepository(ref.watch(firestoreProvider)),
);

/// The saved theme, whichever month it is for (null before the first one).
final monthlyThemeProvider = StreamProvider.autoDispose<MonthlyTheme?>(
  (ref) => ref.watch(monthlyThemeRepositoryProvider).watch(),
);
