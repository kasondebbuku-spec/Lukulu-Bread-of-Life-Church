import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';

void main() {
  test('Malformed roles cannot restore legacy privileges', () {
    expect(UserAccess.fromData({'role': 'admin', 'roles': 'admin'}).isAdmin, isFalse);
  });
  test('Legacy finance profiles retain access', () {
    expect(UserAccess.fromData({'role': 'finance'}).canManageGiving, isTrue);
  });
  test('Finance and leadership combine without granting administration', () {
    final access = UserAccess.fromData({
      'roles': ['finance', 'elder']
    });
    expect(access.canManageGiving, isTrue);
    expect(access.canManageAttendance, isTrue);
    expect(access.isAdmin, isFalse);
    expect(access.canManageMembers, isFalse);
  });
  test('Hospitality can register directory members but cannot view finances',
      () {
    final access = UserAccess.fromData({
      'roles': ['hospitality']
    });
    expect(access.canManageMembers, isTrue);
    expect(access.canViewGiving, isFalse);
  });
  test('Oversight is read only', () {
    final access = UserAccess.fromData({
      'roles': ['oversight']
    });
    expect(access.canViewGiving, isTrue);
    expect(access.canManageGiving, isFalse);
  });
  test('Roles array overrides legacy permissions, including revocation', () {
    final access = UserAccess.fromData({
      'role': 'admin',
      'roles': ['member']
    });
    expect(access.isAdmin, isFalse);
    expect(access.canViewGiving, isFalse);
  });
  test('The pastor can read finances and run the directory and events, not edit money',
      () {
    final access = UserAccess.fromData({
      'roles': ['pastor']
    });
    expect(access.canViewGiving, isTrue);
    expect(access.canManageGiving, isFalse);
    expect(access.canManageMembers, isTrue);
    expect(access.canManageEvents, isTrue);
    expect(access.isAdmin, isFalse);
  });
  test('Every leader may add events, but only some may manage them all', () {
    for (final role in [
      'elder', 'deacon', 'deaconess', 'pastor', 'finance', 'secretariat',
      'hospitality', 'oversight', 'admin',
    ]) {
      expect(
          UserAccess.fromData({'roles': [role]}).canAddEvents, isTrue,
          reason: role);
    }
    expect(UserAccess.member.canAddEvents, isFalse);
    // A ministry position alone makes someone a leader.
    final choir = UserAccess.fromData({
      'role': 'member',
      'positions': {
        'choir': {'ministry': 'Choir', 'title': 'Leader'}
      },
    });
    expect(choir.canAddEvents, isTrue);
    expect(choir.canManageEvents, isFalse);
  });

  test('A leader changes their own events; the managers change them all', () {
    final elder = UserAccess.fromData({'roles': ['elder']});
    expect(elder.canEditEvent(addedByUid: 'me', myUid: 'me'), isTrue);
    expect(elder.canEditEvent(addedByUid: 'someone', myUid: 'me'), isFalse);
    // Older events have nobody recorded: managers only.
    expect(elder.canEditEvent(addedByUid: '', myUid: 'me'), isFalse);
    expect(elder.canEditEvent(addedByUid: 'me', myUid: null), isFalse);
    final pastor = UserAccess.fromData({'roles': ['pastor']});
    expect(pastor.canEditEvent(addedByUid: 'someone', myUid: 'me'), isTrue);
    expect(pastor.canEditEvent(addedByUid: '', myUid: 'me'), isTrue);
    expect(UserAccess.member.canEditEvent(addedByUid: 'me', myUid: 'me'), isFalse);
  });

  test('Other leadership roles still have no finance or directory access', () {
    for (final role in ['elder', 'deacon', 'deaconess']) {
      final access = UserAccess.fromData({
        'roles': [role]
      });
      expect(access.canViewGiving, isFalse, reason: role);
      expect(access.canManageMembers, isFalse, reason: role);
      expect(access.canManageEvents, isFalse, reason: role);
    }
  });
}
