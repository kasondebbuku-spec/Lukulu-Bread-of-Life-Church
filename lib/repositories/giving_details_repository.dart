import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../models/audit_entry.dart';
import '../models/giving_details.dart';

/// The one record of where to send tithes, offerings and pledges.
class GivingDetailsRepository {
  GivingDetailsRepository(this._firestore);

  final FirebaseFirestore _firestore;

  static const documentId = 'giving_details';

  /// The `entity` of this record's activity-log entries.
  static const auditEntity = 'giving_details';

  DocumentReference<Map<String, dynamic>> get _doc => _firestore
      .collection(FirestoreCollections.churchSettings)
      .doc(documentId);

  /// Null until the Admin has added the details.
  Stream<GivingDetails?> watch() => _doc.snapshots().map((snapshot) {
        final data = snapshot.data();
        return data == null ? null : GivingDetails.fromMap(data);
      });

  /// Saves [details] and writes what changed to the activity log, in one batch
  /// so neither happens without the other. Only the Admin is allowed (see
  /// firestore.rules).
  Future<void> save(
    GivingDetails details, {
    required GivingDetails? previous,
    required AuditActor actor,
  }) async {
    final batch = _firestore.batch();
    batch.set(_doc, {
      ...details.toContentMap(),
      'updatedByUid': actor.uid,
      'updatedByName': actor.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(
      _firestore.collection(FirestoreCollections.auditLog).doc(),
      AuditEntry.newEntry(
        action: previous == null ? AuditAction.create : AuditAction.update,
        entity: auditEntity,
        entityId: documentId,
        summary: 'Giving account',
        detail: previous == null
            ? 'Added: ${details.summaryLine}'
            : 'Was: ${previous.summaryLine}\nNow: ${details.summaryLine}',
        actor: actor,
      ),
    );
    await batch.commit();
  }
}
