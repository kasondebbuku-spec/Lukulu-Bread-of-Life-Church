import 'dart:typed_data';

/// Lets the person choose a picture and returns it as a small JPEG (null if they
/// cancel). Only the web app can do this; other platforms throw so the caller
/// can say so instead of silently failing.
Future<Uint8List?> pickPictureAsJpeg(
    {int maxBytes = 450 * 1000, int maxSide = 1280, bool square = false}) {
  throw UnsupportedError('Choosing a picture is only available in the web app.');
}
