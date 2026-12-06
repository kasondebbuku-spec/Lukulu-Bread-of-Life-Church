import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Opens the browser's picture chooser and returns the picture as a JPEG that is
/// no bigger than [maxBytes], or null if the person cancels. The picture is read
/// and shrunk here in the browser; nothing is sent until the event is saved.
///
/// It is drawn on a white page first, because a JPEG has no see-through parts,
/// and made smaller (then a little less sharp) until it fits. [maxSide] is the
/// longest side it may keep. With [square], the middle of the picture is cut out
/// as a square first, which is what a profile photo wants.
Future<Uint8List?> pickPictureAsJpeg(
    {int maxBytes = 450 * 1000, int maxSide = 1280, bool square = false}) {
  final completer = Completer<Uint8List?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*';

  void finish(Uint8List? bytes, [Object? error]) {
    if (!completer.isCompleted) {
      error == null ? completer.complete(bytes) : completer.completeError(error);
    }
    input.remove();
  }

  void shrink(web.HTMLImageElement image) {
    final width = image.naturalWidth, height = image.naturalHeight;
    if (width == 0 || height == 0) {
      finish(null, StateError('That picture could not be read.'));
      return;
    }
    // What is kept of the picture: all of it, or its middle as a square.
    final keepW = square ? math.min(width, height) : width;
    final keepH = square ? math.min(width, height) : height;
    final fromX = (width - keepW) / 2, fromY = (height - keepH) / 2;
    var side = maxSide;
    for (var attempt = 0; attempt < 6; attempt++) {
      final scale = math.min(1.0, side / math.max(keepW, keepH));
      final w = (keepW * scale).round(), h = (keepH * scale).round();
      final canvas = web.HTMLCanvasElement()
        ..width = w
        ..height = h;
      final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      context.fillStyle = 'white'.toJS;
      context.fillRect(0, 0, w, h);
      context.drawImage(image, fromX, fromY, keepW.toDouble(), keepH.toDouble(), 0, 0,
          w.toDouble(), h.toDouble());
      for (final quality in const [0.85, 0.72, 0.6]) {
        final url = canvas.toDataURL('image/jpeg', quality.toJS);
        final bytes = base64Decode(url.substring(url.indexOf(',') + 1));
        if (bytes.length <= maxBytes) {
          finish(bytes);
          return;
        }
      }
      side = (side * 0.75).round();
    }
    finish(null, StateError('That picture is too large to use.'));
  }

  input.addEventListener(
      'change',
      ((web.Event _) {
        final file = input.files?.item(0);
        if (file == null) {
          finish(null);
          return;
        }
        final url = web.URL.createObjectURL(file);
        final image = web.HTMLImageElement();
        image.addEventListener(
            'load',
            ((web.Event _) {
              try {
                shrink(image);
              } catch (e) {
                finish(null, e);
              } finally {
                web.URL.revokeObjectURL(url);
              }
            }).toJS);
        image.addEventListener(
            'error',
            ((web.Event _) {
              web.URL.revokeObjectURL(url);
              finish(null, StateError('That file is not a picture.'));
            }).toJS);
        image.src = url;
      }).toJS);
  input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);

  web.document.body?.append(input);
  input.click();
  return completer.future;
}
