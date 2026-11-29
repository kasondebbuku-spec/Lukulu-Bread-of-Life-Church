import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/user_role_provider.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/confirm_delete_dialog.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../models/attendance_record.dart';
import '../../../repositories/repository_providers.dart';
import '../attendance_matching.dart';
import '../../../core/theme/app_theme.dart';

class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final _formKey = GlobalKey<FormState>();
  final _menController = TextEditingController();
  final _womenController = TextEditingController();
  final _childrenController = TextEditingController();
  final _newVisitorsController = TextEditingController();
  DateTime _selectedDate = DateTime.now();

  @override
  void dispose() {
    _menController.dispose();
    _womenController.dispose();
    _childrenController.dispose();
    _newVisitorsController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(StateSetter setDialogState) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setDialogState(() => _selectedDate = picked);
    }
  }

  Future<void> _addAttendance() async {
    if (!_formKey.currentState!.validate()) return;

    final men = int.parse(_menController.text.trim());
    final women = int.parse(_womenController.text.trim());
    final children = int.parse(_childrenController.text.trim());

    final record = AttendanceRecord(
      id: '',
      date: _selectedDate,
      count: men + women + children,
      newVisitors: int.parse(_newVisitorsController.text.trim()),
      men: men,
      women: women,
      children: children,
    );
    await ref.read(attendanceRepositoryProvider).add(record);

    if (!mounted) return;
    _menController.clear();
    _womenController.clear();
    _childrenController.clear();
    _newVisitorsController.clear();
    _selectedDate = DateTime.now();
    Navigator.pop(context);
  }

  void _showAddDialog() {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add Attendance Record'),
          content: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(formatDate(_selectedDate)),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: () => _pickDate(setDialogState),
                  ),
                  TextFormField(
                    controller: _menController,
                    decoration: const InputDecoration(labelText: 'Men'),
                    keyboardType: TextInputType.number,
                    validator: (val) =>
                        int.tryParse((val ?? '').trim()) == null ? 'Enter a number' : null,
                  ),
                  TextFormField(
                    controller: _womenController,
                    decoration: const InputDecoration(labelText: 'Women'),
                    keyboardType: TextInputType.number,
                    validator: (val) =>
                        int.tryParse((val ?? '').trim()) == null ? 'Enter a number' : null,
                  ),
                  TextFormField(
                    controller: _childrenController,
                    decoration: const InputDecoration(labelText: 'Children'),
                    keyboardType: TextInputType.number,
                    validator: (val) =>
                        int.tryParse((val ?? '').trim()) == null ? 'Enter a number' : null,
                  ),
                  TextFormField(
                    controller: _newVisitorsController,
                    decoration: const InputDecoration(labelText: 'New Visitors'),
                    keyboardType: TextInputType.number,
                    validator: (val) =>
                        int.tryParse((val ?? '').trim()) == null ? 'Enter a number' : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            ElevatedButton(onPressed: _addAttendance, child: const Text('Save')),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteAttendance(String docId) async {
    if (!await confirmDelete(context, itemLabel: 'attendance record')) return;
    await ref.read(attendanceRepositoryProvider).delete(docId);
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(userRoleProvider).maybeWhen(
          data: (role) => role.canManageAttendance,
          orElse: () => false,
        );
    final recordsAsync = ref.watch(attendanceRecordsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Attendance Tracker')),
      body: recordsAsync.when(
        data: (docs) {
          if (docs.isEmpty) {
            return const EmptyState(
              icon: Icons.how_to_reg_outlined,
              message: 'No attendance records yet.\nLog a service to get started.',
            );
          }
          final lines = attendanceLines(docs);
          return ListView.builder(
            itemCount: lines.length,
            itemBuilder: (context, index) {
              final line = lines[index];
              final record = line.record;
              final breakdown = record.men != null &&
                      record.women != null &&
                      record.children != null
                  ? 'Men ${record.men}, Women ${record.women}, Children ${record.children}'
                  : null;
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.how_to_reg)),
                  title: Text(formatDate(record.date)),
                  subtitle: Text([
                    // A form does not count new visitors, so none is shown for it.
                    record.fromIncomeForm
                        ? 'Attended: ${record.count}'
                        : 'Attended: ${record.count}  •  New: ${record.newVisitors}',
                    if (breakdown != null) breakdown,
                    if (record.fromIncomeForm) 'From a Sunday Income Form',
                    if (line.alsoOnIncomeForm)
                      'Also on the Sunday Income Form',
                    if (line.differsOnSameDay)
                      'This date has a different count too. If they are one service, check which is right.',
                  ].join('\n')),
                  trailing: canEdit
                      ? IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete, color: AppColors.primaryLight),
                          onPressed: () => _deleteAttendance(record.id))
                      : null,
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(child: Text('Error: $error')),
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton(
              onPressed: _showAddDialog, child: const Icon(Icons.add))
          : null,
    );
  }
}
