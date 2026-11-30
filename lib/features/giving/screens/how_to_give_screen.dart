import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/display_name_provider.dart';
import '../../../core/providers/giving_details_providers.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../models/giving_details.dart';
import '../../../models/giving_record.dart';
import '../widgets/giving_details_dialog.dart';

/// The church's bank account, for anyone who wants to send a tithe, an offering
/// or a pledge. The app does not take or move money.
class HowToGiveScreen extends ConsumerStatefulWidget {
  const HowToGiveScreen({super.key, this.purpose = GivingCategory.tithe});

  /// What the person came to give, picked for them in the reference.
  final GivingCategory purpose;

  @override
  ConsumerState<HowToGiveScreen> createState() => _HowToGiveScreenState();
}

class _HowToGiveScreenState extends ConsumerState<HowToGiveScreen> {
  late GivingCategory _purpose = widget.purpose;

  Future<void> _copy(String text, String what) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: text));
      messenger.showSnackBar(SnackBar(content: Text('$what copied.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not copy. Press and hold the text instead.')));
    }
  }

  Widget _line(String label, String value, {bool large = false, String? copy}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSecondary)),
                  SelectableText(
                    value,
                    style: TextStyle(
                      fontSize: large ? 24 : 16,
                      letterSpacing: large ? 1.5 : null,
                      fontWeight: large ? FontWeight.bold : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (copy != null)
              OutlinedButton.icon(
                key: Key('copy-${copy.toLowerCase().replaceAll(' ', '-')}'),
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy'),
                onPressed: () => _copy(value, copy),
              ),
          ],
        ),
      );

  Widget _card(List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children),
        ),
      );

  List<Widget> _details(GivingDetails d, bool isAdmin) {
    final theme = Theme.of(context);
    final reference =
        GivingDetails.reference(ref.watch(displayNameProvider), _purpose);
    final steps = [
      'In your bank or mobile money app, choose to send money to a bank account.',
      'Choose ${d.bankName} and enter the account number above.',
      'Before you confirm, check the account number, and the account name if your app shows it.',
      'Type the reference shown above, so your gift can be recorded as yours.',
      'Keep the receipt.',
    ];
    return [
      _card([
        Text('Send to this account', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _line('Bank', d.bankName),
        _line('Account name', d.accountName),
        _line('Account number', d.accountNumber,
            large: true, copy: 'Account number'),
        if (d.branch.isNotEmpty) _line('Branch', d.branch),
        if (d.note.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 8), child: Text(d.note)),
      ]),
      const SizedBox(height: 12),
      _card([
        Text('What is it for?', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in GivingCategory.values)
              ChoiceChip(
                key: Key('purpose-${c.name}'),
                label: Text(c.label),
                selected: _purpose == c,
                onSelected: (_) => setState(() => _purpose = c),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _line('Reference to type', reference, copy: 'Reference'),
        const Text(
            'If your app allows only a short reference, keep your name and what it is for.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ]),
      const SizedBox(height: 12),
      _card([
        Text('How to send it', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text('${i + 1}. ${steps[i]}'),
          ),
        const SizedBox(height: 8),
        const Text(
            'The app does not take or move money. When the Finance Officer records your gift under your name, it appears in My Giving, and a pledge payment counts towards your pledge.'),
      ]),
      const SizedBox(height: 12),
      Container(
        key: const Key('giving-safety'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF8E1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.secondaryDark),
        ),
        child: const Text(
            'If anyone sends you a different account number, do not send money to it. Check with the Pastor or Finance Officer first.'),
      ),
      if (d.updatedAt != null) ...[
        const SizedBox(height: 12),
        Text(
            'Last changed ${formatDate(d.updatedAt!)}${d.updatedByName.isEmpty ? '' : ' by ${d.updatedByName}'}.',
            style: theme.textTheme.bodySmall),
      ],
      if (isAdmin) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('change-giving-details'),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Change giving details'),
          onPressed: () => showGivingDetailsDialog(context, d),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin =
        ref.watch(userRoleProvider).valueOrNull?.isAdmin ?? false;
    final details = ref.watch(givingDetailsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('How to give')),
      body: details.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('The giving details could not be loaded.'),
              TextButton(
                  onPressed: () => ref.invalidate(givingDetailsProvider),
                  child: const Text('Retry')),
            ],
          ),
        ),
        data: (d) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: d != null
                    ? _details(d, isAdmin)
                    : [
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                              isAdmin
                                  ? "Add the church's bank account, so members can see where to send tithes, offerings and pledges."
                                  : "The church's giving details have not been added yet. Please ask the Finance Officer.",
                              textAlign: TextAlign.center),
                        ),
                        if (isAdmin)
                          FilledButton.icon(
                            key: const Key('add-giving-details'),
                            icon: const Icon(Icons.add),
                            label: const Text('Add giving details'),
                            onPressed: () =>
                                showGivingDetailsDialog(context, null),
                          ),
                      ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
