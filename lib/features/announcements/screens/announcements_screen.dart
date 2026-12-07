import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/display_name_provider.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/tag_chip.dart';
import '../../../models/announcement.dart';
import '../../../repositories/repository_providers.dart';

/// Longest announcement body accepted by the writing box.
const announcementMaxLength = 2000;

class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  ConsumerState<AnnouncementsScreen> createState() => _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  String _selectedAudience = 'all';

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _addAnnouncement() async {
    if (!_formKey.currentState!.validate()) return;

    final announcement = Announcement(
      id: '',
      title: _titleController.text.trim(),
      content: _contentController.text.trim(),
      createdBy: ref.read(displayNameProvider),
      targetAudience: _selectedAudience,
    );
    await ref.read(announcementsRepositoryProvider).add(announcement);

    if (!mounted) return;
    _titleController.clear();
    _contentController.clear();
    _selectedAudience = 'all';
    Navigator.pop(context);
  }

  void _showAddDialog() {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('New Announcement'),
            scrollable: true,
            content: SizedBox(
              // Uses the full width the dialog allows instead of a narrow strip.
              width: double.maxFinite,
              child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: _titleController,
                    decoration: const InputDecoration(labelText: 'Title'),
                    validator: (val) =>
                        (val == null || val.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _contentController,
                    decoration: const InputDecoration(
                      labelText: 'Content',
                      hintText: 'Write the announcement here...',
                      alignLabelWithHint: true,
                    ),
                    minLines: 7,
                    maxLines: 14,
                    maxLength: announcementMaxLength,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    validator: (val) =>
                        (val == null || val.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedAudience,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Audience',
                      helperText:
                          'Leaders: admin, secretariat, pastor, elders, deacons and deaconesses',
                      helperMaxLines: 2,
                    ),
                    items: const [
                      DropdownMenuItem(
                          value: 'all', child: Text('Everyone (all members)')),
                      DropdownMenuItem(
                          value: 'leaders',
                          child:
                              Text('Leaders only')),
                    ],
                    onChanged: (value) {
                      setDialogState(() {
                        _selectedAudience = value!;
                      });
                    },
                  ),
                ],
              ),
            ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel')),
              ElevatedButton(
                  onPressed: _addAnnouncement, child: const Text('Post')),
            ],
          );
        },
      ),
    );
  }

  /// Opens the announcement's words for correcting, then saves them in place.
  Future<void> _editAnnouncement(Announcement announcement) async {
    final draft = await showDialog<_AnnouncementDraft>(
      context: context,
      builder: (context) => _EditAnnouncementDialog(announcement: announcement),
    );
    if (draft == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(announcementsRepositoryProvider).change(
            announcement.id,
            title: draft.title,
            content: draft.content,
            targetAudience: draft.audience,
          );
      messenger.showSnackBar(const SnackBar(content: Text('Announcement updated.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not save the change. Nothing was changed. Please try again.')));
    }
  }

  Future<void> _deleteAnnouncement(String docId) async {
    if (!await confirmDelete(context, itemLabel: 'announcement')) return;
    await ref.read(announcementsRepositoryProvider).delete(docId);
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = ref.watch(userRoleProvider).maybeWhen(
          data: (role) => role.canPostAnnouncements,
          orElse: () => false,
        );
    final announcementsAsync = ref.watch(announcementsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Announcements')),
      body: announcementsAsync.when(
        data: (announcements) {
          if (announcements.isEmpty) {
            return const EmptyState(
              icon: Icons.campaign_outlined,
              message: 'No announcements yet.\nBranch-wide updates will appear here.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: announcements.length,
            itemBuilder: (context, index) {
              final announcement = announcements[index];
              return _AnnouncementCard(
                announcement: announcement,
                canWrite: canWrite,
                onEdit: () => _editAnnouncement(announcement),
                onDelete: () => _deleteAnnouncement(announcement.id),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(child: Text('Error: $error')),
      ),
      floatingActionButton: canWrite
          ? FloatingActionButton(
              onPressed: _showAddDialog,
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  const _AnnouncementCard({
    required this.announcement,
    required this.canWrite,
    required this.onEdit,
    required this.onDelete,
  });

  final Announcement announcement;
  final bool canWrite;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isLeadersOnly = announcement.targetAudience == 'leaders';
    final accent = isLeadersOnly ? AppColors.secondaryDark : AppColors.primary;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accent, width: 4)),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.campaign, color: accent, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    announcement.title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (canWrite) ...[
                  IconButton(
                    key: Key('edit-announcement-${announcement.id}'),
                    tooltip: 'Edit',
                    icon: const Icon(Icons.edit_outlined,
                        color: AppColors.primaryLight, size: 20),
                    onPressed: onEdit,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete, color: AppColors.primaryLight, size: 20),
                    onPressed: onDelete,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            // Wraps fully, keeps the writer's line breaks, and can be selected/copied.
            SelectableText(announcement.content,
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TagChip(
                  label: isLeadersOnly ? 'Leaders only' : 'Everyone',
                  color: accent,
                  icon: isLeadersOnly ? Icons.shield_outlined : Icons.public,
                ),
                Text(
                  'Posted by ${announcement.createdBy}'
                  '${announcement.createdAt != null ? ' • ${formatDate(announcement.createdAt!)}' : ''}'
                  '${announcement.editedAt != null ? ' • edited ${formatDate(announcement.editedAt!)}' : ''}',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What was typed when correcting an announcement.
class _AnnouncementDraft {
  const _AnnouncementDraft(this.title, this.content, this.audience);
  final String title;
  final String content;
  final String audience;
}

/// The box for correcting an announcement: its title, words and audience, filled
/// with what is there now.
class _EditAnnouncementDialog extends StatefulWidget {
  const _EditAnnouncementDialog({required this.announcement});

  final Announcement announcement;

  @override
  State<_EditAnnouncementDialog> createState() => _EditAnnouncementDialogState();
}

class _EditAnnouncementDialogState extends State<_EditAnnouncementDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.announcement.title);
  late final _content = TextEditingController(text: widget.announcement.content);
  late String _audience =
      widget.announcement.targetAudience == 'leaders' ? 'leaders' : 'all';

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context,
        _AnnouncementDraft(_title.text.trim(), _content.text.trim(), _audience));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Announcement'),
      scrollable: true,
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('edit-announcement-title'),
                controller: _title,
                decoration: const InputDecoration(labelText: 'Title'),
                validator: (val) =>
                    (val == null || val.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit-announcement-content'),
                controller: _content,
                decoration: const InputDecoration(
                    labelText: 'Content', alignLabelWithHint: true),
                minLines: 7,
                maxLines: 14,
                maxLength: announcementMaxLength,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                validator: (val) =>
                    (val == null || val.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _audience,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Audience',
                  helperText:
                      'Changing the words does not send another phone alert.',
                  helperMaxLines: 2,
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'all', child: Text('Everyone (all members)')),
                  DropdownMenuItem(value: 'leaders', child: Text('Leaders only')),
                ],
                onChanged: (value) => setState(() => _audience = value!),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
            key: const Key('save-announcement-edit'),
            onPressed: _save,
            child: const Text('Save')),
      ],
    );
  }
}
