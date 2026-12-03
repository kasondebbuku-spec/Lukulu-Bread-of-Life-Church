import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/audit_actor_provider.dart';
import '../../../core/providers/current_user_provider.dart';
import '../../../core/providers/sign_request_providers.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../models/giving_record.dart';
import '../../../models/sunday_income_form.dart';
import '../../../repositories/repository_providers.dart';
import '../pdf/income_form_pdf.dart';
import '../pdf/pdf_actions.dart';
import '../zmw_denominations.dart';
import '../../../core/utils/currency_format.dart';
import '../giving_theme.dart';
import '../widgets/overall_income_card.dart';
import '../widgets/sign_form_dialog.dart';
import 'sunday_income_form_screen.dart';

class IncomeFormDetailScreen extends ConsumerWidget {
  const IncomeFormDetailScreen({super.key, required SundayIncomeForm form})
      : _opened = form;

  /// The form as it was when this screen was opened.
  final SundayIncomeForm _opened;

  Map<String, double> get _valuesByKey => {
        for (final d in zmwDenominations) d.key: d.value,
      };

  Future<void> _confirmDelete(
      BuildContext context, WidgetRef ref, SundayIncomeForm form) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this form?'),
        content: const Text(
            'This also removes the giving and attendance records it created. '
            'This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final actor = ref.read(auditActorProvider);
      if (actor == null) throw StateError('You must be signed in.');
      await ref
          .read(incomeFormRepositoryProvider)
          .deleteAndCascade(form, _valuesByKey, actor: actor);
      navigator.pop();
      messenger.showSnackBar(const SnackBar(content: Text('Form deleted.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Could not delete the form. Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(userRoleProvider);
    // Finance and the others who see giving read every form; someone linked to
    // a sign-off line reads only the forms they are on.
    final canView = access.maybeWhen(
      data: (role) => role.canViewGiving,
      orElse: () => false,
    );
    final me = ref.watch(currentUserIdProvider) ?? '';
    // The saved copy as it is now, so a signature shows as soon as it is added.
    final form = (canView
            ? ref
                .watch(incomeFormsProvider)
                .valueOrNull
                ?.where((f) => f.id == _opened.id)
                .firstOrNull
            : ref.watch(linkedFormProvider(_opened.id))) ??
        _opened;
    final valuesByKey = _valuesByKey;
    final mine = form.waitingOn(me);
    // The Pastor can enter and correct a form but not delete one.
    final canManage = access.maybeWhen(
      data: (role) => role.canEnterIncomeForms,
      orElse: () => false,
    );
    final canDelete = access.maybeWhen(
      data: (role) => role.canManageGiving,
      orElse: () => false,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sunday Income Form'),
        actions: [
          if (canManage && form.canEdit) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit',
              onPressed: () => Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      SundayIncomeFormScreen(initialForm: form),
                ),
              ),
            ),
            if (canDelete)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete',
                onPressed: () => _confirmDelete(context, ref, form),
              ),
          ],
          if (canView) ...[
            IconButton(
              icon: const Icon(Icons.download_outlined),
              tooltip: 'Download PDF',
              onPressed: () => downloadPdf(context,
                  filename: incomeFormPdfFilename(form),
                  build: () => buildIncomeFormPdf(form, valuesByKey)),
            ),
            IconButton(
              icon: const Icon(Icons.print_outlined),
              tooltip: 'Print',
              onPressed: () => printPdf(context,
                  filename: incomeFormPdfFilename(form),
                  build: () => buildIncomeFormPdf(form, valuesByKey)),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading:
                  const Icon(Icons.calendar_today, color: AppColors.primary),
              title: Text(
                  '${formatDate(form.date)} — ${form.service.label} service'),
            ),
          ),
          if (!form.canEdit)
            const Card(
              child: ListTile(
                leading: Icon(Icons.lock_outline, color: AppColors.goldInk),
                title: Text('Read-only'),
                subtitle: Text(
                    'This form was saved before editing was available, so it '
                    'cannot be changed or deleted from here.'),
              ),
            ),
          const SizedBox(height: 16),
          for (final c in GivingCategory.values)
            _Row(
              label: c.label,
              value: form.categoryAmount(c, valuesByKey),
              color: categoryColor(c),
            ),
          if (form.forexEntries.isNotEmpty)
            _Row(
              label: 'Forex (Kwacha value)',
              value: form.totalForexKwacha,
              color: AppColors.blueDark,
            ),
          if (form.chequeEntries.isNotEmpty)
            _Row(
                label: 'Cheques',
                value: form.totalCheques,
                color: AppColors.primaryDark),
          const SizedBox(height: 8),
          OverallIncomeCard(counts: form.overallDenominationCounts()),
          const SizedBox(height: 8),
          const Divider(height: 32),
          _Row(
            label: 'Grand Total',
            value: form.grandTotal(valuesByKey),
            color: AppColors.primaryDark,
            emphasized: true,
          ),
          _Row(
            label: 'Less: Total Expenses',
            value: form.totalExpenses,
            color: AppColors.goldInk,
          ),
          _Row(
            label: 'Net Amount',
            value: form.netAmount(valuesByKey),
            color: AppColors.primaryDark,
            emphasized: true,
          ),
          _Row(
            label: 'Tithe of Tithes ($titheOfTithesPercent% of tithe)',
            value: form.titheOfTithes(valuesByKey),
            color: AppColors.secondary,
          ),
          _Row(
            label: 'Natsave Deposit',
            value: form.natsaveDeposit(valuesByKey),
            color: AppColors.primaryDark,
          ),
          _Row(
            label: 'Total Collection',
            value: form.totalCollection(valuesByKey),
            color: AppColors.secondaryDark,
            emphasized: true,
          ),
          if (form.expenseEntries.isNotEmpty) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Expenses',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    for (final e in form.expenseEntries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(e.description),
                            Text(formatZmw(e.amount)),
                          ],
                        ),
                      ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Expenses',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        Text(formatZmw(form.totalExpenses),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Attendance',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text('Men: ${form.men}  •  Women: ${form.women}  •  '
                      'Children: ${form.children}  •  Total: ${form.attendanceTotal}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sign-off',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (mine.isNotEmpty && !canManage && form.canEdit)
                    const Padding(
                      key: Key('sign-own-line-note'),
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                          'You are named on this form. Check the figures above, then '
                          'tap Sign on your line. Your signature says they are right.',
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textSecondary)),
                    ),
                  if (form.awaitingSignature.isNotEmpty &&
                      canManage &&
                      form.canEdit)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                          'Whoever has not signed can tap Sign on this device, or '
                          'another Finance Officer, Admin or Pastor can open the form for them.',
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textSecondary)),
                    ),
                  for (final role in SignOffRole.values)
                    _SignedLine(
                      role,
                      form.signerName(role),
                      form.signatureFor(role),
                      onSign: !form.canEdit
                          ? null
                          : canManage
                              ? () => showSignFormDialog(context, form, role)
                              : mine.contains(role)
                                  ? () => showSignFormDialog(
                                      context, form, role,
                                      ownLine: true)
                                  : null,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    required this.color,
    this.emphasized = false,
  });

  final String label;
  final double value;
  final Color color;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
            border: Border(left: BorderSide(color: color, width: 4))),
        padding: const EdgeInsets.all(14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: emphasized
                    ? Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)
                    : Theme.of(context).textTheme.bodyLarge,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatZmw(value),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: emphasized ? 20 : 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignedLine extends StatelessWidget {
  const _SignedLine(this.role, this.name, this.signature, {this.onSign});

  final SignOffRole role;
  final String name;
  final Uint8List? signature;

  /// Null for someone who may only look.
  final VoidCallback? onSign;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${role.label}: ${name.isEmpty ? '(not named yet)' : name}'),
          if (signature == null)
            Row(
              children: [
                const Icon(Icons.hourglass_empty,
                    size: 16, color: AppColors.goldInk),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text('Not yet signed',
                      style: TextStyle(color: AppColors.goldInk)),
                ),
                if (onSign != null)
                  OutlinedButton.icon(
                    key: Key('sign-${role.field}'),
                    onPressed: onSign,
                    icon: const Icon(Icons.draw_outlined, size: 18),
                    label: const Text('Sign'),
                  ),
              ],
            ),
          if (signature != null)
            Container(
              height: 70,
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: AppColors.divider),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Image.memory(signature!, fit: BoxFit.contain),
            ),
        ],
      ),
    );
  }
}
