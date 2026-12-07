/// Central registry of Firestore collection paths — single source of truth
/// for both repositories and security-rule documentation.
abstract final class FirestoreCollections {
  static const users = 'users';
  static const members = 'members';
  static const giving = 'giving';
  static const incomeForms = 'income_forms';
  static const attendance = 'attendance';
  static const events = 'events';
  static const eventPictures = 'event_pictures';
  static const announcements = 'announcements';
  static const prayerRequests = 'prayer_requests';
  static const pledges = 'pledges';
  static const leaders = 'leaders';
  static const leaderContacts = 'leader_contacts';
  static const leaderNumbers = 'leader_numbers';
  static const profilePictures = 'profile_pictures';
  static const ministryReports = 'ministry_reports';
  static const serviceReports = 'service_reports';
  static const serviceReportsShared = 'service_reports_shared';
  static const auditLog = 'audit_log';
  static const churchSettings = 'church_settings';
}
