import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/audit_actor_provider.dart';
import '../../../core/providers/giving_details_providers.dart';
import '../../../core/widgets/warning_box.dart';
import '../../../models/giving_details.dart';

/// The Admin adding or changing where members send money.
Future<void> showGivingDetailsDialog(
    BuildContext context, GivingDetails? existing) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _GivingDetailsDialog(existing: existing),
  );
  if (saved == true) {
    messenger.showSnackBar(
        const SnackBar(content: Text('Giving details saved.')));
  }
}

class _GivingDetailsDialog extends ConsumerStatefulWidget {
  const _GivingDetailsDialog({required this.existing});

  final GivingDetails? existing;

  @override
  ConsumerState<_GivingDetailsDialog> createState() =>
      _GivingDetailsDialogState();
}

class _GivingDetailsDialogState extends ConsumerState<_GivingDetailsDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _bank = _box(widget.existing?.bankName);
  late final _name = _box(widget.existing?.accountName);
  late final _number = _box(widget.existing?.accountNumber);
  // Typed again every time, even when it has not changed.
  final _again = TextEditingController();
  late final _branch = _box(widget.existing?.branch);
  late final _note = _box(widget.existing?.note);
  bool _saving = false;
  String? _problem;

  TextEditingController _box(String? text) =>
      TextEditingController(text: text ?? '');

  @override
  void dispose() {
    for (final c in [_bank, _name, _number, _again, _branch, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(String key, String label, TextEditingController controller,
          {int max = GivingDetails.bankMax,
          int lines = 1,
          TextInputType? keyboard,
          String? Function(String)? check}) =>
      TextFormField(
        key: Key(key),
        controller: controller,
        minLines: lines,
        maxLines: lines,
        keyboardType: keyboard,
        inputFormatters: [LengthLimitingTextInputFormatter(max)],
        decoration: InputDecoration(labelText: label),
        validator: check == null ? null : (v) => check((v ?? '').trim()),
      );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final details = GivingDetails(
      bankName: _bank.text.trim(),
      accountName: _name.text.trim(),
      accountNumber: GivingDetails.cleanAccountNumber(_number.text)!,
      branch: _branch.text.trim(),
      note: _note.text.trim(),
    );
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Is this exactly right?'),
        content: Text(
            'Members will be told to send money to:\n\n'
            '${details.bankName}\n${details.accountName}\n${details.accountNumber}\n\n'
            "Check it against the bank's own record of the church account. A wrong number can send people's money to someone else."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Go back')),
          ElevatedButton(
              key: const Key('confirm-giving-details'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Yes, save')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      final actor = ref.read(auditActorProvider);
      if (actor == null) throw StateError('signed out');
      await ref
          .read(givingDetailsRepositoryProvider)
          .save(details, previous: widget.existing, actor: actor);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = e is FirebaseException && e.code == 'permission-denied'
              ? 'Only the Admin can change the giving details.'
              : 'Could not save. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    String? required(String v) => v.isEmpty ? 'Required' : null;
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'Add giving details'
          : 'Change giving details'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 6),
                _field('giving-bank', 'Bank', _bank, check: required),
                const SizedBox(height: 12),
                _field('giving-account-name', 'Account name', _name,
                    max: GivingDetails.nameMax, check: required),
                const SizedBox(height: 12),
                _field('giving-account-number', 'Account number', _number,
                    max: 30,
                    keyboard: TextInputType.number,
                    check: (v) => GivingDetails.cleanAccountNumber(v) == null
                        ? 'Enter 6 to 20 digits'
                        : null),
                const SizedBox(height: 12),
                _field('giving-account-again', 'Type the account number again',
                    _again,
                    max: 30,
                    keyboard: TextInputType.number,
                    check: (v) => GivingDetails.cleanAccountNumber(v) == null ||
                            GivingDetails.cleanAccountNumber(v) !=
                                GivingDetails.cleanAccountNumber(_number.text)
                        ? 'The two account numbers are not the same'
                        : null),
                const SizedBox(height: 12),
                _field('giving-branch', 'Branch (optional)', _branch),
                const SizedBox(height: 12),
                _field('giving-note', 'Note to members (optional)', _note,
                    max: GivingDetails.noteMax, lines: 3),
                if (_problem != null) ...[
                  const SizedBox(height: 12),
                  WarningBox(_problem!),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
            key: const Key('save-giving-details'),
            onPressed: _saving ? null : _save,
            child: const Text('Save')),
      ],
    );
  }
}
