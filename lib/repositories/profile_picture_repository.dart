import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';

/// A member's profile photo, so the church knows who is who. There is no file
/// storage on the free plan, so the photo is kept as a small JPEG in a record of
/// its own (`profile_pictures/{uid}`). Only the member can put one up or take it
/// down; only they and those who keep the Members Directory can see it.
class ProfilePictureRepository {
  ProfilePictureRepository(this._firestore);

  final FirebaseFirestore _firestore;

  /// The most a photo may hold once shrunk.
  static const maxBytes = 150 * 1000;

  /// The longest side of a shrunk photo.
  static const maxSide = 320;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _firestore.collection(FirestoreCollections.profilePictures).doc(uid);

  /// The photo, or null if there is none or it cannot be read.
  Future<Uint8List?> get(String uid) async {
    final data = (await _doc(uid).get()).data();
    final raw = data?['data'];
    if (raw is! String || raw.isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String uid, Uint8List jpeg) => _doc(uid).set({
        'data': base64Encode(jpeg),
        'contentType': 'image/jpeg',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> remove(String uid) => _doc(uid).delete();
}
