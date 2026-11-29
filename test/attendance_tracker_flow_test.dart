import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/audit_actor_provider.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/service_report_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/core/utils/week_utils.dart';
import 'package:church_cms/features/attendance/attendance_matching.dart';
import 'package:church_cms/features/attendance/screens/attendance_screen.dart';
import 'package:church_cms/features/giving/screens/sunday_income_form_screen.dart';
import 'package:church_cms/features/service_report/screens/service_report_form_screen.dart';
import 'package:church_cms/models/attendance_record.dart';
import 'package:church_cms/models/service_report.dart';
import 'package:church_cms/repositories/repository_providers.dart';

final _day = DateTime(2026, 11, 29);

AttendanceRecord _rec(String id,
        {DateTime? date,
        int men = 10,
        int women = 12,
        int children = 5,
        String form = '',
        bool split = true,
        int visitors = 0}) =>
    AttendanceRecord(
      id: id,
      date: date ?? _day,
      count: men + women + children,
      newVisitors: visitors,
      men: split ? men : null,
      women: split ? women : null,
      children: split ? children : null,
      incomeFormId: form,
    );

void main() {
  group('what the tracker can offer a form', () {
    test('the counts for that day only, whatever the time of day', () {
      final found = trackerHeadcounts([
        _rec('a', date: DateTime(2026, 11, 29, 18, 30)),
        _rec('b', date: DateTime(2026, 11, 22), men: 99),
      ], _day, includeFromIncomeForms: false);
      expect(found, [(men: 10, women: 12, children: 5)]);
    });

    test('the same numbers once; entries without a split not at all', () {
      final found = trackerHeadcounts(
          [_rec('a'), _rec('b'), _rec('c', split: false)], _day,
          includeFromIncomeForms: false);
      expect(found, hasLength(1));
    });

    test('another income form\'s entry only when asked for', () {
      final records = [_rec('f1_attendance', form: 'f1')];
      expect(trackerHeadcounts(records, _day, includeFromIncomeForms: false),
          isEmpty);
      expect(trackerHeadcounts(records, _day, includeFromIncomeForms: true),
          hasLength(1));
    });
  });

  group('the lines in the tracker', () {
    test('an income form copy of a typed entry is not listed twice', () {
      final lines = attendanceLines(
          [_rec('f1_attendance', form: 'f1'), _rec('typed', visitors: 3)]);
      expect(lines.single.record.id, 'typed');
      expect(lines.single.alsoOnIncomeForm, isTrue);
    });

    test('two services with the same numbers both stay', () {
      final lines = attendanceLines([
        _rec('typed1'),
        _rec('typed2'),
        _rec('f1_attendance', form: 'f1'),
        _rec('f2_attendance', form: 'f2'),
      ]);
      expect(lines.map((l) => l.record.id), ['typed1', 'typed2']);
    });

    test('two typed entries are never folded together', () {
      expect(attendanceLines([_rec('a'), _rec('b')]), hasLength(2));
    });

    test('different numbers on one day are both kept and pointed out', () {
      final lines = attendanceLines(
          [_rec('typed'), _rec('f1_attendance', form: 'f1', men: 11)]);
      expect(lines, hasLength(2));
      expect(lines.every((l) => l.differsOnSameDay), isTrue);
    });

    test('a lone entry is not pointed out', () {
      final lines = attendanceLines([
        _rec('typed'),
        _rec('f1_attendance', form: 'f1', date: DateTime(2026, 11, 22)),
      ]);
      expect(lines.any((l) => l.differsOnSameDay), isFalse);
    });
  });

  Future<void> pump(WidgetTester tester, Widget home,
      {required Stream<List<AttendanceRecord>> tracker,
      UserRole role = UserRole.finance,
      List<ServiceReport> reports = const []}) async {
    tester.view.physicalSize = const Size(900, 14000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
        currentUserIdProvider.overrideWithValue('u1'),
        displayNameProvider.overrideWithValue('Mary Banda'),
        auditActorProvider.overrideWithValue(null),
        serviceReportsProvider.overrideWith((ref) => Stream.value(reports)),
        attendanceRecordsProvider.overrideWith((ref) => tracker),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    ));
    await tester.pumpAndSettle();
  }

  String box(WidgetTester tester, Finder field) => tester
      .widget<EditableText>(
          find.descendant(of: field, matching: find.byType(EditableText)))
      .controller
      .text;

  List<String> incomeBoxes(WidgetTester tester) => [
        for (final label in ['Men', 'Women', 'Children'])
          box(tester, find.widgetWithText(TextFormField, label))
      ];

  List<String> reportBoxes(WidgetTester tester) => [
        for (final key in ['men', 'women', 'children'])
          box(tester, find.byKey(Key('sr-$key')))
      ];

  // The income form opens on the Sunday on or before today.
  final sunday = sundayOnOrBefore(DateTime.now());

  group('a new Sunday Income Form', () {
    testWidgets('is filled in from the tracker', (tester) async {
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: Stream.value([_rec('a', date: sunday)]));
      expect(incomeBoxes(tester), ['10', '12', '5']);
      expect(find.byKey(const Key('tracker-matches')), findsOneWidget);
    });

    testWidgets('is filled in when the numbers arrive after it opens',
        (tester) async {
      final database = StreamController<List<AttendanceRecord>>();
      addTearDown(database.close);
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: database.stream);
      expect(incomeBoxes(tester), ['', '', '']);
      database.add([_rec('a', date: sunday)]);
      await tester.pumpAndSettle();
      expect(incomeBoxes(tester), ['10', '12', '5']);
    });

    testWidgets('does not write over what was typed, but offers',
        (tester) async {
      final database = StreamController<List<AttendanceRecord>>();
      addTearDown(database.close);
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: database.stream);
      await tester.enterText(find.widgetWithText(TextFormField, 'Men'), '7');
      database.add([_rec('a', date: sunday)]);
      await tester.pumpAndSettle();
      expect(incomeBoxes(tester), ['7', '', '']);

      await tester.tap(find.byKey(const Key('use-tracker-0')));
      await tester.pumpAndSettle();
      expect(incomeBoxes(tester), ['10', '12', '5']);
    });

    testWidgets('lets the person choose when the day has two counts',
        (tester) async {
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: Stream.value([
            _rec('evening', date: sunday, men: 4),
            _rec('morning', date: sunday),
          ]));
      expect(incomeBoxes(tester), ['', '', '']);
      await tester.tap(find.byKey(const Key('use-tracker-1')));
      await tester.pumpAndSettle();
      expect(incomeBoxes(tester), ['10', '12', '5']);
    });

    testWidgets('leaves cleared boxes cleared', (tester) async {
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: Stream.value([_rec('a', date: sunday)]));
      for (final label in ['Men', 'Women', 'Children']) {
        await tester.enterText(find.widgetWithText(TextFormField, label), '');
        await tester.pumpAndSettle();
      }
      // Anything that redraws the whole form must not fill them again.
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Prepared By'), 'Someone');
      await tester.pumpAndSettle();
      expect(incomeBoxes(tester), ['', '', '']);
    });

    testWidgets('is not filled from another income form\'s entry',
        (tester) async {
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: Stream.value(
              [_rec('f1_attendance', date: sunday, form: 'f1')]));
      expect(incomeBoxes(tester), ['', '', '']);
    });

    testWidgets('still works if the tracker cannot be read', (tester) async {
      await pump(tester, const SundayIncomeFormScreen(),
          tracker: Stream.error(StateError('denied')));
      expect(tester.takeException(), isNull);
      expect(incomeBoxes(tester), ['', '', '']);
    });
  });

  group('the Sunday Service Report', () {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);

    testWidgets('is filled in from the tracker, even from an income form entry',
        (tester) async {
      await pump(tester, const ServiceReportFormScreen(),
          role: UserRole.secretariat,
          tracker: Stream.value(
              [_rec('f1_attendance', date: today, form: 'f1')]));
      expect(reportBoxes(tester), ['10', '12', '5']);
      expect(find.text('Total: 27'), findsOneWidget);
    });

    testWidgets('filling it in is not counted as unsaved typing',
        (tester) async {
      await pump(tester, const ServiceReportFormScreen(),
          role: UserRole.secretariat,
          tracker: Stream.value([_rec('a', date: today)]));
      final guard = tester.widget(find.byWidgetPredicate((w) => w is PopScope));
      expect((guard as PopScope).canPop, isTrue);
    });

    testWidgets('a part-saved report picks up attendance entered since',
        (tester) async {
      await pump(
          tester,
          ServiceReportFormScreen(
              existing: ServiceReport(id: 'r1', date: _day)),
          role: UserRole.secretariat,
          tracker: Stream.value([_rec('a')]));
      expect(reportBoxes(tester), ['10', '12', '5']);
    });

    testWidgets('numbers already saved are kept, with the tracker\'s offered',
        (tester) async {
      await pump(
          tester,
          ServiceReportFormScreen(
              existing: ServiceReport(
                  id: 'r1', date: _day, men: 1, women: 2, children: 3)),
          role: UserRole.secretariat,
          tracker: Stream.value([_rec('a')]));
      expect(reportBoxes(tester), ['1', '2', '3']);
      expect(find.byKey(const Key('use-tracker-0')), findsOneWidget);
    });
  });

  testWidgets('the tracker lists one service once, with its split',
      (tester) async {
    await pump(tester, const AttendanceScreen(),
        role: UserRole.secretariat,
        tracker: Stream.value([
          _rec('f1_attendance', form: 'f1'),
          _rec('typed', visitors: 3),
        ]));
    expect(find.byType(ListTile), findsOneWidget);
    expect(
        find.text('Attended: 27  •  New: 3\nMen 10, Women 12, Children 5\n'
            'Also on the Sunday Income Form'),
        findsOneWidget);
  });
}
