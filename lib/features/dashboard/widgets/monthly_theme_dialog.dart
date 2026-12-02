import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/daily_verses.dart';
import '../../../core/providers/current_user_provider.dart';
import '../../../core/providers/display_name_provider.dart';
import '../../../core/providers/monthly_theme_providers.dart';
import '../../../core/widgets/warning_box.dart';
import '../../../models/monthly_theme.dart';

/// Entering or correcting the theme for [month].
Future<void> showMonthlyThemeDialog(BuildContext context,
    {required DateTime month, MonthlyTheme? existing}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) =>
        _MonthlyThemeDialog(month: month, existing: existing),
  );
  if (saved == true) {
    messenger.showSnackBar(const SnackBar(content: Text('Theme saved.')));
  }
}

class _MonthlyThemeDialog extends ConsumerStatefulWidget {
  const _MonthlyThemeDialog({required this.month, required this.existing});

  final DateTime month;
  final MonthlyTheme? existing;

  @override
  ConsumerState<_MonthlyThemeDialog> createState() =>
      _MonthlyThemeDialogState();
}

class _MonthlyThemeDialogState extends ConsumerState<_MonthlyThemeDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _theme =
      TextEditingController(text: widget.existing?.theme ?? '');
  late final _scripture =
      TextEditingController(text: widget.existing?.scripture ?? '');
  late final _message =
      TextEditingController(text: widget.existing?.message ?? '');
  late final _verses = TextEditingController(
      text: DailyVerse.toLines(widget.existing?.verses ?? const []));
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _theme.dispose();
    _scripture.dispose();
    _message.dispose();
    _verses.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      final uid = ref.read(currentUserIdProvider);
      if (uid == null) throw StateError('signed out');
      await ref.read(monthlyThemeRepositoryProvider).save(
            MonthlyTheme(
              theme: _theme.text.trim(),
              scripture: _scripture.text.trim(),
              message: _message.text.trim(),
              verses: DailyVerse.parseLines(_verses.text).verses,
              year: widget.month.year,
              month: widget.month.month,
            ),
            uid: uid,
            name: ref.read(displayNameProvider),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = e is FirebaseException && e.code == 'permission-denied'
              ? 'Your account is not allowed to set the theme.'
              : 'Could not save. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
          'Theme for ${MonthlyTheme.monthName(widget.month.month)} ${widget.month.year}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 6),
                TextFormField(
                  key: const Key('theme-title'),
                  controller: _theme,
                  maxLines: 2,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(MonthlyTheme.themeMax)
                  ],
                  decoration: const InputDecoration(labelText: 'Theme'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Type the theme' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('theme-scripture'),
                  controller: _scripture,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(MonthlyTheme.scriptureMax)
                  ],
                  decoration: const InputDecoration(
                      labelText: 'Scripture reference (optional)'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('theme-message'),
                  controller: _message,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: MonthlyTheme.messageMax,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      labelText: 'Verse or message (optional)',
                      alignLabelWithHint: true),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('theme-verses'),
                  controller: _verses,
                  minLines: 4,
                  maxLines: 10,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    labelText: 'Daily verses for the month (optional)',
                    alignLabelWithHint: true,
                    helperMaxLines: 6,
                    helperText: 'One verse on each line, then a dash and where it is '
                        'written. For example:\n'
                        'The LORD is my shepherd; I shall not want. - Psalm 23:1\n'
                        'Home shows them one a day, in this order, and starts again '
                        'from the top if there are fewer than the days in the month. '
                        'With none, the general verses show.',
                  ),
                  validator: (v) => DailyVerse.parseLines(v ?? '').problem,
                ),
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
            key: const Key('save-theme'),
            onPressed: _saving ? null : _save,
            child: const Text('Save')),
      ],
    );
  }
}
