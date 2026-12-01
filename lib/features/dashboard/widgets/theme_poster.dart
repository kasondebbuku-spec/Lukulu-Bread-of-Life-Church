import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../models/monthly_theme.dart';

/// The church's poster for the month, across the whole width of the screen.
///
/// The poster itself is shown whole and unchanged. On a screen wider than the
/// poster (a computer, or a tablet turned sideways) the poster would otherwise
/// have to be enormous or leave empty bars at the sides, so the sides carry a soft
/// blur of the poster's own colours instead. Tapping it fills the screen, where
/// it can be pinched to read the small print.
class ThemePoster extends StatelessWidget {
  const ThemePoster({
    super.key,
    required this.theme,
    this.maxHeight = 560,
    this.fallback,
  });

  final MonthlyTheme theme;

  /// The tallest it may be, however wide the screen.
  final double maxHeight;

  /// Shown instead if the picture cannot be loaded.
  final WidgetBuilder? fallback;

  /// The poster's own width and height.
  static const shape = 720 / 894;

  String get _spoken => [
        'Theme for ${theme.monthLabel}: ${theme.theme}',
        if (theme.message.isNotEmpty) theme.message,
        if (theme.scripture.isNotEmpty) theme.scripture,
      ].join('. ');

  Widget _image({BoxFit fit = BoxFit.contain}) => Image.asset(
        theme.posterAsset,
        fit: fit,
        errorBuilder: (context, _, __) =>
            fallback?.call(context) ?? const SizedBox.shrink(),
      );

  void _open(BuildContext context) => showDialog<void>(
        context: context,
        builder: (context) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Center(child: _image()),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filled(
                  key: const Key('close-poster'),
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _spoken,
      button: true,
      image: true,
      child: LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth.isFinite
            ? box.maxWidth
            : MediaQuery.sizeOf(context).width;
        final wholeWidth = width / shape;
        final height = wholeWidth <= maxHeight ? wholeWidth : maxHeight;
        return InkWell(
          key: const Key('theme-poster'),
          onTap: () => _open(context),
          child: SizedBox(
            width: width,
            height: height,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Only needed when the poster does not reach the sides.
                  if (wholeWidth > maxHeight) ...[
                    ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                          sigmaX: 28, sigmaY: 28, tileMode: TileMode.mirror),
                      child: _image(fit: BoxFit.cover),
                    ),
                    const ColoredBox(color: Color(0x59000000)),
                  ],
                  Center(
                    child: AspectRatio(
                      aspectRatio: shape,
                      child: _image(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// The poster filling a whole page from behind, for a form that sits in front of
/// it. The poster is whole and unchanged: at the top on a tall phone screen, in
/// the middle on a wide one, with a soft blur of its own colours filling the rest.
class ThemeBackdrop extends StatelessWidget {
  const ThemeBackdrop({super.key, required this.theme});

  final MonthlyTheme theme;

  @override
  Widget build(BuildContext context) {
    Widget image(BoxFit fit) => Image.asset(theme.posterAsset,
        fit: fit, errorBuilder: (_, __, ___) => const SizedBox.shrink());
    return Semantics(
      label: 'Theme for ${theme.monthLabel}: ${theme.theme}. ${theme.scripture}',
      image: true,
      child: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth > box.maxHeight;
        return Stack(
          key: const Key('login-poster'),
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                  sigmaX: 28, sigmaY: 28, tileMode: TileMode.mirror),
              child: image(BoxFit.cover),
            ),
            const ColoredBox(color: Color(0x59000000)),
            Align(
              alignment: wide ? Alignment.center : Alignment.topCenter,
              child: AspectRatio(
                  aspectRatio: ThemePoster.shape, child: image(BoxFit.contain)),
            ),
          ],
        );
      }),
    );
  }
}
