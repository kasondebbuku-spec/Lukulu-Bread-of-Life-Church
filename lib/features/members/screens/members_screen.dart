import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/async_value_extensions.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/member_avatar.dart';
import '../../../core/widgets/warning_box.dart';
import '../../../models/member.dart';
import '../../../repositories/repository_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../member_directory.dart';

enum _Show { everyone, leaders, notOnApp }

class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({super.key});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  String? _editingDocId;
  _Show _show = _Show.everyone;
  String _search = '';

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _saveMember() async {
    if (!_formKey.currentState!.validate()) return;

    final member = Member(
      id: _editingDocId ?? '',
      name: _nameController.text.trim(),
      email: _emailController.text.trim(),
      phone: _phoneController.text.trim(),
    );

    final repo = ref.read(membersRepositoryProvider);
    if (_editingDocId == null) {
      await repo.add(member);
    } else {
      await repo.update(_editingDocId!, member);
    }

    if (!mounted) return;
    _nameController.clear();
    _emailController.clear();
    _phoneController.clear();
    _editingDocId = null;
    Navigator.pop(context);
  }

  void _showMemberDialog({Member? member}) {
    if (member != null) {
      _nameController.text = member.name;
      _emailController.text = member.email;
      _phoneController.text = member.phone;
      _editingDocId = member.id;
    } else {
      _nameController.clear();
      _emailController.clear();
      _phoneController.clear();
      _editingDocId = null;
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_editingDocId == null ? 'Add Member' : 'Edit Member'),
        content: Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(labelText: 'Full Name'),
                  keyboardType: TextInputType.name,
                  autofillHints: const [AutofillHints.name],
                  validator: (val) =>
                      (val == null || val.trim().isEmpty) ? 'Required' : null,
                ),
                TextFormField(
                  controller: _emailController,
                  decoration:
                      const InputDecoration(labelText: 'Email (if they have one)'),
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: (val) {
                    final email = (val ?? '').trim();
                    return email.isEmpty || email.contains('@')
                        ? null
                        : 'Invalid email';
                  },
                ),
                TextFormField(
                  controller: _phoneController,
                  decoration: const InputDecoration(labelText: 'Phone'),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(onPressed: _saveMember, child: const Text('Save')),
        ],
      ),
    );
  }

  Future<void> _deleteMember(DirectoryEntry entry) async {
    if (!await confirmDelete(context,
        itemLabel: entry.usesApp
            ? 'typed entry (their app account stays in the directory)'
            : 'member')) {
      return;
    }
    final repo = ref.read(membersRepositoryProvider);
    for (final m in entry.typed) {
      await repo.delete(m.id);
    }
  }

  Widget _filter(_Show show, String label, int count) => ChoiceChip(
        key: Key('show-${show.name}'),
        label: Text('$label ($count)'),
        selected: _show == show,
        onSelected: (_) => setState(() => _show = show),
      );

  Widget _card(DirectoryEntry entry, bool canEdit) {
    final contact = [...entry.phones, ...entry.emails].join('\n');
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ListTile(
        leading: MemberAvatar(
          uid: entry.account?.id ?? '',
          name: entry.name,
          enlargeOnTap: true,
          fallback: Icon(entry.isLeader ? Icons.star_outline : Icons.person),
        ),
        title: Text(entry.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (entry.isLeader)
              Text(entry.leadership.join(', '),
                  style: const TextStyle(
                      color: AppColors.goldInk, fontWeight: FontWeight.w600)),
            if (contact.isNotEmpty) Text(contact),
            Text(
              entry.usesApp
                  ? 'Uses the app'
                  : 'Added by hand, not matched to an app account',
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary),
            ),
            if (entry.mayAlreadyUseApp)
              const Text(
                'Someone with this name uses the app. If it is the same person, add their phone or email here to join the two.',
                style: TextStyle(fontSize: 12, color: AppColors.goldInk),
              ),
          ],
        ),
        // Only what was typed in can be changed here; people change their own
        // account details in My profile.
        trailing: canEdit && entry.typed.isNotEmpty
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: entry.usesApp ? 'Edit the typed entry' : 'Edit',
                    icon: const Icon(Icons.edit, color: Colors.blue),
                    onPressed: () =>
                        _showMemberDialog(member: entry.typed.first),
                  ),
                  IconButton(
                    tooltip:
                        entry.usesApp ? 'Remove the typed entry' : 'Delete',
                    icon: const Icon(Icons.delete,
                        color: AppColors.primaryLight),
                    onPressed: () => _deleteMember(entry),
                  ),
                ],
              )
            : null,
      ),
    );
  }

  Widget _directory(MemberDirectory directory, bool canEdit) {
    final all = directory.entries;
    final shown = [
      for (final e in all)
        if (switch (_show) {
              _Show.everyone => true,
              _Show.leaders => e.isLeader,
              _Show.notOnApp => !e.usesApp,
            } &&
            e.matches(_search))
          e,
    ];
    final leaders = directory.leaders;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (directory.accountsFailed)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: WarningBox(
                'People registered in the app could not be loaded, so only those added by hand are shown.'),
          ),
        if (directory.loadingAccounts) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            '${all.length} member${all.length == 1 ? '' : 's'}, including $leaders leader${leaders == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            key: const Key('directory-search'),
            decoration: const InputDecoration(
                labelText: 'Search by name, phone, email or role',
                prefixIcon: Icon(Icons.search),
                isDense: true),
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _filter(_Show.everyone, 'Everyone', all.length),
              _filter(_Show.leaders, 'Leaders', leaders),
              _filter(_Show.notOnApp, 'Added by hand', directory.notOnApp),
            ],
          ),
        ),
        if (shown.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('Nobody matches.', textAlign: TextAlign.center),
          ),
      ],
    );
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: shown.length + 1,
      itemBuilder: (context, index) =>
          index == 0 ? header : _card(shown[index - 1], canEdit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(userRoleProvider).canManageMembers;
    final directoryAsync = ref.watch(memberDirectoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Members Directory')),
      body: AsyncValueView<MemberDirectory>(
        value: directoryAsync,
        data: (directory) {
          if (directory.entries.isEmpty && !directory.loadingAccounts) {
            return const EmptyState(
              icon: Icons.people_outline,
              message: 'No members yet.\nAdd your first member with the + button.',
            );
          }
          return _directory(directory, canEdit);
        },
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton(
              onPressed: () => _showMemberDialog(),
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}
