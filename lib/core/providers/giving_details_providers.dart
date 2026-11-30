import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/giving_details.dart';
import '../../repositories/giving_details_repository.dart';
import 'firebase_providers.dart';

final givingDetailsRepositoryProvider = Provider<GivingDetailsRepository>(
  (ref) => GivingDetailsRepository(ref.watch(firestoreProvider)),
);

/// Where to send money (null until the Admin has added it). Watched live, so a
/// correction reaches an open screen at once.
final givingDetailsProvider = StreamProvider.autoDispose<GivingDetails?>(
  (ref) => ref.watch(givingDetailsRepositoryProvider).watch(),
);
