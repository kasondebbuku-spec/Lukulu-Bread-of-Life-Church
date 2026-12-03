import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/sunday_income_form.dart';
import '../../repositories/repository_providers.dart';
import 'current_user_provider.dart';

/// The forms where the signed-in person is linked to [role]'s line.
final linkedFormsProvider = StreamProvider.autoDispose
    .family<List<SundayIncomeForm>, SignOffRole>((ref, role) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null || uid.isEmpty) return Stream.value(const []);
  return ref.watch(incomeFormRepositoryProvider).watchLinkedTo(uid, role);
});

List<SundayIncomeForm> _allLinked(Ref ref) {
  final byId = <String, SundayIncomeForm>{};
  for (final role in SignOffRole.values) {
    for (final f in ref.watch(linkedFormsProvider(role)).valueOrNull ??
        const <SundayIncomeForm>[]) {
      byId[f.id] = f;
    }
  }
  return byId.values.toList();
}

/// Sunday Income Forms waiting for the signed-in person's signature, the
/// latest service first.
final formsToSignProvider = Provider.autoDispose<List<SundayIncomeForm>>((ref) {
  final uid = ref.watch(currentUserIdProvider) ?? '';
  return _allLinked(ref)
      .where((f) => f.canEdit && f.waitingOn(uid).isNotEmpty)
      .toList()
    ..sort((a, b) => b.date.compareTo(a.date));
});

/// The saved copy of a form the signed-in person is linked to, as it is now.
final linkedFormProvider = Provider.autoDispose
    .family<SundayIncomeForm?, String>(
        (ref, id) => _allLinked(ref).where((f) => f.id == id).firstOrNull);
