import 'package:cloud_firestore/cloud_firestore.dart';

class Announcement {
  final String id;
  final String title;
  final String content;
  final String createdBy;
  final String targetAudience;
  final DateTime? createdAt;

  /// When the words were last corrected, or null if they never were.
  final DateTime? editedAt;

  const Announcement({
    required this.id,
    required this.title,
    required this.content,
    required this.createdBy,
    required this.targetAudience,
    this.createdAt,
    this.editedAt,
  });

  factory Announcement.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const {};
    return Announcement(
      id: doc.id,
      title: data['title'] as String? ?? 'No title',
      content: data['content'] as String? ?? '',
      createdBy: data['createdBy'] as String? ?? 'unknown',
      targetAudience: data['targetAudience'] as String? ?? 'all',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      editedAt: data['editedAt'] is Timestamp
          ? (data['editedAt'] as Timestamp).toDate()
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'title': title,
        'content': content,
        'createdBy': createdBy,
        'targetAudience': targetAudience,
        'createdAt': FieldValue.serverTimestamp(),
      };
}
