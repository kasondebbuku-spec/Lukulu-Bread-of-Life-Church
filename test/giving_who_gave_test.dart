import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/giving/screens/giving_screen.dart';
import 'package:church_cms/features/members/screens/account_roles_screen.dart';
import 'package:church_cms/models/giving_record.dart';
import 'package:church_cms/repositories/repository_providers.dart';

final _records = [
  GivingRecord(
    id: 'g1',
    memberName: 'Ruth Banda',
    memberUserId: 'u7',
    memberAccountLabel: 'Ruth Banda (ruth@x.org)',
    recordedBy: 'fin1',
    recordedByName: 'Mary Finance',
    amount: 200,
    date: DateTime(2026, 12, 6),
    category: GivingCategory.tithe,
  ),
  GivingRecord(
    id: 'g2',
    memberName: 'A visitor',
    amount: 50,
    date: DateTime(2026, 12, 6),
    category: GivingCategory.tithe,
  ),
  GivingRecord(
    id: 'g3',
    memberName: 'Joseph Phiri',
    memberUserId: 'u8',
    memberAccountLabel: 'Joseph Phiri (260971234567)',
    recordedByName: 'Peter Finance',
    amount: 300,
    date: DateTime(2026, 12, 6),
    category: GivingCategory.thanksgiving,
  ),
  GivingRecord(
    id: 'g4',
    memberName: 'Sunday service',
    amount: 5000,
    date: DateTime(2026, 12, 6),
    category: GivingCategory.tithe,
    denominationBreakdown: const {'100': 50},
  ),
  // An older record: linked, but saved before the account details were kept on it.
  GivingRecord(
    id: 'g5',
    memberName: 'Old Giver',
    memberUserId: 'u9',
    amount: 10,
    date: DateTime(2026, 11, 1),
    category: GivingCategory.seed,
  ),
];

void main() {
  Future<void> open(WidgetTester tester, UserRole role) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider.overrideWith((ref) => Stream.value(UserAccess({role}))),
        givingRecordsProvider.overrideWith((ref) => Stream.value(_records)),
        registeredAccountsProvider
            .overrideWith((ref) => Stream.value(const <RegisteredAccount>[])),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const GivingScreen()),
    ));
    await tester.pumpAndSettle();
  }

  group('everyone with access to giving sees who gave, not only the amount', () {
    for (final role in [
      UserRole.finance,
      UserRole.oversight,
      UserRole.pastor,
      UserRole.admin,
    ]) {
      testWidgets('${role.name} sees the giver, their account and who recorded it',
          (tester) async {
        await open(tester, role);
        expect(find.text('Ruth Banda'), findsOneWidget);
        expect(find.text('Account: Ruth Banda (ruth@x.org)'), findsOneWidget);
        expect(find.text('Recorded by Mary Finance'), findsOneWidget);
        expect(find.text('Account: Joseph Phiri (260971234567)'), findsOneWidget);
        expect(find.text('Recorded by Peter Finance'), findsOneWidget);
      });
    }

    testWidgets('a gift with no account says so', (tester) async {
      await open(tester, UserRole.oversight);
      expect(find.byKey(const Key('giver-g2')), findsOneWidget);
      expect(find.text('Not linked to an account'), findsOneWidget);
    });

    testWidgets('an older linked record still says it is linked', (tester) async {
      await open(tester, UserRole.oversight);
      expect(find.text('Account: linked to a member account'), findsOneWidget);
    });

    testWidgets('a record with nobody recorded shows no "Recorded by"', (tester) async {
      await open(tester, UserRole.oversight);
      expect(find.byKey(const Key('recorded-by-g2')), findsNothing);
    });
  });

  group('one kind of giving at a time', () {
    testWidgets('Tithe shows who gave each tithe, with how much is under it',
        (tester) async {
      await open(tester, UserRole.oversight);
      await tester.tap(find.byKey(const Key('filter-tithe')));
      await tester.pumpAndSettle();
      expect(find.text('Ruth Banda'), findsOneWidget);
      expect(find.text('A visitor'), findsOneWidget);
      expect(find.text('Joseph Phiri'), findsNothing);
      expect(find.text('Old Giver'), findsNothing);
      // 200 + 50 + the Sunday cash count of 5000
      expect(find.text('3 records · ZMW 5250.00 tithe'), findsOneWidget);
    });

    testWidgets('named givers only leaves out the Sunday cash counts', (tester) async {
      await open(tester, UserRole.oversight);
      await tester.tap(find.byKey(const Key('filter-tithe')));
      await tester.tap(find.byKey(const Key('filter-named')));
      await tester.pumpAndSettle();
      expect(find.text('Sunday service'), findsNothing);
      expect(find.text('Ruth Banda'), findsOneWidget);
      expect(find.text('2 records · ZMW 250.00 tithe'), findsOneWidget);
    });

    testWidgets('Thanksgiving and the others work the same way', (tester) async {
      await open(tester, UserRole.pastor);
      await tester.tap(find.byKey(const Key('filter-thanksgiving')));
      await tester.pumpAndSettle();
      expect(find.text('Joseph Phiri'), findsOneWidget);
      expect(find.text('Ruth Banda'), findsNothing);
      expect(find.text('1 record · ZMW 300.00 thanksgiving'), findsOneWidget);
    });

    testWidgets('All brings everything back', (tester) async {
      await open(tester, UserRole.oversight);
      await tester.tap(find.byKey(const Key('filter-seed')));
      await tester.pumpAndSettle();
      expect(find.text('Ruth Banda'), findsNothing);
      await tester.tap(find.byKey(const Key('filter-all')));
      await tester.pumpAndSettle();
      expect(find.text('Ruth Banda'), findsOneWidget);
      expect(find.text('Old Giver'), findsOneWidget);
      expect(find.text('5 records · ZMW 5560.00'), findsOneWidget);
    });

    testWidgets('a kind with nothing under it says so', (tester) async {
      await open(tester, UserRole.oversight);
      await tester.tap(find.byKey(const Key('filter-offering')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing recorded under this choice yet.'), findsOneWidget);
    });
  });

  group('what is kept on a record', () {
    test('who recorded it and the account details are saved with it', () {
      final map = _records.first.toMap();
      expect(map['recordedByName'], 'Mary Finance');
      expect(map['memberAccountLabel'], 'Ruth Banda (ruth@x.org)');
      expect(map['memberUserId'], 'u7');
    });

    test('an older record, without them, still saves and reads', () {
      final map = _records[1].toMap();
      expect(map.containsKey('recordedByName'), isFalse);
      expect(map.containsKey('memberAccountLabel'), isFalse);
    });
  });
}
