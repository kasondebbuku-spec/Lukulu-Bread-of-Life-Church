import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/profile_service.dart';
import 'firebase_providers.dart';
import 'user_profile_provider.dart';
import 'user_role_provider.dart';

final profileServiceProvider = Provider<ProfileService>((ref) => ProfileService(
      ref.watch(firestoreProvider),
      ref.watch(firebaseAuthProvider),
    ));

/// True for a leader (any church role or ministry position) who has not given a
/// phone number yet, so Home can ask for it.
final leaderNeedsPhoneProvider = Provider<bool>((ref) {
  final data = ref.watch(userProfileProvider).valueOrNull;
  final access = ref.watch(userRoleProvider).valueOrNull;
  if (data == null || access?.isLeaderAccount != true) return false;
  final phone = data['phone'];
  return phone is! String || phone.isEmpty;
});
