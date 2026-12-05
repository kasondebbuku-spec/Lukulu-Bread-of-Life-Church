import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../core/push/alert_sender.dart';
import '../core/repositories/firestore_repository.dart';
import '../models/pledge.dart';

class PledgeRepository extends FirestoreRepository<Pledge> {
  PledgeRepository(FirebaseFirestore firestore, {this.alerts})
      : super(firestore, FirestoreCollections.pledges);

  /// Tells Finance, Financial Oversight, the Pastor and the Admin when a pledge
  /// is made, changed or cancelled (who and when, never the amount).
  final AlertSender? alerts;

  @override
  Future<void> add(Pledge item) async {
    final ref = await col.add(toMap(item));
    alerts?.send(AlertType.pledgeMade, ref.id);
  }

  @override
  Pledge fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) => Pledge.fromDoc(doc);

  @override
  Map<String, dynamic> toMap(Pledge pledge) => pledge.toMap();

  static List<Pledge> _sorted(QuerySnapshot<Map<String, dynamic>> s) =>
      s.docs.map(Pledge.fromDoc).toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

  /// One member's own pledges, soonest due first.
  Stream<List<Pledge>> watchForUser(String uid) =>
      col.where('userId', isEqualTo: uid).snapshots().map(_sorted);

  /// Everyone's pledges (for those who may see giving), soonest due first.
  Stream<List<Pledge>> watchEveryone() => col.snapshots().map(_sorted);

  /// Changes the amount, due date or note. Who it is for and when it was made
  /// cannot change.
  Future<void> change(String id,
      {required double amount,
      required DateTime dueDate,
      required String note}) async {
    await col.doc(id).update({
      'amount': amount,
      'dueDate': Timestamp.fromDate(dueDate),
      'note': note,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    alerts?.send(AlertType.pledgeChanged, id);
  }

  /// Replaces the payments recorded on an unregistered person's pledge.
  Future<void> setPayments(String id, List<PledgePayment> payments) =>
      col.doc(id).update({'payments': [for (final x in payments) x.toMap()]});

  Future<void> cancel(String id) async {
    await col.doc(id).update(
        {'status': 'cancelled', 'updatedAt': FieldValue.serverTimestamp()});
    alerts?.send(AlertType.pledgeChanged, id);
  }
}
