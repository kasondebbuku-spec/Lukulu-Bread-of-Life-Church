import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/current_user_provider.dart';
import '../../../core/providers/display_name_provider.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/tag_chip.dart';
import '../../../models/prayer_request.dart';
import '../../../repositories/repository_providers.dart';

/// Longest prayer point accepted (also enforced by the server rules).
const prayerRequestMaxLength = 1000;

class PrayerScreen extends ConsumerStatefulWidget {
  const PrayerScreen({super.key});

  @override
  ConsumerState<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends ConsumerState<PrayerScreen> {
  void _say(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _addPrayerRequest() async {
    final result = await showDialog<_PrayerDraft>(
      context: context,
      builder: (context) => const _PrayerDialog(
        title: 'Prayer Request',
        submitLabel: 'Submit',
      ),
    );
    if (result == null || !mounted) return;

    try {
      await ref.read(prayerRepositoryProvider).add(PrayerRequest(
            id: '',
            userId: ref.read(currentUserIdProvider) ?? '',
            userName: ref.read(displayNameProvider),
            request: result.text,
            status: 'pending',
            audience: result.audience,
            mayShare: result.mayShare,
          ));
      if (mounted) _say('Prayer request posted.');
    } catch (_) {
      if (mounted) _say('Could not post your prayer request. Please try again.');
    }
  }

  Future<void> _editPrayerRequest(PrayerRequest request) async {
    final result = await showDialog<_PrayerDraft>(
      context: context,
      builder: (context) => _PrayerDialog(
        title: 'Edit Prayer Request',
        submitLabel: 'Save',
        initialText: request.request,
        initialAudience: request.audience,
        initialMayShare: request.mayShare,
      ),
    );
    if (result == null || !mounted) return;
    if (result.text == request.request &&
        result.audience == request.audience &&
        result.mayShare == request.mayShare) {
      return;
    }

    try {
      await ref.read(prayerRepositoryProvider).updateDetails(request.id,
          text: result.text,
          // While the choice is off, an edit changes the wording only.
          audience: prayerSharingChoiceEnabled ? result.audience : null,
          mayShare:
              result.mayShare == request.mayShare ? null : result.mayShare);
      if (mounted) _say('Prayer request updated.');
    } catch (_) {
      if (mounted) _say('Could not save your changes. Please try again.');
    }
  }

  Future<void> _deletePrayerRequest(PrayerRequest request) async {
    if (!await confirmDelete(context, itemLabel: 'prayer request')) return;
    try {
      await ref.read(prayerRepositoryProvider).delete(request.id);
      if (mounted) _say('Prayer request deleted.');
    } catch (_) {
      if (mounted) _say('Could not delete the prayer request. Please try again.');
    }
  }

  /// The Pastor choosing who else may pray for a request, or stopping.
  Future<void> _share(PrayerRequest request, PrayerShare? share) async {
    if (share != null) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Share with ${share.label}?'),
          content: Text(
              "${request.userName}'s name and this request will be visible to "
              '${share.who}, so they can pray.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                key: const Key('confirm-share'),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Share')),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    try {
      await ref.read(prayerRepositoryProvider).share(request.id, share);
      if (mounted) {
        _say(share == null
            ? 'Sharing stopped. Only you and its author can read it.'
            : 'Shared with ${share.label}.');
      }
    } catch (_) {
      if (mounted) _say('Could not change who it is shared with. Please try again.');
    }
  }

  Future<void> _toggleStatus(PrayerRequest request) async {
    try {
      await ref
          .read(prayerRepositoryProvider)
          .updateStatus(request.id, request.isAnswered ? 'pending' : 'answered');
    } catch (_) {
      if (mounted) _say('Could not update the prayer request. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(userRoleProvider).maybeWhen(
          data: (role) => role,
          orElse: () => UserAccess.member,
        );
    // Who may mark or delete other people's requests: only those whose role reads
    // them (the Pastor). Someone a request was merely shared with can only read.
    final canModerate = access.readablePrayerAudiences.isNotEmpty;
    final currentUserId = ref.watch(currentUserIdProvider);
    final requestsAsync = ref.watch(prayerRequestsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Prayer Requests')),
      body: requestsAsync.when(
        data: (requests) {
          if (requests.isEmpty) {
            return EmptyState(
              icon: Icons.volunteer_activism_outlined,
              message: canModerate
                  ? 'No prayer requests yet.'
                  : access.readablePrayerShares.isNotEmpty
                      ? 'Nothing has been shared with you yet.\nTap + to add your own.'
                      : 'You have not submitted any prayer requests.\nTap + to share one.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: requests.length,
            itemBuilder: (context, index) {
              final request = requests[index];
              final isOwner = currentUserId != null && request.userId == currentUserId;
              final moderates =
                  access.readablePrayerAudiences.contains(request.audience);
              return _PrayerCard(
                request: request,
                // Anyone reading someone else's request is told whose it is.
                showRequester: moderates || !isOwner,
                isOwner: isOwner,
                canModerate: moderates,
                canShare: access.canSharePrayers,
                onShare: (share) => _share(request, share),
                onEdit: () => _editPrayerRequest(request),
                onToggleStatus: () => _toggleStatus(request),
                onDelete: () => _deletePrayerRequest(request),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(child: Text('Error: $error')),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'New prayer request',
        onPressed: _addPrayerRequest,
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Roomy writing box for a prayer point. Owns its own controller so it is
/// disposed only after the dialog has finished closing.
class _PrayerDialog extends StatefulWidget {
  const _PrayerDialog({
    required this.title,
    required this.submitLabel,
    this.initialText = '',
    this.initialAudience = PrayerAudience.defaultForNew,
    this.initialMayShare = false,
  });

  final String title;
  final String submitLabel;
  final String initialText;
  final PrayerAudience initialAudience;
  final bool initialMayShare;

  @override
  State<_PrayerDialog> createState() => _PrayerDialogState();
}

class _PrayerDialogState extends State<_PrayerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(text: widget.initialText);
  late PrayerAudience _audience = widget.initialAudience;
  late bool _mayShare = widget.initialMayShare;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.pop(context,
          _PrayerDraft(_controller.text.trim(), _audience, _mayShare));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        // Takes the full width the dialog allows (up to 560 on a computer).
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _controller,
                autofocus: true,
                minLines: 7,
                maxLines: 14,
                maxLength: prayerRequestMaxLength,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'What would you like prayer for?',
                  hintText: 'Write your prayer point here...',
                  alignLabelWithHint: true,
                ),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Please write something'
                    : null,
              ),
              if (!prayerSharingChoiceEnabled)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline, size: 16),
                      SizedBox(width: 6),
                      Expanded(
                          child: Text('Only the Pastor (and you) can read this.')),
                    ],
                  ),
                ),
              if (!prayerSharingChoiceEnabled)
                CheckboxListTile(
                  key: const Key('may-share'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                      'The Pastor may share this so leaders can pray with me'),
                  subtitle: const Text(
                      'With the Elders only, or with the Elders, Deacons and '
                      'Deaconesses. Leave unticked to keep it between you and '
                      'the Pastor.'),
                  value: _mayShare,
                  onChanged: (v) => setState(() => _mayShare = v ?? false),
                ),
              if (prayerSharingChoiceEnabled) const SizedBox(height: 12),
              if (prayerSharingChoiceEnabled)
              DropdownButtonFormField<PrayerAudience>(
                initialValue: _audience,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Who can see this?',
                  helperText: _audience.description,
                  helperMaxLines: 3,
                ),
                items: [
                  for (final a in PrayerAudience.values)
                    DropdownMenuItem(value: a, child: Text(a.label)),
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
        ElevatedButton(onPressed: _submit, child: Text(widget.submitLabel)),
      ],
    );
  }
}

/// What the writing dialog hands back.
class _PrayerDraft {
  const _PrayerDraft(this.text, this.audience, this.mayShare);
  final String text;
  final PrayerAudience audience;
  final bool mayShare;
}

class _PrayerCard extends StatelessWidget {
  const _PrayerCard({
    required this.request,
    required this.showRequester,
    required this.isOwner,
    required this.canModerate,
    required this.canShare,
    required this.onShare,
    required this.onEdit,
    required this.onToggleStatus,
    required this.onDelete,
  });

  final PrayerRequest request;
  final bool showRequester;
  final bool isOwner;
  final bool canModerate;

  /// The signed-in person is the Pastor.
  final bool canShare;
  final void Function(PrayerShare? share) onShare;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    // The person who posted it can always manage it; leaders can mark or delete
    // anyone's, but only the owner can reword it.
    final hasMenu = isOwner || canModerate;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: request.isAnswered ? AppColors.blue : AppColors.primary,
              width: 4,
            ),
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              request.isAnswered ? Icons.check_circle_outline : Icons.volunteer_activism,
              color: request.isAnswered ? AppColors.blue : AppColors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(request.request, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TagChip(
                        label: request.isAnswered ? 'Answered' : 'Pending',
                        color: request.isAnswered ? AppColors.blue : AppColors.secondaryDark,
                        icon: request.isAnswered ? Icons.check : Icons.hourglass_empty,
                      ),
                      TagChip(
                        // With sharing off, everything is Pastor-only whatever an
                        // older request was marked.
                        label: prayerSharingChoiceEnabled
                            ? request.audience.label
                            : request.sharedWith != null
                                ? 'Shared: ${request.sharedWith!.label}'
                                : PrayerAudience.pastor.label,
                        color: AppColors.primary,
                        icon: request.sharedWith != null
                            ? Icons.group_outlined
                            : Icons.lock_outline,
                      ),
                      // So the Pastor knows what may be shared, and an author
                      // what they allowed.
                      if (canShare && !isOwner)
                        Text(
                            request.mayShare
                                ? 'May be shared'
                                : 'Not to be shared',
                            style: Theme.of(context).textTheme.bodySmall),
                      if (isOwner && request.mayShare && request.sharedWith == null)
                        Text('You allow the Pastor to share this',
                            style: Theme.of(context).textTheme.bodySmall),
                      if (showRequester)
                        Text('From: ${request.userName}',
                            style: Theme.of(context).textTheme.bodySmall),
                      if (request.createdAt != null)
                        Text(formatDate(request.createdAt!),
                            style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ],
              ),
            ),
            if (hasMenu)
              PopupMenuButton<String>(
                tooltip: 'Options',
                onSelected: (value) {
                  if (value == 'edit') onEdit();
                  if (value == 'delete') onDelete();
                  if (value == 'toggle') onToggleStatus();
                  if (value == 'unshare') onShare(null);
                  for (final s in PrayerShare.values) {
                    if (value == 'share-${s.value}') onShare(s);
                  }
                },
                itemBuilder: (context) => [
                  if (isOwner)
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (canShare && request.mayShare)
                    for (final s in PrayerShare.values)
                      if (request.sharedWith != s)
                        PopupMenuItem(
                            value: 'share-${s.value}',
                            child: Text('Share with ${s.label}')),
                  if (canShare && request.sharedWith != null)
                    const PopupMenuItem(
                        value: 'unshare', child: Text('Stop sharing')),
                  PopupMenuItem(
                    value: 'toggle',
                    child: Text(request.isAnswered ? 'Mark as pending' : 'Mark as answered'),
                  ),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
