import 'package:cloud_firestore/cloud_firestore.dart';

/// Whether members may choose who reads their prayer request.
///
/// Off for now: the church wants only the Pastor to read prayer requests, so the
/// choice is hidden and every request is Pastor-only. The choice itself is built
/// and tested; to turn it on, set this to true AND return true from
/// `prayerSharingOpen()` in firestore.rules (and deploy the rules first).
const prayerSharingChoiceEnabled = false;

/// Who may read a prayer request, chosen by the member who wrote it.
/// Mirrors `canSeePrayer` in firestore.rules -- keep in sync.
enum PrayerAudience {
  pastor('pastor', 'Pastor only', 'Only the Pastor (and you) can read this.'),
  pastorElders('pastor_elders', 'Pastor and Elders',
      'The Pastor and the Elders (and you) can read this.'),
  leaders('leaders', 'All leaders',
      'Pastor, Elders, Deacons, Deaconesses, Admin and Secretariat can read this.');

  const PrayerAudience(this.value, this.label, this.description);

  /// What is stored in the database.
  final String value;
  final String label;
  final String description;

  /// The most private choice, used when a member does not pick one.
  static const defaultForNew = PrayerAudience.pastor;

  /// A request written before members could choose has no audience. It was
  /// visible to every leader, so it keeps that meaning.
  static PrayerAudience fromValue(String? raw) => PrayerAudience.values
      .firstWhere((a) => a.value == raw, orElse: () => PrayerAudience.leaders);
}

/// Whom the Pastor has shared one request with, so they can pray. Only the Pastor
/// sets it, and only on a request whose author allowed sharing.
enum PrayerShare {
  elders('elders', 'Elders only', 'the Elders'),
  leaders('leaders', 'Leaders', 'the Elders, Deacons and Deaconesses');

  const PrayerShare(this.value, this.label, this.who);

  /// What is stored in the database.
  final String value;
  final String label;

  /// Who that is, in a sentence.
  final String who;

  static PrayerShare? fromValue(Object? raw) {
    for (final s in PrayerShare.values) {
      if (s.value == raw) return s;
    }
    return null;
  }
}

class PrayerRequest {
  final String id;
  final String userId;
  final String userName;
  final String request;
  final String status;
  final PrayerAudience audience;
  final DateTime? createdAt;

  /// The author allows the Pastor to share it. Off unless they tick the box.
  final bool mayShare;

  /// Whom the Pastor has shared it with (null: only the Pastor and the author).
  final PrayerShare? sharedWith;

  const PrayerRequest({
    required this.id,
    required this.userId,
    required this.userName,
    required this.request,
    required this.status,
    this.audience = PrayerAudience.defaultForNew,
    this.createdAt,
    this.mayShare = false,
    this.sharedWith,
  });

  bool get isAnswered => status == 'answered';

  factory PrayerRequest.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return PrayerRequest(
      id: doc.id,
      userId: data['userId'] as String? ?? '',
      userName: data['userName'] as String? ?? 'Anonymous',
      request: data['request'] as String? ?? '',
      status: data['status'] as String? ?? 'pending',
      audience: PrayerAudience.fromValue(data['audience'] as String?),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      mayShare: data['mayShare'] == true,
      sharedWith: data['mayShare'] == true
          ? PrayerShare.fromValue(data['sharedWith'])
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'userName': userName,
        'request': request,
        'status': status,
        'audience': audience.value,
        'mayShare': mayShare,
        'createdAt': FieldValue.serverTimestamp(),
      };

  /// Newest first; a request still waiting for its server timestamp is newest.
  static int newestFirst(PrayerRequest a, PrayerRequest b) {
    final x = a.createdAt, y = b.createdAt;
    if (x == null && y == null) return 0;
    if (x == null) return -1;
    if (y == null) return 1;
    return y.compareTo(x);
  }

  /// One list from several query results: each request once, newest first.
  static List<PrayerRequest> mergeNewestFirst(
      Iterable<List<PrayerRequest>> lists) {
    final byId = <String, PrayerRequest>{};
    for (final list in lists) {
      for (final request in list) {
        byId[request.id] = request;
      }
    }
    return byId.values.toList()..sort(newestFirst);
  }
}
