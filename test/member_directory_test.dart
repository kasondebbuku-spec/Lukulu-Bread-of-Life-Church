import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/members/member_directory.dart';
import 'package:church_cms/features/members/screens/account_roles_screen.dart';
import 'package:church_cms/features/members/screens/members_screen.dart';
import 'package:church_cms/models/member.dart';
import 'package:church_cms/models/ministry_position.dart';
import 'package:church_cms/repositories/members_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

const _ruth = RegisteredAccount(
    'u1', 'Ruth Banda', 'ruth@x.org', UserAccess({UserRole.elder}),
    contactPhone: '260971234567');
const _peter = RegisteredAccount(
    'u2', 'Peter Kabwe', '+260966000111', UserAccess.member,
    contactPhone: '260966000111');
const _mary = RegisteredAccount(
    'u3',
    'Mary Phiri',
    'mary@x.org',
    UserAccess({UserRole.member}, positions: {
      'choir': MinistryPosition(ministry: 'Choir', title: 'Leader')
    }));
const _admin = RegisteredAccount(
    'u4', 'Site Admin', 'admin@x.org', UserAccess({UserRole.admin}));

Member _typed(String id, String name, {String email = '', String phone = ''}) =>
    Member(id: id, name: name, email: email, phone: phone);

class _FakeRepository implements MembersRepository {
  final added = <Member>[];
  final deleted = <String>[];

  @override
  Future<void> add(Member item) async => added.add(item);

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('who is in the directory', () {
    test('everyone registered, leaders included, by name', () {
      final d = buildDirectory(const [], [_ruth, _peter, _mary]);
      expect(d.map((e) => e.name), ['Mary Phiri', 'Peter Kabwe', 'Ruth Banda']);
      expect(MemberDirectory(d).leaders, 2);
    });

    test('roles and ministry positions both make a leader; Admin alone not', () {
      final d = {
        for (final e in buildDirectory(const [], [_ruth, _peter, _mary, _admin]))
          e.name: e.leadership
      };
      expect(d['Ruth Banda'], ['Elder']);
      expect(d['Mary Phiri'], ['Choir · Leader']);
      expect(d['Peter Kabwe'], isEmpty);
      expect(d['Site Admin'], isEmpty);
    });

    test('a typed entry with the same name and email joins the account', () {
      final d = buildDirectory(
          [_typed('m1', 'ruth  banda', email: 'Ruth@X.org')], [_ruth]);
      expect(d.single.usesApp, isTrue);
      expect(d.single.typed.single.id, 'm1');
      expect(d.single.emails, ['ruth@x.org']);
    });

    test('so does the same name and phone, however the number is written', () {
      final d = buildDirectory([
        _typed('m1', 'Banda Ruth', phone: '097 123 4567'),
        _typed('m2', 'Peter Kabwe', phone: '+260 96 600 0111'),
      ], [_ruth, _peter]);
      expect(d, hasLength(2));
      expect(d.every((e) => e.typed.length == 1), isTrue);
      expect(d.first.phones, ['+260 96 600 0111']);
    });

    test('someone sharing a family phone or email is not hidden', () {
      final d = buildDirectory([
        _typed('m1', 'Junior Banda',
            phone: '0971234567', email: 'ruth@x.org'),
      ], [_ruth]);
      expect(d.map((e) => e.name), ['Junior Banda', 'Ruth Banda']);
      expect(d.first.usesApp, isFalse);
    });

    test('the same name alone is only pointed out, not joined', () {
      final d = buildDirectory([_typed('m1', 'Ruth Banda')], [_ruth]);
      expect(d, hasLength(2));
      expect(d.where((e) => e.mayAlreadyUseApp), hasLength(1));
    });

    test('different phone numbers are each kept once', () {
      final d = buildDirectory([
        _typed('m1', 'Ruth Banda', email: 'ruth@x.org', phone: '0955000222'),
        _typed('m2', 'Ruth Banda', phone: '0971234567'),
      ], [_ruth]);
      expect(d.single.phones, ['+260 97 123 4567', '+260 95 500 0222']);
    });

    test('search finds by name, role, email and phone', () {
      final e = buildDirectory(const [], [_ruth]).single;
      for (final text in ['ruth', 'ELDER', 'x.org', '097 123', '+260 97']) {
        expect(e.matches(text), isTrue, reason: text);
      }
      expect(e.matches('zulu'), isFalse);
      expect(e.matches('0955'), isFalse);
    });
  });

  Future<_FakeRepository> pump(WidgetTester tester,
      {List<Member> typed = const [],
      Stream<List<RegisteredAccount>>? accounts,
      UserRole role = UserRole.secretariat}) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _FakeRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
        membersProvider.overrideWith((ref) => Stream.value(typed)),
        membersRepositoryProvider.overrideWithValue(repo),
        registeredAccountsProvider.overrideWith(
            (ref) => accounts ?? Stream.value([_mary, _peter, _ruth])),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const MembersScreen()),
    ));
    await tester.pumpAndSettle();
    return repo;
  }

  group('the directory screen', () {
    final typed = [_typed('m1', 'Grace Zulu', phone: '0977111222')];

    testWidgets('counts leaders as members', (tester) async {
      await pump(tester, typed: typed);
      expect(find.text('4 members, including 2 leaders'), findsOneWidget);
      expect(find.text('Elder'), findsOneWidget);
      expect(find.text('Choir · Leader'), findsOneWidget);
      expect(find.text('Grace Zulu'), findsOneWidget);
    });

    testWidgets('can show only leaders, or only those added by hand',
        (tester) async {
      await pump(tester, typed: typed);
      await tester.tap(find.byKey(const Key('show-leaders')));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('Peter Kabwe'), findsNothing);

      await tester.tap(find.byKey(const Key('show-notOnApp')));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text('Grace Zulu'), findsOneWidget);
    });

    testWidgets('can be searched', (tester) async {
      await pump(tester, typed: typed);
      await tester.enterText(
          find.byKey(const Key('directory-search')), 'kabwe');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      await tester.enterText(find.byKey(const Key('directory-search')), 'xyz');
      await tester.pumpAndSettle();
      expect(find.text('Nobody matches.'), findsOneWidget);
    });

    testWidgets('only typed entries can be edited or removed', (tester) async {
      await pump(tester, typed: typed);
      expect(find.byTooltip('Edit'), findsOneWidget);
      expect(find.byTooltip('Delete'), findsOneWidget);
    });

    testWidgets('removing a joined typed entry says the account stays',
        (tester) async {
      final repo = await pump(tester,
          typed: [_typed('m9', 'Ruth Banda', email: 'ruth@x.org')]);
      await tester.tap(find.byTooltip('Remove the typed entry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('their app account stays'), findsWidgets);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(repo.deleted, ['m9']);
    });

    testWidgets('someone with no email can be added', (tester) async {
      final repo = await pump(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Full Name'), 'John Phiri');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repo.added.single.name, 'John Phiri');
      expect(repo.added.single.email, '');
    });

    testWidgets('fills in as registered people arrive', (tester) async {
      await pump(tester,
          typed: typed,
          accounts: Stream.fromIterable([
            [_peter],
            [_mary, _peter, _ruth]
          ]));
      expect(find.text('4 members, including 2 leaders'), findsOneWidget);
    });

    testWidgets('says so if registered people cannot be loaded',
        (tester) async {
      await pump(tester,
          typed: typed, accounts: Stream.error(StateError('denied')));
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      expect(find.text('Grace Zulu'), findsOneWidget);
    });
  });
}
