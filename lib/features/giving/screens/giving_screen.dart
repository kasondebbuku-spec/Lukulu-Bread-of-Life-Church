import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/async_value_extensions.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/providers/display_name_provider.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../members/screens/account_roles_screen.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_format.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/tag_chip.dart';
import '../../../models/giving_record.dart';
import '../../../repositories/repository_providers.dart';
import '../giving_theme.dart';
import '../widgets/member_account_dropdown.dart';
import '../zmw_denominations.dart';
import 'income_forms_list_screen.dart';
import 'pledges_screen.dart';
import 'sunday_income_form_screen.dart';
import 'export_screen.dart';
import 'period_summary_screen.dart';
import 'weekly_statement_screen.dart';

class GivingScreen extends ConsumerStatefulWidget {
  const GivingScreen({super.key});

  @override
  ConsumerState<GivingScreen> createState() => _GivingScreenState();
}

class _GivingScreenState extends ConsumerState<GivingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _memberNameController = TextEditingController();
  final _amountController = TextEditingController();
  GivingCategory _selectedCategory = GivingCategory.tithe;
  RegisteredAccount? _selectedAccount;
  bool _saving = false;
  String? _saveError;

  /// Show only one kind of giving (null: all), and only named givers (not the
  /// Sunday cash counts), so "who gave this tithe" is one tap away.
  GivingCategory? _filter;
  bool _namedOnly = false;

  @override
  void dispose() {
    _memberNameController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _addGiving(StateSetter setDialogState) async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setDialogState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final record = GivingRecord(
        id: '',
        memberName: _memberNameController.text.trim(),
        memberUserId: _selectedAccount?.id,
        recordedBy: ref.read(authStateChangesProvider).value!.uid,
        recordedByName: ref.read(displayNameProvider),
        memberAccountLabel: _selectedAccount?.label,
        amount: double.parse(_amountController.text.trim()),
        date: DateTime.now(),
        category: _selectedCategory,
      );
      await ref.read(givingRepositoryProvider).add(record);

      if (!mounted) return;
      _memberNameController.clear();
      _amountController.clear();
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setDialogState(() {
          _saving = false;
          _saveError = 'Contribution was not saved. Please retry.';
        });
      }
    } finally {
      _saving = false;
    }
  }

  Widget? _addButtons(bool canRecordGiving) {
    final canEnterForm = ref.watch(userRoleProvider).canEnterIncomeForms;
    if (!canRecordGiving && !canEnterForm) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (canRecordGiving)
          FloatingActionButton.small(
            heroTag: 'add-giving',
            key: const Key('add-giving'),
            tooltip: 'Record a contribution',
            onPressed: _showAddMenu,
            child: const Icon(Icons.add),
          ),
        if (canRecordGiving && canEnterForm) const SizedBox(height: 12),
        if (canEnterForm)
          FloatingActionButton.extended(
            heroTag: 'add-income-form',
            key: const Key('add-income-form'),
            onPressed: _openIncomeForm,
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Sunday Income Form'),
          ),
      ],
    );
  }

  void _openIncomeForm() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const SundayIncomeFormScreen()),
    );
  }

  void _showAddMenu() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading:
                  const Icon(Icons.person_add_alt, color: AppColors.primary),
              title: const Text('Record Contribution'),
              subtitle: const Text('Named tithe, offering, or special gift'),
              onTap: () {
                Navigator.pop(context);
                _showAddDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined,
                  color: AppColors.blue),
              title: const Text('Sunday Income Form'),
              subtitle:
                  const Text('Full cash count, forex, cheques & attendance'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (context) => const SundayIncomeFormScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddDialog() async {
    _selectedCategory = GivingCategory.tithe;
    _selectedAccount = null;
    _saveError = null;
    _memberNameController.clear();
    _amountController.clear();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Record Contribution'),
          content: SingleChildScrollView(
              child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Watched, not read once: the first answer can be only what this
                // device already had, and the rest arrive a moment later.
                MemberAccountDropdown(
                  label: 'Link to member account',
                  noneLabel: 'Unlinked / visitor contribution',
                  enabled: !_saving,
                  onChosen: (account) => setDialogState(() {
                    _selectedAccount = account;
                    _memberNameController.text = account?.name ?? '';
                  }),
                ),
                const SizedBox(height: 8),
                const Text(
                    'Check the email or phone number to pick the right person. Only that account can see this contribution in My Giving. Unlinked entries remain private to Finance.'),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _memberNameController,
                  readOnly: _selectedAccount != null || _saving,
                  decoration: const InputDecoration(labelText: 'Member Name'),
                  validator: (val) =>
                      (val == null || val.trim().isEmpty) ? 'Required' : null,
                ),
                TextFormField(
                  controller: _amountController,
                  decoration: const InputDecoration(labelText: 'Amount (ZMW)'),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (val) {
                    final amount = double.tryParse((val ?? '').trim());
                    if (amount == null || !amount.isFinite || amount <= 0) {
                      return 'Enter a valid amount';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<GivingCategory>(
                  initialValue: _selectedCategory,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: const [
                    DropdownMenuItem(
                        value: GivingCategory.tithe, child: Text('Tithe')),
                    DropdownMenuItem(
                        value: GivingCategory.offering,
                        child: Text('Offering')),
                    DropdownMenuItem(
                        value: GivingCategory.seed, child: Text('Seed')),
                    DropdownMenuItem(
                        value: GivingCategory.thanksgiving,
                        child: Text('Thanksgiving')),
                    DropdownMenuItem(
                        value: GivingCategory.pledge, child: Text('Pledge')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => _selectedCategory = v!),
                ),
                if (_saveError != null)
                  Text(_saveError!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
            ),
          )),
          actions: [
            TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: _saving ? null : () => _addGiving(setDialogState),
                child: Text(_saving ? 'Saving…' : 'Save')),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteGiving(String docId) async {
    if (!await confirmDelete(context, itemLabel: 'giving record')) return;
    await ref.read(givingRepositoryProvider).delete(docId);
  }

  Future<void> _linkContribution(GivingRecord record) async {
    try {
      final account = await showDialog<RegisteredAccount>(
          context: context,
          builder: (context) => LinkAccountDialog(
              title:
                  'Link ${record.memberName} — ${record.currency} ${record.amount.toStringAsFixed(2)}'));
      if (account == null) return;
      final firestore = ref.read(firestoreProvider);
      final uid = ref.read(authStateChangesProvider).value!.uid;
      final document = firestore.collection('giving').doc(record.id);
      await firestore.runTransaction((transaction) async {
        final current = await transaction.get(document);
        if (!current.exists || current.data()?['memberUserId'] != null) {
          throw StateError('This record has already been linked or removed.');
        }
        transaction.update(document, {
          'memberUserId': account.id,
          'memberAccountLabel': account.label,
          'linkedBy': uid,
        });
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Linked to ${account.label}')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Could not link the contribution. Refresh and try again.')));
      }
    }
  }

  /// The records the chosen kind of giving and "named only" leave in.
  List<GivingRecord> _shown(List<GivingRecord> all) => [
        for (final r in all)
          if ((_filter == null || r.category == _filter) &&
              (!_namedOnly || r.denominationBreakdown == null))
            r,
      ];

  /// A kind of giving to look at, with how many records and how much is under it.
  Widget _filterBar(List<GivingRecord> records) {
    final shown = _shown(records);
    final total = shown
        .where((r) => r.currency == 'ZMW')
        .fold<double>(0, (sum, r) => sum + r.amount);
    Widget chip(GivingCategory? c, String label) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            key: Key('filter-${c?.name ?? 'all'}'),
            label: Text(label),
            selected: _filter == c,
            onSelected: (_) => setState(() => _filter = c),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              chip(null, 'All'),
              for (final c in GivingCategory.values) chip(c, c.label),
            ]),
          ),
          Row(
            children: [
              FilterChip(
                key: const Key('filter-named'),
                label: const Text('Named givers only'),
                selected: _namedOnly,
                onSelected: (v) => setState(() => _namedOnly = v),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${shown.length} record${shown.length == 1 ? '' : 's'}'
                  ' · ZMW ${total.toStringAsFixed(2)}'
                  '${_filter == null ? '' : ' ${_filter!.label.toLowerCase()}'}',
                  key: const Key('filter-summary'),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(userRoleProvider).value?.canViewGiving != true) {
      return const Scaffold(
          body: Center(child: Text('Financial access required.')));
    }
    final canEdit = ref.watch(userRoleProvider).canManageGiving;
    // Start fetching the registered people now, so the list is already complete
    // when someone opens a window that needs it.
    if (canEdit) ref.listen(registeredAccountsProvider, (_, __) {});
    final recordsAsync = ref.watch(givingRecordsProvider);
    final totalThisMonth = ref.watch(givingTotalThisMonthProvider);
    final totalAllTime = ref.watch(givingTotalAllTimeProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Giving & Tithes'),
        actions: [
          IconButton(
            icon: const Icon(Icons.summarize_outlined),
            tooltip: 'Weekly Statement',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => const WeeklyStatementScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: 'Export data (CSV)',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const ExportScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.insert_chart_outlined),
            tooltip: 'Monthly & Yearly Summary',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => const PeriodSummaryScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.receipt_long_outlined),
            tooltip: 'Sunday Income Forms',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => const IncomeFormsListScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          recordsAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (error, stack) => const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Totals unavailable until records load.')),
            data: (records) => Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: _TotalCard(
                        label: 'This Month (ZMW)', value: totalThisMonth),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _TotalCard(
                        label: 'All Time (ZMW)', value: totalAllTime),
                  ),
                ],
              ),
            ),
          ),
          // The saved Sunday forms are what the finance officer entered; make them
          // easy to find rather than only behind a toolbar icon.
          Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ListTile(
              leading: const Icon(Icons.receipt_long_outlined, color: AppColors.blue),
              title: const Text('Sunday Income Forms'),
              subtitle: const Text('What was entered each Sunday, by whom'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (context) => const IncomeFormsListScreen()),
              ),
            ),
          ),
          Card(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ListTile(
              leading: const Icon(Icons.handshake_outlined, color: AppColors.blue),
              title: const Text('Pledges'),
              subtitle: const Text('Who has pledged, what is paid, what is overdue'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const PledgesScreen()),
              ),
            ),
          ),
          // Who gave what: pick a kind of giving to see each giver under it.
          recordsAsync.maybeWhen(
            data: (records) => _filterBar(records),
            orElse: () => const SizedBox.shrink(),
          ),
          Expanded(
            child: AsyncValueView<List<GivingRecord>>(
              value: recordsAsync,
              data: (all) {
                if (all.isEmpty) {
                  return const EmptyState(
                    icon: Icons.account_balance_wallet_outlined,
                    message:
                        'No giving records yet.\nRecorded contributions will appear here.',
                  );
                }
                final docs = _shown(all);
                if (docs.isEmpty) {
                  return const EmptyState(
                    icon: Icons.filter_alt_off_outlined,
                    message: 'Nothing recorded under this choice yet.',
                  );
                }
                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final record = docs[index];
                    final trailing = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (canEdit &&
                            record.memberUserId == null &&
                            record.denominationBreakdown == null)
                          IconButton(
                              icon: const Icon(Icons.link),
                              tooltip:
                                  'Link individual contribution to account',
                              onPressed: () => _linkContribution(record)),
                        if (record.category != null)
                          TagChip(
                            label: record.category!.label,
                            color: categoryColor(record.category!),
                          ),
                        if (canEdit)
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete, color: AppColors.primaryLight),
                            onPressed: () => _deleteGiving(record.id),
                          ),
                      ],
                    );

                    if (record.denominationBreakdown != null) {
                      final nonZero = record.denominationBreakdown!.entries
                          .where((e) => e.value > 0)
                          .toList();
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        clipBehavior: Clip.antiAlias,
                        child: ExpansionTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                AppColors.blue.withValues(alpha: 0.12),
                            child: const Icon(Icons.savings_outlined,
                                color: AppColors.blue),
                          ),
                          title: Text(record.memberName),
                          subtitle: Text(
                              '${record.currency} ${record.amount.toStringAsFixed(2)} • ${formatDate(record.date)}'),
                          trailing: trailing,
                          children: nonZero.map((e) {
                            final denom = zmwDenominations
                                .firstWhere((d) => d.key == e.key);
                            return ListTile(
                              dense: true,
                              title: Text('${denom.label} × ${e.value}'),
                              trailing: Text(formatZmw(denom.value * e.value)),
                            );
                          }).toList(),
                        ),
                      );
                    }

                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 6),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor:
                              AppColors.secondaryDark.withValues(alpha: 0.12),
                          child: const Icon(Icons.savings_outlined,
                              color: AppColors.secondaryDark),
                        ),
                        title: Text(record.memberName),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${record.currency} ${record.amount.toStringAsFixed(2)} • ${formatDate(record.date)}'),
                            // Who gave it, and who entered it, for everyone who may
                            // see giving (not just the amount).
                            Text(
                              key: Key('giver-${record.id}'),
                              record.memberUserId == null
                                  ? 'Not linked to an account'
                                  : 'Account: ${record.memberAccountLabel ?? 'linked to a member account'}',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.textSecondary),
                            ),
                            if ((record.recordedByName ?? '').isNotEmpty)
                              Text('Recorded by ${record.recordedByName}',
                                  key: Key('recorded-by-${record.id}'),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary)),
                          ],
                        ),
                        isThreeLine: true,
                        trailing: trailing,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      // Everyone who may enter a Sunday Income Form (Finance, Admin and the Pastor)
      // sees the same labelled button for it. Finance and Admin, who can also record
      // any other giving, have the smaller plus above it for that.
      floatingActionButton: _addButtons(canEdit),
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(
              left: BorderSide(color: AppColors.secondaryDark, width: 4)),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.savings_outlined,
                    size: 14, color: AppColors.secondaryDark),
                const SizedBox(width: 4),
                Text(label, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              formatZmw(value),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColors.secondaryDark,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
