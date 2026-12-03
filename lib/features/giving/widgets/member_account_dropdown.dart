import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../members/screens/account_roles_screen.dart';

/// Asks which registered person a contribution belongs to.
class LinkAccountDialog extends ConsumerWidget {
  const LinkAccountDialog({
    super.key,
    required this.title,
    this.message =
        'Choose the verified contributor account. This shares this individual entry with that member. Do not link a service total or pooled offering to one person.',
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(registeredAccountsProvider);
    return SimpleDialog(
      title: Text(title),
      children: [
        Padding(padding: const EdgeInsets.all(16), child: Text(message)),
        if (list.hasError)
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                  'The member list could not be loaded. Close and try again.'))
        else if (list.isLoading)
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text('Loading members...')),
        for (final account in list.valueOrNull ?? const <RegisteredAccount>[])
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, account),
              child: Text(account.label)),
        SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
      ],
    );
  }
}

/// A drop-down of everyone registered in the app.
///
/// It keeps watching the list while it is open. The first answer from the
/// database is often only what this device already had (sometimes just your own
/// account), so reading it once showed a short list until the second try.
class MemberAccountDropdown extends ConsumerStatefulWidget {
  const MemberAccountDropdown({
    super.key,
    required this.label,
    required this.onChosen,
    this.noneLabel,
    this.requiredMessage,
    this.enabled = true,
  });

  final String label;

  /// The chosen account, or null for the [noneLabel] choice.
  final ValueChanged<RegisteredAccount?> onChosen;

  /// A first choice meaning "no account", when that is allowed.
  final String? noneLabel;

  /// When set, a choice must be made and this is said if it is not.
  final String? requiredMessage;
  final bool enabled;

  @override
  ConsumerState<MemberAccountDropdown> createState() =>
      _MemberAccountDropdownState();
}

class _MemberAccountDropdownState extends ConsumerState<MemberAccountDropdown> {
  String? _id;

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(registeredAccountsProvider);
    final accounts = list.valueOrNull ?? const <RegisteredAccount>[];
    final known = accounts.any((a) => a.id == _id);

    return DropdownButtonFormField<String>(
      key: const Key('member-account'),
      isExpanded: true,
      initialValue: known || _id == '' ? _id : null,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: list.hasError
            ? 'The member list could not be loaded. Close and try again.'
            : list.isLoading
                ? 'Loading members...'
                : '${accounts.length} registered '
                    '${accounts.length == 1 ? 'person' : 'people'}',
        helperMaxLines: 2,
      ),
      items: [
        if (widget.noneLabel != null)
          DropdownMenuItem(value: '', child: Text(widget.noneLabel!)),
        for (final a in accounts)
          DropdownMenuItem(
              value: a.id,
              child: Text(a.label, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: !widget.enabled
          ? null
          : (id) {
              _id = id;
              widget.onChosen(id == null || id.isEmpty
                  ? null
                  : accounts.where((a) => a.id == id).firstOrNull);
            },
      validator: widget.requiredMessage == null
          ? null
          : (id) =>
              id == null || id.isEmpty ? widget.requiredMessage : null,
    );
  }
}
