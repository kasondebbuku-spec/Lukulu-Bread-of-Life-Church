import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../core/push/alert_sender.dart';
import '../core/repositories/firestore_repository.dart';
import '../core/utils/currency_format.dart';
import '../core/utils/date_format.dart';
import '../models/attendance_record.dart';
import '../models/audit_entry.dart';
import '../models/giving_record.dart';
import '../models/sunday_income_form.dart';

class IncomeFormRepository extends FirestoreRepository<SundayIncomeForm> {
  IncomeFormRepository(this._firestore, {this.alerts})
      : super(_firestore, FirestoreCollections.incomeForms);

  final FirebaseFirestore _firestore;
  final AlertSender? alerts;

  @override
  SundayIncomeForm fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      SundayIncomeForm.fromDoc(doc);

  @override
  Map<String, dynamic> toMap(SundayIncomeForm form) => form.toMap();

  CollectionReference<Map<String, dynamic>> get _giving =>
      _firestore.collection(FirestoreCollections.giving);
  CollectionReference<Map<String, dynamic>> get _attendance =>
      _firestore.collection(FirestoreCollections.attendance);

  static String givingRecordId(String formId, GivingCategory category) =>
      '${formId}_${category.name}';
  static String attendanceRecordId(String formId) => '${formId}_attendance';

  CollectionReference<Map<String, dynamic>> get _auditLog =>
      _firestore.collection(FirestoreCollections.auditLog);

  static String _summary(SundayIncomeForm form) =>
      '${formatDate(form.date)} - ${form.service.label} service';

  /// Adds an activity-log entry to [batch], so the change and its record are
  /// committed together or not at all.
  void _writeAudit(
    WriteBatch batch, {
    required AuditAction action,
    required String formId,
    required SundayIncomeForm form,
    required String detail,
    required AuditActor actor,
  }) {
    batch.set(
      _auditLog.doc(),
      AuditEntry.newEntry(
        action: action,
        entity: 'income_form',
        entityId: formId,
        summary: _summary(form),
        detail: detail,
        actor: actor,
      ),
    );
  }

  /// Adds the writes for the records derived from [form] to [batch]: one
  /// [GivingRecord] per non-empty category (empty ones are removed, in case an
  /// edit cleared them) and one [AttendanceRecord]. Ids are keyed on [formId]
  /// so a later edit or delete addresses exactly these documents.
  void _writeCascade(
    WriteBatch batch,
    String formId,
    SundayIncomeForm form,
    Map<String, double> valuesByKey,
  ) {
    for (final entry in form.categoryBlocks.entries) {
      final ref = _giving.doc(givingRecordId(formId, entry.key));
      final amount = entry.value.amount(valuesByKey);
      if (amount <= 0) {
        batch.delete(ref);
        continue;
      }
      batch.set(
        ref,
        GivingRecord(
          id: '',
          memberName: '${entry.key.label} (${form.service.name} service)',
          amount: amount,
          date: form.date,
          category: entry.key,
          denominationBreakdown: entry.value.denominationBreakdown,
        ).toMap()
          ..['incomeFormId'] = formId,
      );
    }

    batch.set(
      _attendance.doc(attendanceRecordId(formId)),
      AttendanceRecord(
        id: '',
        date: form.date,
        count: form.attendanceTotal,
        newVisitors: 0,
        men: form.men,
        women: form.women,
        children: form.children,
      ).toMap()
        ..['incomeFormId'] = formId,
    );
  }

  /// Saves the form, then cascades into giving and attendance records -- all in
  /// a single atomic Firestore batch so partial writes cannot occur.
  Future<String> saveAndCascade(
    SundayIncomeForm form,
    Map<String, double> valuesByKey, {
    required AuditActor actor,
  }) async {
    final batch = _firestore.batch();
    final formRef = col.doc();
    batch.set(formRef, form.toMap());
    _writeCascade(batch, formRef.id, form, valuesByKey);
    _writeAudit(
      batch,
      action: AuditAction.create,
      formId: formRef.id,
      form: form,
      detail: 'Total ${formatZmw(form.grandTotal(valuesByKey))}',
      actor: actor,
    );
    await batch.commit();
    alerts?.send(AlertType.incomeForm, formRef.id);
    if (asksToSign(form, null)) {
      alerts?.send(AlertType.signRequest, formRef.id);
    }
    return formRef.id;
  }

