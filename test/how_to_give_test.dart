import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/audit_actor_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/giving_details_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/giving/screens/audit_log_screen.dart';
import 'package:church_cms/features/giving/screens/how_to_give_screen.dart';
import 'package:church_cms/features/giving/widgets/how_to_give_card.dart';
import 'package:church_cms/models/audit_entry.dart';
import 'package:church_cms/models/giving_details.dart';
import 'package:church_cms/models/giving_record.dart';
import 'package:church_cms/repositories/giving_details_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

// A made-up account: the church's real one is never written in the code.
final _account = GivingDetails(
  bankName: 'Example Bank',
  accountName: 'Example Church',
  accountNumber: '0000000000123',
  updatedByName: 'Admin Person',
  updatedAt: DateTime(2026, 11, 30),
);

class _FakeRepository implements GivingDetailsRepository {
  _FakeRepository({this.failWith});
  final Object? failWith;
  final saved = <(GivingDetails, GivingDetails?)>[];

  @override
  Future<void> save(GivingDetails details,
      {required GivingDetails? previous, required AuditActor actor}) async {
    if (failWith != null) throw failWith!;
    saved.add((details, previous));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the account number', () {
    test('keeps digits only, however it is typed', () {
      expect(GivingDetails.cleanAccountNumber(' 0000-0000 00123 '),
          '0000000000123');
    });

    test('is refused if it is not 6 to 20 digits', () {
      for (final bad in ['', '12345', '1' * 21, '12345a789', '+26097000']) {
        expect(GivingDetails.cleanAccountNumber(bad), isNull, reason: bad);
      }
    });
  });

  test('the reference names the giver and what it is for', () {
    expect(GivingDetails.reference('  Ruth   Banda ', GivingCategory.pledge),
        'RUTH BANDA PLEDGE');
    expect(GivingDetails.reference('', GivingCategory.tithe), 'TITHE');
  });

  late _FakeRepository repository;
  late List<String> clipboard;

  Future<void> pump(WidgetTester tester, Widget home,
      {GivingDetails? details,
      bool none = false,
      UserRole role = UserRole.member,
      Stream<GivingDetails?>? stream,
      _FakeRepository? repo}) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repository = repo ?? _FakeRepository();
    clipboard = [];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
        displayNameProvider.overrideWithValue('Ruth Banda'),
        auditActorProvider.overrideWithValue(
            const AuditActor(uid: 'a1', name: 'Admin Person')),
        givingDetailsRepositoryProvider.overrideWithValue(repository),
        givingDetailsProvider.overrideWith((ref) =>
            stream ?? Stream.value(none ? null : details ?? _account)),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    ));
    await tester.pumpAndSettle();
  }

  group('How to give', () {
    testWidgets('shows the account, a reference with their name, and a warning',
        (tester) async {
      await pump(tester, const HowToGiveScreen());
      expect(find.text('Example Bank'), findsOneWidget);
      expect(find.text('Example Church'), findsOneWidget);
      expect(find.text('0000000000123'), findsOneWidget);
      expect(find.text('RUTH BANDA TITHE'), findsOneWidget);
      expect(find.byKey(const Key('giving-safety')), findsOneWidget);
      expect(find.textContaining('does not take or move money'), findsOneWidget);
      expect(find.text('Last changed Nov 30, 2026 by Admin Person.'),
          findsOneWidget);
      expect(find.byKey(const Key('change-giving-details')), findsNothing);
    });

    testWidgets('copies the number and the reference for what is chosen',
        (tester) async {
      await pump(tester, const HowToGiveScreen());
      await tester.tap(find.byKey(const Key('copy-account-number')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('purpose-offering')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('copy-reference')));
      await tester.pump();
      expect(clipboard, ['0000000000123', 'RUTH BANDA OFFERING']);
    });

    testWidgets('opens ready for a pledge when asked', (tester) async {
      await pump(tester,
          const HowToGiveScreen(purpose: GivingCategory.pledge));
      expect(find.text('RUTH BANDA PLEDGE'), findsOneWidget);
    });

    testWidgets('says so before the details are added', (tester) async {
      await pump(tester, const HowToGiveScreen(), none: true);
      expect(find.textContaining('have not been added yet'), findsOneWidget);
      expect(find.byKey(const Key('add-giving-details')), findsNothing);
    });

    testWidgets('invites the Admin to add them, not to ask someone else',
        (tester) async {
      await pump(tester, const HowToGiveScreen(),
          none: true, role: UserRole.admin);
      expect(find.textContaining("Add the church's bank account"),
          findsOneWidget);
      expect(find.textContaining('ask the Finance Officer'), findsNothing);
    });

    testWidgets('only the Admin is offered changing it', (tester) async {
      for (final role in [UserRole.finance, UserRole.pastor]) {
        await pump(tester, const HowToGiveScreen(), role: role);
        expect(find.byKey(const Key('change-giving-details')), findsNothing,
            reason: role.name);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      await pump(tester, const HowToGiveScreen(), role: UserRole.admin);
      expect(find.byKey(const Key('change-giving-details')), findsOneWidget);
    });

    testWidgets('a failure is not shown as an account', (tester) async {
      await pump(tester, const HowToGiveScreen(),
          stream: Stream.error(StateError('offline')));
      expect(find.text('The giving details could not be loaded.'),
          findsOneWidget);
      expect(find.byKey(const Key('copy-account-number')), findsNothing);
    });
  });

  group('the Admin entering the account', () {
    Future<void> type(WidgetTester tester, String key, String text) =>
        tester.enterText(find.byKey(Key(key)), text);

    Future<void> open(WidgetTester tester) async {
      await pump(tester, const HowToGiveScreen(),
          none: true, role: UserRole.admin);
      await tester.tap(find.byKey(const Key('add-giving-details')));
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, {String? again}) async {
      await type(tester, 'giving-bank', ' Example Bank ');
      await type(tester, 'giving-account-name', 'Example Church');
      await type(tester, 'giving-account-number', '0000 0000 00123');
      await type(tester, 'giving-account-again', again ?? '0000000000123');
    }

    testWidgets('must type the number the same twice', (tester) async {
      await open(tester);
      await fill(tester, again: '0000000000124');
      await press(tester, 'save-giving-details');
      expect(find.text('The two account numbers are not the same'),
          findsOneWidget);
      expect(repository.saved, isEmpty);
    });

    testWidgets('must fill in the bank, name and a real number', (tester) async {
      await open(tester);
      await press(tester, 'save-giving-details');
      expect(find.text('Required'), findsNWidgets(2));
      expect(find.text('Enter 6 to 20 digits'), findsOneWidget);
      expect(repository.saved, isEmpty);
    });

    testWidgets('is asked to check before it is saved, and can go back',
        (tester) async {
      await open(tester);
      await fill(tester);
      await press(tester, 'save-giving-details');
      expect(find.text('Is this exactly right?'), findsOneWidget);
      expect(find.textContaining('0000000000123'), findsWidgets);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(repository.saved, isEmpty);

      await press(tester, 'save-giving-details');
      await press(tester, 'confirm-giving-details');
      final (details, previous) = repository.saved.single;
      expect(details.bankName, 'Example Bank');
      expect(details.accountNumber, '0000000000123');
      expect(previous, isNull);
      expect(find.text('Giving details saved.'), findsOneWidget);
    });

    testWidgets('a failed save keeps the window open and says so',
        (tester) async {
      await pump(tester, const HowToGiveScreen(),
          none: true,
          role: UserRole.admin,
          repo: _FakeRepository(failWith: StateError('offline')));
      await press(tester, 'add-giving-details');
      await fill(tester);
      await press(tester, 'save-giving-details');
      await press(tester, 'confirm-giving-details');
      expect(find.text('Could not save. Check your connection and try again.'),
          findsOneWidget);
      expect(find.byKey(const Key('save-giving-details')), findsOneWidget);
      expect(find.text('Giving details saved.'), findsNothing);
    });

    testWidgets('has to type the number again to change anything',
        (tester) async {
      await pump(tester, const HowToGiveScreen(), role: UserRole.admin);
      await press(tester, 'change-giving-details');
      await press(tester, 'save-giving-details');
      expect(find.text('The two account numbers are not the same'),
          findsOneWidget);
      await type(tester, 'giving-account-again', '0000000000123');
      await press(tester, 'save-giving-details');
      await press(tester, 'confirm-giving-details');
      expect(repository.saved.single.$2?.accountNumber, '0000000000123');
    });
  });

  group('the way in', () {
    const card = Scaffold(body: HowToGiveCard());

    testWidgets('members see it once there is an account', (tester) async {
      await pump(tester, card);
      await tester.tap(find.byKey(const Key('how-to-give')));
      await tester.pumpAndSettle();
      expect(find.byType(HowToGiveScreen), findsOneWidget);
    });

    testWidgets('members see nothing before then', (tester) async {
      await pump(tester, card, none: true);
      expect(find.byKey(const Key('how-to-give')), findsNothing);
    });

    testWidgets('the Admin is invited to add it', (tester) async {
      await pump(tester, card, none: true, role: UserRole.admin);
      expect(find.text("Add the church's giving account"), findsOneWidget);
    });

    testWidgets('nothing shows if it cannot be loaded', (tester) async {
      await pump(tester, card,
          role: UserRole.admin, stream: Stream.error(StateError('offline')));
      expect(find.byKey(const Key('how-to-give')), findsNothing);
    });
  });

  testWidgets('the activity log says who set the account', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        auditLogProvider.overrideWith((ref) => Stream.value(const [
              AuditEntry(
                id: '1',
                action: AuditAction.update,
                entity: GivingDetailsRepository.auditEntity,
                entityId: 'giving_details',
                summary: 'Giving account',
                detail: 'Was: a\nNow: b',
                userId: 'a1',
                userName: 'Admin Person',
              ),
            ])),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const AuditLogScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text("Admin Person edited the church's giving account"),
        findsOneWidget);
    expect(find.textContaining('Now: b'), findsOneWidget);
  });
}
