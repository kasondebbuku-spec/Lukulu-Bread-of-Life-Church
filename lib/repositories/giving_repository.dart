import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../core/push/alert_sender.dart';
import '../core/repositories/firestore_repository.dart';
import '../models/giving_record.dart';

class GivingRepository extends FirestoreRepository<GivingRecord> {
  GivingRepository(FirebaseFirestore firestore, {this.alerts})
      : super(firestore, FirestoreCollections.giving);

  /// Tells a member when giving is recorded in their name (the kind of giving
  /// and the date, never the amount). Giving with no member linked tells nobody.
  final AlertSender? alerts;

  @override
  Future<void> add(GivingRecord item) async {
    final ref = await col.add(toMap(item));
    if (item.memberUserId != null && item.memberUserId!.isNotEmpty) {
      alerts?.send(AlertType.givingRecorded, ref.id);
    }
  }

  @override
  Future<String> addAndGetId(GivingRecord item) async {
    final ref = await col.add(toMap(item));
    if (item.memberUserId != null && item.memberUserId!.isNotEmpty) {
      alerts?.send(AlertType.givingRecorded, ref.id);
    }
    return ref.id;
  }

  @override
  GivingRecord fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      GivingRecord.fromDoc(doc);

  @override
  Map<String, dynamic> toMap(GivingRecord record) => record.toMap();

  Stream<List<GivingRecord>> watchForMember(String uid) =>
      col.where('memberUserId', isEqualTo: uid).snapshots().map((snapshot) {
        final records = snapshot.docs.map(fromDoc).toList();
        records.sort((a, b) => b.date.compareTo(a.date));
        return records;
      });
}
