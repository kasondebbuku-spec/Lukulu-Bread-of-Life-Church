import 'package:cloud_firestore/cloud_firestore.dart';

import 'giving_record.dart';

/// The bank account members send tithes, offerings and pledges to.
///
/// It is typed into the app by the Admin and kept in the database, never written
/// in this program's code: the code is public, and the account can change.
class GivingDetails {
  const GivingDetails({
    required this.bankName,
    required this.accountName,
    required this.accountNumber,
    this.branch = '',
    this.note = '',
    this.updatedByName = '',
    this.updatedAt,
  });

  final String bankName;
  final String accountName;

  /// Digits only (see [cleanAccountNumber]).
  final String accountNumber;
  final String branch;

  /// Anything else the Admin wants members to know.
  final String note;
  final String updatedByName;
  final DateTime? updatedAt;

  static const bankMax = 60;
  static const nameMax = 120;
  static const noteMax = 500;

  /// A typed account number without its spaces and dashes, or null if what is
  /// left is not 6 to 20 digits.
  static String? cleanAccountNumber(String typed) {
    final digits = typed.replaceAll(RegExp(r'[\s\-]'), '');
    return RegExp(r'^[0-9]{6,20}$').hasMatch(digits) ? digits : null;
  }

  /// What to type as the payment's reference, so Finance can tell whose it is
  /// and what it is for.
  static String reference(String name, GivingCategory purpose) {
    final who = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    return '$who ${purpose.label}'.trim().toUpperCase();
  }

  factory GivingDetails.fromMap(Map<String, dynamic> data) {
    String text(String key) => data[key] is String ? data[key] as String : '';
    final at = data['updatedAt'];
    return GivingDetails(
      bankName: text('bankName'),
      accountName: text('accountName'),
      accountNumber: text('accountNumber'),
      branch: text('branch'),
      note: text('note'),
      updatedByName: text('updatedByName'),
      updatedAt: at is Timestamp ? at.toDate() : null,
    );
  }

  /// What is saved, apart from who saved it and when.
  Map<String, dynamic> toContentMap() => {
        'bankName': bankName,
        'accountName': accountName,
        'accountNumber': accountNumber,
        'branch': branch,
        'note': note,
      };

  /// One line for the activity log.
  String get summaryLine =>
      '$bankName, $accountName, account $accountNumber'
      '${branch.isEmpty ? '' : ', $branch'}';
}
