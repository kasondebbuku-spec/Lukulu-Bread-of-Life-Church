import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/audit_actor_provider.dart';
import '../../../core/widgets/warning_box.dart';
import '../../../models/sunday_income_form.dart';
import '../../../repositories/repository_providers.dart';
import 'signature_pad_field.dart';

/// Lets one person sign a form that was saved without their signature.
///
/// With [ownLine], the person is signing the line Finance linked to their own
/// account: the name on the form stays as it is.
Future<void> showSignFormDialog(
    BuildContext context, SundayIncomeForm form, SignOffRole role,
    {bool ownLine = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  final signed = await showDialog<bool>(
    context: context,
    // A stray tap outside must not throw away a drawn signature.
    barrierDismissible: false,
    builder: (context) =>
        _SignFormDialog(form: form, role: role, ownLine: ownLine),
  );
  if (signed == true) {
    messenger.showSnackBar(
        SnackBar(content: Text('${role.label} signature saved.')));
  }
}

class _SignFormDialog extends ConsumerStatefulWidget {
  const _SignFormDialog(
      {required this.form, required this.role, this.ownLine = false});

  final SundayIncomeForm form;
  final SignOffRole role;
  final bool ownLine;

  @override
  ConsumerState<_SignFormDialog> createState() => _SignFormDialogState();
}

class _SignFormDialogState extends ConsumerState<_SignFormDialog> {
  late final _name =
      TextEditingController(text: widget.form.signerName(widget.role));
  final _signature = SignaturePadField.newController();
  bool _drawing = false;
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _signature.dispose();
    super.dispose();
  }

  String _friendly(Object e) {
    if (e is StateError) return e.message;
    if (e is FirebaseException) {
      if (e.code == 'permission-denied') {
        return 'Your account is not allowed to sign this form.';
      }
      if (e.code == 'unavailable') {
        return 'There is no connection right now. Signing needs the internet.';
      }
    }
    return 'Could not save the signature. Check your connection and try again.';
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _signature.isEmpty) {
      setState(() => _problem = name.isEmpty
          ? 'Type the name of the person signing.'
          : 'Draw the signature in the box first.');
      return;
    }
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      final actor = ref.read(auditActorProvider);
      if (actor == null) throw StateError('You must be signed in to sign.');
      final bytes = await _signature.toPngBytes();
      if (bytes == null) throw StateError('Draw the signature again.');
      await ref.read(incomeFormRepositoryProvider).sign(widget.form, widget.role,
          name: name,
          signature: bytes,
          actor: actor,
          writeName: !widget.ownLine);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = _friendly(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          physics: _drawing ? const NeverScrollableScrollPhysics() : null,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sign: ${widget.role.label}',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                  'Check the figures on the form before you sign. A saved signature cannot be signed over here.'),
              const SizedBox(height: 18),
              TextField(
                key: const Key('signer-name'),
                controller: _name,
                readOnly: widget.ownLine,
                textCapitalization: TextCapitalization.words,
                decoration:
                    const InputDecoration(labelText: 'Name of the person signing'),
              ),
              SignaturePadField(
                label: '${widget.role.label} signature',
                controller: _signature,
                onDrawingChanged: (v) => setState(() => _drawing = v),
              ),
              if (_problem != null) ...[
                const SizedBox(height: 12),
                WarningBox(_problem!),
              ],
              const SizedBox(height: 16),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    key: const Key('save-signature'),
                    onPressed: _saving ? null : _save,
                    child: const Text('Save signature'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
