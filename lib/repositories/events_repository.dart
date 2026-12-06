import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/firestore_collections.dart';
import '../core/push/alert_sender.dart';
import '../core/repositories/firestore_repository.dart';
import '../models/church_event.dart';

class EventsRepository extends FirestoreRepository<ChurchEvent> {
  EventsRepository(FirebaseFirestore firestore, {this.alerts})
      : _firestore = firestore,
        super(firestore, FirestoreCollections.events);

  final FirebaseFirestore _firestore;
  final AlertSender? alerts;

  /// The most a picture may hold once shrunk, so that it fits in one record.
  static const pictureMaxBytes = 500 * 1000;

  CollectionReference<Map<String, dynamic>> get _pictures =>
      _firestore.collection(FirestoreCollections.eventPictures);

  /// Soonest event first — this screen is "Upcoming Events", not a feed of
  /// most-recently-added events, so it sorts by the event's own date.
  @override
  Stream<List<ChurchEvent>> watchAll() => col
      .orderBy('date')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(fromDoc).toList());

  @override
  ChurchEvent fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      ChurchEvent.fromDoc(doc);

  @override
  Map<String, dynamic> toMap(ChurchEvent event) => event.toMap();

  Map<String, dynamic> _pictureRecord(Uint8List jpeg) => {
        'data': base64Encode(jpeg),
        'contentType': 'image/jpeg',
        'updatedAt': FieldValue.serverTimestamp(),
      };

  @override
  Future<void> add(ChurchEvent item) => addWithPicture(item);

  /// Adds the event, with its [picture] (a JPEG) if there is one, in one step so
  /// that neither exists without the other.
  Future<void> addWithPicture(ChurchEvent event, {Uint8List? picture}) async {
    final ref = col.doc();
    final batch = _firestore.batch();
    batch.set(
        ref,
        ChurchEvent(
          id: '',
          title: event.title,
          date: event.date,
          location: event.location,
          registerLink: event.registerLink,
          hasPicture: picture != null,
          createdByUid: event.createdByUid,
        ).toMap());
    if (picture != null) batch.set(_pictures.doc(ref.id), _pictureRecord(picture));
    await batch.commit();
    alerts?.send(AlertType.event, ref.id);
  }

  /// Changes an event. A new [picture] replaces the old one; [removePicture]
  /// takes it away; otherwise the picture is left as it is.
  Future<void> change(
    String id,
    ChurchEvent event, {
    Uint8List? picture,
    bool removePicture = false,
  }) async {
    final batch = _firestore.batch();
    batch.update(col.doc(id), {
      'title': event.title,
      'date': Timestamp.fromDate(event.date),
      'location': event.location,
      'registerLink':
          event.registerLink.isEmpty ? FieldValue.delete() : event.registerLink,
      if (picture != null) 'hasPicture': true,
      if (removePicture && picture == null) 'hasPicture': FieldValue.delete(),
    });
    if (picture != null) {
      batch.set(_pictures.doc(id), _pictureRecord(picture));
    } else if (removePicture) {
      batch.delete(_pictures.doc(id));
    }
    await batch.commit();
  }

  /// Deletes the event and its picture together.
  @override
  Future<void> delete(String id) async {
    final batch = _firestore.batch();
    batch.delete(col.doc(id));
    batch.delete(_pictures.doc(id));
    await batch.commit();
  }

  /// The event's picture, or null if it has none or it cannot be read.
  Future<Uint8List?> picture(String id) async {
    final data = (await _pictures.doc(id).get()).data();
    final text = data?['data'];
    if (text is! String) return null;
    try {
      return base64Decode(text);
    } catch (_) {
      return null;
    }
  }
}
