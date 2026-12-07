import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../core/repositories/firestore_repository.dart';
import '../models/service_report.dart';

class ServiceReportRepository extends FirestoreRepository<ServiceReport> {
  ServiceReportRepository(FirebaseFirestore firestore)
      : _firestore = firestore,
        super(firestore, FirestoreCollections.serviceReports);

  final FirebaseFirestore _firestore;

  /// The copy of a special service's report that everyone may read, without the
  /// money (see [ServiceReport.toSharedMap]). It is written, changed and removed
  /// in the same step as the report itself, so the two cannot drift apart.
  CollectionReference<Map<String, dynamic>> get _shared =>
      _firestore.collection(FirestoreCollections.serviceReportsShared);

  @override
  ServiceReport fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      ServiceReport.fromDoc(doc);

  @override
  Map<String, dynamic> toMap(ServiceReport report) => report.toMap();

  /// Newest service first.
  @override
  Stream<List<ServiceReport>> watchAll() => col
      .orderBy('date', descending: true)
      .snapshots()
      .map((s) => s.docs.map(ServiceReport.fromDoc).toList());

  @override
  Future<void> add(ServiceReport item) async {
    final ref = col.doc();
    final batch = _firestore.batch();
    batch.set(ref, toMap(item));
    if (item.isSpecial) batch.set(_shared.doc(ref.id), item.toSharedMap());
    await batch.commit();
  }

  /// Rewrites what was filled in, keeping who first entered it and when. A
  /// signature that was not redrawn stays as it was. A report that is (or
  /// becomes) a special service is shared; one that stops being special is not.
  @override
  Future<void> update(String id, ServiceReport report) async {
    final batch = _firestore.batch();
    batch.update(col.doc(id), {
      ...report.toContentMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (report.isSpecial) {
      batch.set(_shared.doc(id), report.toSharedMap());
    } else {
      batch.delete(_shared.doc(id));
    }
    await batch.commit();
  }

  /// Deletes the report and its shared copy together.
  @override
  Future<void> delete(String id) async {
    final batch = _firestore.batch();
    batch.delete(col.doc(id));
    batch.delete(_shared.doc(id));
    await batch.commit();
  }

  /// Special services' reports for everyone, newest first.
  Stream<List<ServiceReport>> watchShared() => _shared
      .orderBy('date', descending: true)
      .snapshots()
      .map((s) => s.docs.map(ServiceReport.fromDoc).toList());

  /// Shares the special services' reports that were saved before sharing existed
  /// (or whose copy is missing). Returns how many it shared.
  Future<int> publishMissingShared(List<ServiceReport> reports) async {
    final have = (await _shared.get()).docs.map((d) => d.id).toSet();
    final missing = [
      for (final r in reports)
        if (r.isSpecial && r.id.isNotEmpty && !have.contains(r.id)) r,
    ];
    if (missing.isEmpty) return 0;
    final batch = _firestore.batch();
    for (final r in missing) {
      batch.set(_shared.doc(r.id), r.toSharedMap());
    }
    await batch.commit();
    return missing.length;
  }
}
