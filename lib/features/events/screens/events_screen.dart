import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../models/church_event.dart';
import '../../../repositories/repository_providers.dart';
import '../widgets/event_dialog.dart';
import 'event_detail_screen.dart';

class EventsScreen extends ConsumerStatefulWidget {
  const EventsScreen({super.key});

  @override
  ConsumerState<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends ConsumerState<EventsScreen> {
  /// Saving can take a moment with a picture; say so, and say if it fails.
  Future<void> _save(Future<void> Function() write, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await write();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content:
              Text('Could not save the event. Nothing was saved. Please try again.')));
    }
  }

  Future<void> _showAddDialog() async {
    final draft = await showEventDialog(context);
    if (draft == null || !mounted) return;
    await _save(
      () => ref.read(eventsRepositoryProvider).addWithPicture(
            ChurchEvent(
              id: '',
              title: draft.title,
              date: draft.date,
              location: draft.location,
              registerLink: draft.registerLink,
              createdByUid: ref.read(authStateChangesProvider).valueOrNull?.uid ?? '',
            ),
            picture: draft.picture,
          ),
      'Event added.',
    );
  }

  Future<void> _edit(ChurchEvent event) async {
    final draft = await showEventDialog(context, existing: event);
    if (draft == null || !mounted) return;
    await _save(
      () => ref.read(eventsRepositoryProvider).change(
            event.id,
            ChurchEvent(
              id: event.id,
              title: draft.title,
              date: draft.date,
              location: draft.location,
              registerLink: draft.registerLink,
            ),
            picture: draft.picture,
            removePicture: draft.removePicture,
          ),
      'Event changed.',
    );
  }

  void _open(ChurchEvent event) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => EventDetailScreen(event: event)));

  Future<void> _deleteEvent(String docId) async {
    if (!await confirmDelete(context, itemLabel: 'event')) return;
    await ref.read(eventsRepositoryProvider).delete(docId);
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(userRoleProvider).valueOrNull ?? UserAccess.member;
    final me = ref.watch(authStateChangesProvider).valueOrNull?.uid;
    // Any leader adds events; each can change their own, and the Admin,
    // Secretariat and Pastor can change any.
    final canAdd = access.canAddEvents;
    bool canEditEvent(ChurchEvent e) =>
        access.canEditEvent(addedByUid: e.createdByUid, myUid: me);
    final eventsAsync = ref.watch(eventsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Upcoming Events')),
      body: eventsAsync.when(
        data: (events) {
          if (events.isEmpty) {
            return const EmptyState(
              icon: Icons.event_busy_outlined,
              message: 'No events yet.\nUpcoming services and gatherings will appear here.',
            );
          }

          final today = DateTime.now();
          final startOfToday = DateTime(today.year, today.month, today.day);
          final upcoming = events.where((e) => !e.date.isBefore(startOfToday)).toList();
          final past = events.where((e) => e.date.isBefore(startOfToday)).toList()
            ..sort((a, b) => b.date.compareTo(a.date));

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (upcoming.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                  child: Text('No upcoming events scheduled.'),
                )
              else
                ...upcoming.map((e) => _EventCard(
                      event: e,
                      isPast: false,
                      canEdit: canEditEvent(e),
                      onOpen: () => _open(e),
                      onEdit: () => _edit(e),
                      onDelete: () => _deleteEvent(e.id),
                    )),
              if (past.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                  child: Text('Past Events',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: AppColors.textSecondary)),
                ),
                ...past.map((e) => _EventCard(
                      event: e,
                      isPast: true,
                      canEdit: canEditEvent(e),
                      onOpen: () => _open(e),
                      onEdit: () => _edit(e),
                      onDelete: () => _deleteEvent(e.id),
                    )),
              ],
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(child: Text('Error: $error')),
      ),
      floatingActionButton: canAdd
          ? FloatingActionButton(
              onPressed: _showAddDialog,
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}

const _monthAbbrev = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.isPast,
    required this.canEdit,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final ChurchEvent event;
  final bool isPast;
  final bool canEdit;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final accent = isPast ? AppColors.textSecondary : AppColors.primary;

    return Opacity(
      opacity: isPast ? 0.6 : 1,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('event-${event.id}'),
          onTap: onOpen,
          child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: accent.withValues(alpha: 0.3)),
                ),
                child: Column(
                  children: [
                    Text(_monthAbbrev[event.date.month - 1],
                        style: TextStyle(
                            color: accent, fontWeight: FontWeight.bold, fontSize: 11)),
                    Text('${event.date.day}',
                        style: TextStyle(
                            color: accent, fontWeight: FontWeight.bold, fontSize: 20)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(formatDate(event.date),
                        style: Theme.of(context).textTheme.bodySmall),
                    if (event.hasPicture || event.registerLink.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(spacing: 10, children: [
                        if (event.hasPicture)
                          const _Tag(Icons.image_outlined, 'Picture'),
                        if (event.registerLink.isNotEmpty)
                          const _Tag(Icons.how_to_reg_outlined, 'Register'),
                      ]),
                    ],
                    if (event.location.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.place_outlined,
                              size: 13, color: AppColors.textSecondary),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(event.location,
                                style: Theme.of(context).textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (canEdit) ...[
                IconButton(
                  key: Key('edit-event-${event.id}'),
                  tooltip: 'Change',
                  icon: const Icon(Icons.edit_outlined,
                      color: AppColors.primary, size: 20),
                  onPressed: onEdit,
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete, color: AppColors.primaryLight, size: 20),
                  onPressed: onDelete,
                ),
              ],
            ],
          ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.goldInk),
          const SizedBox(width: 3),
          Text(label,
              style: const TextStyle(fontSize: 12, color: AppColors.goldInk)),
        ],
      );
}
