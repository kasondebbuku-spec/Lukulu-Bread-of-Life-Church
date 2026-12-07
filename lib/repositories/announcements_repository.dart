import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../core/push/alert_sender.dart';
import '../core/providers/user_role_provider.dart';
import '../core/repositories/firestore_repository.dart';
import '../models/announcement.dart';

class AnnouncementsRepository extends FirestoreRepository<Announcement> {
  AnnouncementsRepository(FirebaseFirestore firestore, {this.alerts})
      : super(firestore, FirestoreCollections.announcements);

  final AlertSender? alerts;

  @override
  Future<void> add(Announcement item) async {
    final id = await addAndGetId(item);
    alerts?.send(AlertType.announcement, id);
  }

  /// Corrects the title, words or audience of an announcement. Who posted it and
  /// when stay as they were, and nobody is alerted again: the new words simply
  /// show wherever the announcement is read.
  Future<void> change(
    String id, {
    required String title,
    required String content,
    required String targetAudience,
  }) =>
      col.doc(id).update({
        'title': title,
        'content': content,
        'targetAudience': targetAudience,
        'editedAt': FieldValue.serverTimestamp(),
      });

  /// Leaders (admin/secretariat/pastor) see everything; everyone else only
  /// sees 'all' audience posts — enforced server-side, not just cosmetically.
  /// Not named `watchAll` — that's the base class's no-arg method and this
  /// has an incompatible (role-filtered) signature, which Dart disallows
  /// as an override.
  Stream<List<Announcement>> watchAllForRole(UserAccess role) {
    Query<Map<String, dynamic>> query = col;
    if (!role.canPostAnnouncements) {
      query = query.where('targetAudience', isEqualTo: 'all');
    }
    return query
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(fromDoc).toList());
  }

  @override
  Announcement fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Announcement.fromDoc(doc);

  @override
  Map<String, dynamic> toMap(Announcement announcement) => announcement.toMap();
}
