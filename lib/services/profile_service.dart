import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/constants/firestore_collections.dart';
import 'leader_directory_service.dart';

const profileNameMaxLength = 100;

/// A person changing their own details: their name and contact phone number.
///
/// The contact number is only for reaching them. It is **not** the number a phone
/// account logs in with, which cannot be changed here.
class ProfileService {
  ProfileService(this._firestore, [this._auth]);

  final FirebaseFirestore _firestore;
  final FirebaseAuth? _auth;

  /// Saves [name] and [phone] (digits with the country code, or null to remove
  /// it). A leader who is listed in the directory has their entry there updated
  /// at the same time, so others see the new details straight away.
  Future<void> save({
    required String uid,
    required String name,
    required String? phone,
  }) async {
    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    final before = (await userRef.get()).data();
    final after = {
      ...?before,
      'name': name,
      'phone': phone ?? '',
    };

    final batch = _firestore.batch();
    batch.update(userRef, {
      'name': name,
      'phone': phone ?? FieldValue.delete(),
    });

    // What the directory should show for this person now (null: not a leader).
    final published = LeaderDirectoryService.project(after);
    if (published != null) {
      final leaderRef =
          _firestore.collection(FirestoreCollections.leaders).doc(uid);
      // Only the Admin can add someone to the directory; a leader already listed
      // may keep their own name up to date.
      if ((await leaderRef.get()).exists) {
        batch.update(leaderRef,
            {'name': name, 'updatedAt': FieldValue.serverTimestamp()});
      }
      final contactRef =
          _firestore.collection(FirestoreCollections.leaderContacts).doc(uid);
      if (published.contact.length > 1) {
        batch.set(contactRef, published.contact);
      } else {
        batch.delete(contactRef);
      }
      // The number members can see: kept in step, and gone if the number is.
      final numberRef =
          _firestore.collection(FirestoreCollections.leaderNumbers).doc(uid);
      if (published.number != null) {
        batch.set(numberRef, published.number!);
      } else {
        batch.delete(numberRef);
      }
    }
    await batch.commit();

    try {
      await _auth?.currentUser?.updateDisplayName(name);
    } catch (_) {
      // The profile is saved; the sign-in record's copy of the name is a fallback.
    }
  }
}
