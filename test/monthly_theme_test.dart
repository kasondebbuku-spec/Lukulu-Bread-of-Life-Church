import 'dart:io';

import 'package:flutter/material.dart';
import 'package:church_cms/core/constants/daily_verses.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/monthly_theme_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/dashboard/widgets/monthly_theme_card.dart';
import 'package:church_cms/models/monthly_theme.dart';
import 'package:church_cms/screens/auth_screen.dart';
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
      Size size = const Size(390, 900),
      Stream<MonthlyTheme?>? stream,
      _FakeRepository? repo}) async {
    tester.view.physicalSize = size;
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

    testWidgets('the poster runs edge to edge, with no gap at either side',
        (tester) async {
      await pump(tester, theme: null);
      final box = find.byKey(const Key('theme-poster'));
      expect(tester.getTopLeft(box).dx, 0);
      expect(tester.getTopRight(box).dx, 390);
      // On a phone it is the whole poster at its own shape: nothing to fill.
      expect(find.byType(ImageFiltered), findsNothing);
    });

    testWidgets('on a wide screen it still reaches both edges, uncropped',
        (tester) async {
      await pump(tester, theme: null, size: const Size(1400, 900));
      final box = find.byKey(const Key('theme-poster'));
      expect(tester.getTopLeft(box).dx, 0);
      expect(tester.getTopRight(box).dx, 1400);
      expect(tester.getSize(box).height, lessThanOrEqualTo(560));
      // The poster is whole and at its own shape; a soft blur fills the sides.
      expect(find.byType(ImageFiltered), findsOneWidget);
      final shown = tester.widget<Image>(find.descendant(
          of: find.byType(AspectRatio), matching: find.byType(Image)));
      expect(shown.fit, BoxFit.contain);
      final size = tester.getSize(find.descendant(
          of: find.byType(AspectRatio), matching: find.byType(Image)));
      expect(size.width / size.height, closeTo(720 / 894, 0.001));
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

  group('what is saved', () {
    test('keeps the verses, in order', () {
      const theme = MonthlyTheme(
        theme: 'Hope',
        year: 2027,
        month: 2,
        verses: [DailyVerse('One.', 'A 1:1'), DailyVerse('Two.', 'B 2:2')],
      );
      final map = theme.toContentMap();
      expect(map['verses'], [
        {'text': 'One.', 'reference': 'A 1:1'},
        {'text': 'Two.', 'reference': 'B 2:2'}
      ]);
      final back = MonthlyTheme.fromMap(map)!;
      expect(back.verses.map((v) => v.text), ['One.', 'Two.']);
    });

    test('Home takes verses only from the theme saved for this month', () {
      const feb = MonthlyTheme(
        theme: 'Hope',
        year: 2027,
        month: 2,
        verses: [DailyVerse('One.', 'A 1:1')],
      );
      expect(MonthlyTheme.versesOn(DateTime(2027, 2, 14), feb), feb.verses);
      expect(MonthlyTheme.versesOn(DateTime(2027, 3, 1), feb), isEmpty);
      expect(MonthlyTheme.versesOn(DateTime(2028, 2, 1), feb), isEmpty);
      expect(MonthlyTheme.versesOn(DateTime(2027, 2, 14), null), isEmpty);
    });

    test('a theme saved before verses existed has none', () {
      final back = MonthlyTheme.fromMap(
          {'theme': 'Hope', 'year': 2027, 'month': 2})!;
      expect(back.verses, isEmpty);
    });

    test('anything that is not a verse is left out', () {
      final back = MonthlyTheme.fromMap({
        'theme': 'Hope',
        'year': 2027,
        'month': 2,
        'verses': [
          {'text': 'Good.', 'reference': 'A 1:1'},
          {'text': '', 'reference': 'B 2:2'},
          {'text': 5, 'reference': 'C 3:3'},
          'nonsense',
        ],
      })!;
      expect(back.verses.map((v) => v.text), ['Good.']);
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

    testWidgets('saves the month\'s daily verses typed one to a line',
        (tester) async {
      await pump(tester,
          theme: null,
          role: UserRole.pastor,
          now: DateTime(2027, 2, 1));
      await tester.tap(find.byKey(const Key('add-theme')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('theme-title')), 'Hope');
      await tester.enterText(find.byKey(const Key('theme-verses')),
          'The LORD is my shepherd; I shall not want. - Psalm 23:1\n'
          'Rejoice evermore. - 1 Thessalonians 5:16');
      await tester.tap(find.byKey(const Key('save-theme')));
      await tester.pumpAndSettle();
      final theme = repository.saved.single.$1;
      expect(theme.verses.map((v) => v.reference),
          ['Psalm 23:1', '1 Thessalonians 5:16']);
      expect(theme.verses.first.text, 'The LORD is my shepherd; I shall not want.');
    });

    testWidgets('a verse line with no reference stops the save and says which',
        (tester) async {
      await pump(tester,
          theme: null,
          role: UserRole.secretariat,
          now: DateTime(2027, 2, 1));
      await tester.tap(find.byKey(const Key('add-theme')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('theme-title')), 'Hope');
      await tester.enterText(find.byKey(const Key('theme-verses')),
          'Fine verse. - John 1:1\nno reference here');
      await tester.tap(find.byKey(const Key('save-theme')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Line 2 needs a dash'), findsOneWidget);
      expect(repository.saved, isEmpty);
    });

    testWidgets('with no verses typed, it still saves, with none', (tester) async {
      await pump(tester,
          theme: null,
          role: UserRole.admin,
          now: DateTime(2027, 2, 1));
      await tester.tap(find.byKey(const Key('add-theme')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('theme-title')), 'Hope');
      await tester.tap(find.byKey(const Key('save-theme')));
      await tester.pumpAndSettle();
      expect(repository.saved.single.$1.verses, isEmpty);
    });

    testWidgets('the pencil brings back the verses already saved', (tester) async {
      await pump(
          tester,
          theme: const MonthlyTheme(
              theme: 'A season of thanksgiving',
              year: 2026,
              month: 12,
              verses: [DailyVerse('Give thanks.', 'Psalm 107:1')]),
          role: UserRole.admin);
      await tester.tap(find.byKey(const Key('edit-theme')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Give thanks. - Psalm 107:1'),
          findsOneWidget);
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

  group('on the login and sign-up page', () {
    Future<void> pumpLogin(WidgetTester tester, DateTime today,
        {Size size = const Size(500, 1000)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: [themeClockProvider.overrideWithValue(() => today)],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const AuthScreen()),
      ));
      await tester.pumpAndSettle();
    }

    final december = DateTime(2026, 12, 9);
    final backdrop = find.byKey(const Key('login-poster'));
    // The poster itself, as opposed to its blurred copy.
    final whole = find.descendant(
        of: find.byKey(const Key('login-poster')),
        matching: find.byType(AspectRatio));

    testWidgets('in December the poster fills the page behind the form',
        (tester) async {
      await pumpLogin(tester, december);
      expect(backdrop, findsOneWidget);
      expect(tester.getSize(backdrop), const Size(500, 1000),
          reason: 'where the purple was, edge to edge');
      // Whole, at its own shape, across the top of a phone screen.
      expect(tester.getTopLeft(whole), Offset.zero);
      expect(tester.getSize(whole).width, 500);
      expect(tester.getSize(whole).width / tester.getSize(whole).height,
          closeTo(720 / 894, 0.001));
      // The form is in front of it, and the purple is gone.
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(Card).first).dy,
          lessThan(tester.getSize(whole).height));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the poster carries the church mark, so the logo gives way',
        (tester) async {
      await pumpLogin(tester, december);
      expect(find.text('Lukulu Branch'), findsNothing);
      await pumpLogin(tester, DateTime(2027, 2, 9));
      expect(find.text('Lukulu Branch'), findsOneWidget);
    });

    testWidgets('sign-up keeps the poster behind it', (tester) async {
      await pumpLogin(tester, december);
      await tester.ensureVisible(find.text('Need an account? Sign up'));
      await tester.tap(find.text('Need an account? Sign up'));
      await tester.pumpAndSettle();
      expect(find.text('Create Account'), findsOneWidget);
      expect(backdrop, findsOneWidget);
    });

    testWidgets('on a wide screen the form leaves the headline clear',
        (tester) async {
      await pumpLogin(tester, december, size: const Size(1400, 900));
      expect(tester.getSize(backdrop), const Size(1400, 900));
      final poster = tester.getRect(whole);
      expect(poster.height, 900);
      expect(poster.center.dx, 700);
      final card = tester.getRect(find.byType(Card).first);
      expect(card.left, greaterThan(poster.center.dx));
      // Only the poster's right-hand edge, which has no writing, is covered.
      expect(poster.right - card.left, lessThan(200));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a month without a poster keeps the purple page',
        (tester) async {
      await pumpLogin(tester, DateTime(2027, 2, 9));
      expect(backdrop, findsNothing);
      expect(find.text('Welcome Back'), findsOneWidget);
    });

    testWidgets('fits a small phone, a tablet and a wide screen',
        (tester) async {
      for (final size in const [Size(360, 640), Size(800, 1100), Size(1400, 900)]) {
        await pumpLogin(tester, december, size: size);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(backdrop, findsOneWidget);
        expect(find.text('Welcome Back'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  });
}
