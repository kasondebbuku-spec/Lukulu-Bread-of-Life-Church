import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../models/monthly_theme.dart';

/// The one record of the theme shown on Home.
class MonthlyThemeRepository {
  MonthlyThemeRepository(this._firestore);

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> get _doc => _firestore
      .collection(FirestoreCollections.churchSettings)
      .doc('monthly_theme');

  /// Null until a theme has been entered.
  Stream<MonthlyTheme?> watch() => _doc.snapshots().map((snapshot) {
        final data = snapshot.data();
        return data == null ? null : MonthlyTheme.fromMap(data);
      });

  /// The Pastor, the Secretariat or the Admin (see firestore.rules).
  Future<void> save(MonthlyTheme theme,
          {required String uid, required String name}) =>
      _doc.set({
        ...theme.toContentMap(),
        'updatedByUid': uid,
        'updatedByName': name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
}
