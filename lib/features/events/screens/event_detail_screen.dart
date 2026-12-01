import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/admin_contact_providers.dart';
import '../../../core/providers/event_picture_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../models/church_event.dart';

/// One event in full: its picture, when and where, and the button to register.
class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({super.key, required this.event});

  final ChurchEvent event;

  Future<void> _register(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri.tryParse(event.registerLink);
    var opened = false;
    if (uri != null) {
      try {
        opened = await ref.read(externalLinkProvider)(uri);
      } catch (_) {}
    }
    if (!opened) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not open the link. Please try again.')));
    }
  }

  void _showFull(BuildContext context, ImageProvider image) =>
      showDialog<void>(
        context: context,
        builder: (context) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Center(child: Image(image: image)),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filled(
                  key: const Key('close-event-picture'),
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
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final picture =
        event.hasPicture ? ref.watch(eventPictureProvider(event.id)) : null;
    final host = Uri.tryParse(event.registerLink)?.host ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Event')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (picture != null)
                    picture.when(
                      loading: () => const SizedBox(
                          height: 200,
                          child: Center(child: CircularProgressIndicator())),
                      error: (_, __) => const SizedBox.shrink(),
                      data: (bytes) {
                        if (bytes == null) return const SizedBox.shrink();
                        final image = MemoryImage(bytes);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: InkWell(
                            key: const Key('event-picture'),
                            onTap: () => _showFull(context, image),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image(image: image, fit: BoxFit.contain),
                            ),
                          ),
                        );
                      },
                    ),
                  Text(event.title,
                      style: theme.textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(children: [
                    const Icon(Icons.event_outlined,
                        size: 18, color: AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Text(formatDate(event.date)),
                  ]),
                  if (event.location.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(children: [
                      const Icon(Icons.place_outlined,
                          size: 18, color: AppColors.textSecondary),
                      const SizedBox(width: 6),
                      Expanded(child: Text(event.location)),
                    ]),
                  ],
                  if (event.registerLink.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      key: const Key('event-register'),
                      icon: const Icon(Icons.how_to_reg_outlined),
                      label: const Text('Register to attend'),
                      onPressed: () => _register(context, ref),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Opens $host in your browser. Check it is the page you expect before you enter any details.',
                      key: const Key('event-link-host'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