  /// Rewrites an existing form and the records derived from it atomically.
  /// Only valid for forms whose records are keyed by id ([SundayIncomeForm.canEdit]).
  ///
  /// [clearedSignatures] are signatures removed because the figures changed after
  /// they were given: they are deleted from the saved form (a plain merge would
  /// keep them) and named in the activity log.
  Future<void> updateAndCascade(
    SundayIncomeForm form,
    Map<String, double> valuesByKey, {
    required SundayIncomeForm previous,
    required AuditActor actor,
    Set<SignOffRole> clearedSignatures = const {},
  }) async {
    if (!form.canEdit) {
      throw StateError('This form predates editing and cannot be changed.');
    }
    final batch = _firestore.batch();
    final fields = form.toMap()
      ..remove('createdAt')
      ..['updatedAt'] = FieldValue.serverTimestamp();
    for (final role in clearedSignatures) {
      fields['${role.field}Signature'] = FieldValue.delete();
    }
    batch.set(col.doc(form.id), fields, SetOptions(merge: true));
    _writeCascade(batch, form.id, form, valuesByKey);
    final before = previous.grandTotal(valuesByKey);
    final after = form.grandTotal(valuesByKey);
    _writeAudit(
      batch,
      action: AuditAction.update,
      formId: form.id,
      form: form,
      detail: (before == after
              ? 'Total unchanged at ${formatZmw(after)}'
              : 'Total ${formatZmw(before)} -> ${formatZmw(after)}') +
          (clearedSignatures.isEmpty
              ? ''
              : '\nSignatures removed because the figures changed: '
                  '${[for (final r in SignOffRole.values) if (clearedSignatures.contains(r)) r.label].join(', ')}'),
      actor: actor,
    );
    await batch.commit();
    if (asksToSign(form, previous)) {
      alerts?.send(AlertType.signRequest, form.id);
    }
    if (clearedSignatures.isNotEmpty) {
      alerts?.send(AlertType.incomeFormChanged, form.id);
    }
  }

  /// Whether saving [form] (over [previous], when it is an edit) leaves someone
  /// linked with a line to sign who did not have one before: newly linked, or
  /// their signature was removed because the figures changed. Those people are
  /// alerted; someone already waiting is not alerted again for every edit.
  static bool asksToSign(SundayIncomeForm form, SundayIncomeForm? previous) =>
      form.linkedAwaiting
          .difference(previous?.linkedAwaiting ?? const <String>{})
          .isNotEmpty;

  /// The forms whose [role] line is linked to [uid]. A linked person may read
  /// only these (see firestore.rules), so the query names the line.
  Stream<List<SundayIncomeForm>> watchLinkedTo(String uid, SignOffRole role) => col
      .where('${role.field}Uid', isEqualTo: uid)
      .snapshots()
      .map((s) => s.docs.map(SundayIncomeForm.fromDoc).toList());

  /// Adds one person's signature to a form that was saved without it. Only that
  /// signature and name are written, and a signature already on the form is
  /// never replaced. Needs a connection, so two people cannot sign over each
  /// other.
  Future<void> sign(
    SundayIncomeForm form,
    SignOffRole role, {
    required String name,
    required Uint8List signature,
    required AuditActor actor,
    bool writeName = true,
  }) async {
    final formRef = col.doc(form.id);
    final signatureField = '${role.field}Signature';
    // Why nothing was written. It is thrown afterwards: an error thrown inside a
    // transaction reaches the web app without its message.
    String? refusal;
    await _firestore.runTransaction((transaction) async {
      refusal = null;
      final current = await transaction.get(formRef);
      if (!current.exists) {
        refusal = 'This form has been deleted.';
        return;
      }
      final saved = current.data()?[signatureField];
      if (saved is String && saved.isNotEmpty) {
        refusal = '${role.label} has already been signed.';
        return;
      }
      transaction.update(formRef, {
        // Someone signing their own linked line signs under the name already on
        // the form; only Finance can change the names.
        if (writeName) role.field: name,
        signatureField: base64Encode(signature),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(
        _auditLog.doc(),
        AuditEntry.newEntry(
          action: AuditAction.update,
          entity: 'income_form',
          entityId: form.id,
          summary: _summary(form),
          detail: '${role.label} signed: $name',
          actor: actor,
        ),
      );
    });
    if (refusal != null) throw StateError(refusal!);
  }

  /// Deletes the form together with the giving and attendance records it created.
  Future<void> deleteAndCascade(
    SundayIncomeForm form,
    Map<String, double> valuesByKey, {
    required AuditActor actor,
  }) async {
    if (!form.canEdit) {
      throw StateError('This form predates editing and cannot be deleted here.');
    }
    final batch = _firestore.batch();
    for (final category in GivingCategory.values) {
      batch.delete(_giving.doc(givingRecordId(form.id, category)));
    }
    batch.delete(_attendance.doc(attendanceRecordId(form.id)));
    batch.delete(col.doc(form.id));
    _writeAudit(
      batch,
      action: AuditAction.delete,
      formId: form.id,
      form: form,
      detail: 'Total was ${formatZmw(form.grandTotal(valuesByKey))}',
      actor: actor,
    );
    await batch.commit();
  }
}
