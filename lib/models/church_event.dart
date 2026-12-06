import 'package:cloud_firestore/cloud_firestore.dart';

class ChurchEvent {
  final String id;
  final String title;
  final DateTime date;
  final String location;

  /// When it was posted (null while a new one is still being saved).
  final DateTime? createdAt;

  /// A link to register for the event or to record attendance, such as a Google
  /// Form. Empty when the event has none.
  final String registerLink;

  /// Whether a picture (a poster or flyer) was added. The picture itself is kept
  /// apart from the event, so listing events never has to load it.
  final bool hasPicture;

  /// The account that added it, so that a leader can change or delete their own
  /// events. Empty on events added before this was recorded.
  final String createdByUid;

  const ChurchEvent({
    required this.id,
    required this.title,
    required this.date,
    required this.location,
    this.createdAt,
    this.registerLink = '',
    this.hasPicture = false,
    this.createdByUid = '',
  });

  static const registerLinkMax = 500;

  /// What was typed as a link, made ready to save: spaces trimmed, `https://`
  /// added if it was left off. Null if it is not a usable web link. Only secure
  /// (`https`) links are accepted, because people are sent to them.
  static String? cleanRegisterLink(String typed) {
    var text = typed.trim();
    if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.scheme != 'https' ||
        !uri.host.contains('.') ||
        text.length > registerLinkMax) {
      return null;
    }
    return text;
  }

  factory ChurchEvent.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    final rawDate = data['date'];
    final date = rawDate is Timestamp
        ? rawDate.toDate()
        : DateTime.tryParse(rawDate?.toString() ?? '') ?? DateTime.now();
    final link = data['registerLink'];
    return ChurchEvent(
      id: doc.id,
      title: data['title'] as String? ?? 'No title',
      date: date,
      location: data['location'] as String? ?? '',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      // Read back only if it is still a safe link.
      registerLink:
          link is String && cleanRegisterLink(link) == link ? link : '',
      hasPicture: data['hasPicture'] == true,
      createdByUid:
          data['createdByUid'] is String ? data['createdByUid'] as String : '',
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'date': Timestamp.fromDate(date),
        'location': location,
        'createdAt': FieldValue.serverTimestamp(),
        if (registerLink.isNotEmpty) 'registerLink': registerLink,
        if (hasPicture) 'hasPicture': true,
        if (createdByUid.isNotEmpty) 'createdByUid': createdByUid,
      };
}
