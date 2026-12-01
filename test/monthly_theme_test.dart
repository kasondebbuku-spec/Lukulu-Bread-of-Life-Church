import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/monthly_theme_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/dashboard/widgets/monthly_theme_card.dart';
import 'package:church_cms/models/monthly_theme.dart';
import 'package:church_cms/repositories/monthly_theme_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

// Made-up wording.
const _december = MonthlyTheme(
  theme: 'A season of thanksgiving',
  scripture: 'Psalm 100',
  message: 'Come with joy.',
  year: 2026,
  month: 12,
);

class _FakeRepository implements MonthlyThemeRepository {
  _FakeRepository({this.failWith});
  final Object? failWith;
  final saved = <(MonthlyTheme, String, String)>[];

  @override
  Future<void> save(MonthlyTheme theme,
      {required String uid, required String name}) async {
    if (failWith != null) throw failWith!;
    saved.add((theme, uid, name));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the theme', () {
    test('belongs to one month of one year', () {
      expect(_december.isFor(DateTime(2026, 12, 1)), isTrue);
      expect(_december.isFor(DateTime(2026, 12, 31, 23, 59)), isTrue);
      expect(_december.isFor(DateTime(2027, 1, 1)), isFalse);
      expect(_december.isFor(DateTime(2027, 12, 5)), isFalse);
      expect(_december.monthLabel, 'December 2026');
    });

    test('is read back, and nonsense is ignored', () {
      final read = MonthlyTheme.fromMap(_december.toContentMap())!;
      expect(read.theme, _december.theme);
      expect(read.scripture, 'Psalm 100');
      for (final bad in [
        <String, dynamic>{},
        {'theme': 'x', 'year': 2026, 'month': 13},
        {'theme': '', 'year': 2026, 'month': 12},
        {'theme': 'x', 'year': '2026', 'month': 12},
      ]) {
        expect(MonthlyTheme.fromMap(bad), isNull, reason: '$bad');
      }
    });

    test('December 2026 came with the app, as on the church poster', () {
      final shown = MonthlyTheme.shownOn(DateTime(2026, 12, 6), null)!;
      expect(shown.theme, 'Thanking God for Abundance of Rain');
      expect(shown.scripture, 'Genesis 8:22');
      expect(shown.message, contains('seed time and harvest'));
      expect(MonthlyTheme.shownOn(DateTime(2027, 1, 1), null), isNull);
      expect(MonthlyTheme.shownOn(DateTime(2027, 12, 1), null), isNull);
    });

    test('one saved for the month replaces it; one for another month does not', () {
      final day = DateTime(2026, 12, 6);
      expect(MonthlyTheme.shownOn(day, _december)?.theme, _december.theme);
      const november =
          MonthlyTheme(theme: 'Old', year: 2026, month: 11);
      expect(MonthlyTheme.shownOn(day, november)?.theme,
          'Thanking God for Abundance of Rain');
    });

    test('is set by the Pastor, Secretariat or Admin only', () {
      for (final role in UserRole.values) {
        expect(
            UserAccess({role}).canSetMonthlyTheme,
            [UserRole.pastor, UserRole.secretariat, UserRole.admin]
                .contains(role),
            reason: role.name);
      }
    });
  });

  late _FakeRepository repository;

  Future<void> pump(WidgetTester tester,
      {MonthlyTheme? theme = _december,
      UserRole role = UserRole.member,
      DateTime? now,
      Stream<MonthlyTheme?>? stream,
      _FakeRepository? repo}) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repository = repo ?? _FakeRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
        currentUserIdProvider.overrideWithValue('u1'),
        displayNameProvider.overrideWithValue('Maureen Mwaba'),
        dashboardClockProvider.overrideWith(
            (ref) => Stream.value(now ?? DateTime(2026, 12, 1, 9))),
        monthlyThemeRepositoryProvider.overrideWithValue(repository),
        monthlyThemeProvider
            .overrideWith((ref) => stream ?? Stream.value(theme)),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: SingleChildScrollView(child: MonthlyThemeCard()))),
    ));
    await tester.pumpAndSettle();
  }

  group('on Home', () {
    testWidgets('members see this month\'s theme', (tester) async {
      await pump(tester);
      expect(find.text('THEME FOR DECEMBER 2026'), findsOneWidget);
      expect(find.text('A season of thanksgiving'), findsOneWidget);
      expect(find.text('Come with joy.'), findsOneWidget);
      expect(find.text('Psalm 100'), findsOneWidget);
      expect(find.byKey(const Key('edit-theme')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('last month\'s theme is not shown as this month\'s',
        (tester) async {
      await pump(tester, now: DateTime(2027, 1, 2));
      expect(find.text('A season of thanksgiving'), findsNothing);
      expect(find.byKey(const Key('monthly-theme')), findsNothing);
      expect(find.byKey(const Key('add-theme')), findsNothing);
    });

    testWidgets('at a new month, those who set it are asked for the new one',
        (tester) async {
      await pump(tester, role: UserRole.pastor, now: DateTime(2027, 1, 2));
      expect(find.text('Add the theme for January'), findsOneWidget);
      expect(find.text('A season of thanksgiving'), findsNothing);
      await tester.tap(find.byKey(const Key('add-theme')));
      await tester.pumpAndSettle();
      expect(find.text('Theme for January 2027'), findsOneWidget);
      // Starts empty: last month's words are not carried over.
      expect(find.text('A season of thanksgiving'), findsNothing);
    });

    testWidgets('nothing shows for members before there is one',
        (tester) async {
      await pump(tester, theme: null, now: DateTime(2027, 2, 1));
      expect(find.byType(Card), findsNothing);
    });

    testWidgets('nobody is asked to add one while it cannot be loaded',
        (tester) async {
      await pump(tester,
          role: UserRole.admin,
          now: DateTime(2027, 2, 1),
          stream: Stream.error(StateError('offline')));
      expect(find.byKey(const Key('add-theme')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('December shows the church poster itself, even offline',
        (tester) async {
      await pump(tester, stream: Stream.error(StateError('offline')));
      final image = tester.widget<Image>(find.descendant(
          of: find.byKey(const Key('theme-poster')),
          matching: find.byType(Image)));
      expect((image.image as AssetImage).assetName,
          'assets/images/theme_2026_12.jpg');
      expect(image.fit, BoxFit.contain, reason: 'never cropped');
      // Its own shape, on a phone 390 wide, with no words drawn over it.
      final size = tester.getSize(find.byKey(const Key('theme-poster')));
      expect(size.width / size.height, closeTo(720 / 894, 0.001));
      expect(find.byType(Text), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('the poster is in the app', () async {
      expect(File('assets/images/theme_2026_12.jpg').existsSync(), isTrue);
      expect(File('pubspec.yaml').readAsStringSync(),
          contains('assets/images/theme_2026_12.jpg'));
    });

    testWidgets('tapping the poster fills the screen, and it closes',
        (tester) async {
      await pump(tester, theme: null);
      await tester.tap(find.byKey(const Key('theme-poster')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byKey(const Key('close-poster')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('a theme typed in for December takes the place of the poster',
        (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('theme-poster')), findsNothing);
      expect(find.text('A season of thanksgiving'), findsOneWidget);
    });
  });

  group('entering it', () {
    testWidgets('needs the theme, and saves it for this month', (tester) async {
      await pump(tester,
          theme: null,
          role: UserRole.secretariat,
          now: DateTime(2027, 2, 1));
      await tester.tap(find.byKey(const Key('add-theme')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-theme')));
      await tester.pumpAndSettle();
      expect(find.text('Type the theme'), findsOneWidget);
      expect(repository.saved, isEmpty);

      await tester.enterText(
          find.byKey(const Key('theme-title')), '  New beginnings ');
      await tester.enterText(
          find.byKey(const Key('theme-scripture')), 'Isaiah 43:19');
      await tester.tap(find.byKey(const Key('save-theme')));
      await tester.pumpAndSettle();
      final (theme, uid, name) = repository.saved.single;
      expect(theme.theme, 'New beginnings');
      expect(theme.scripture, 'Isaiah 43:19');
      expect(theme.message, '');
      expect((theme.year, theme.month), (2027, 2));
      expect((uid, name), ('u1', 'Maureen Mwaba'));
      expect(find.text('Theme saved.'), findsOneWidget);
    });

    testWidgets('the pencil opens it with what is there', (tester) async {
      await pump(tester, role: UserRole.admin);
      await tester.tap(find.byKey(const Key('edit-theme')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'A season of thanksgiving'),
          findsOneWidget);
    });

    testWidgets('a failed save says so and keeps what was typed',
        (tester) async {
      await pump(tester,
          theme: null,
          role: UserRole.pastor,
          now: DateTime(2027, 2, 1),
          repo: _FakeRepository(failWith: StateError('offline')));
      await tester.tap(find.byKey(const Key('add-theme')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('theme-title')), 'Hope');
      await tester.tap(find.byKey(const Key('save-theme')));
      await tester.pumpAndSettle();
      expect(find.text('Could not save. Check your connection and try again.'),
          findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Hope'), findsOneWidget);
    });
  });
}
