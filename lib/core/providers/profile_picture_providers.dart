import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../repositories/profile_picture_repository.dart';
import '../utils/picture_pick.dart';
import 'firebase_providers.dart';

final profilePictureRepositoryProvider = Provider<ProfilePictureRepository>(
  (ref) => ProfilePictureRepository(ref.watch(firestoreProvider)),
);

typedef ProfilePicturePicker = Future<Uint8List?> Function();

/// Indirection so screens can be tested without a browser. Cuts the middle of
/// the chosen picture as a square and shrinks it.
final profilePicturePickerProvider = Provider<ProfilePicturePicker>(
  (ref) => () => pickPictureAsJpeg(
        maxBytes: ProfilePictureRepository.maxBytes,
        maxSide: ProfilePictureRepository.maxSide,
        square: true,
      ),
);

/// One person's photo, read once and kept for the session (a change invalidates
/// it). Null when there is none, or when this account may not see it. It is
/// tied to who is signed in, so one person's photo is never kept for the next.
final profilePictureProvider =
    FutureProvider.family<Uint8List?, String>((ref, uid) async {
  ref.watch(authStateChangesProvider).valueOrNull?.uid;
  try {
    return await ref.watch(profilePictureRepositoryProvider).get(uid);
  } catch (_) {
    return null;
  }
});
