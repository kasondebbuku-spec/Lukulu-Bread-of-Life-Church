import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../repositories/repository_providers.dart';
import '../utils/picture_pick.dart';

typedef PicturePicker = Future<Uint8List?> Function();

/// Indirection so screens can be tested without a browser.
final eventPicturePickerProvider =
    Provider<PicturePicker>((ref) => () => pickPictureAsJpeg());

/// One event's picture, loaded only when someone opens that event.
final eventPictureProvider =
    FutureProvider.autoDispose.family<Uint8List?, String>(
        (ref, id) => ref.watch(eventsRepositoryProvider).picture(id));
