import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/service_report_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/core/utils/date_format.dart';
import 'package:church_cms/features/service_report/screens/service_report_detail_screen.dart';
import 'package:church_cms/features/service_report/screens/service_report_form_screen.dart';
import 'package:church_cms/features/service_report/screens/service_report_list_screen.dart';
import 'package:church_cms/features/service_report/screens/special_reports_screen.dart';
import 'package:church_cms/features/service_report/widgets/special_reports_home_card.dart';
import 'package:church_cms/models/giving_record.dart';
import 'package:church_cms/models/service_report.dart';
import 'package:church_cms/repositories/service_report_repository.dart';

ServiceReport _special({String id = 's1', String occasion = 'Day 2 of 3 Days of Power'}) =>
    ServiceReport(
      id: id,
      date: DateTime(2026, 12, 9), // a Wednesday
      serviceType: ServiceType.special,
      occasion: occasion,
      preacher: 'Pastor Mwale',
      wordTitle: 'Faith that works',
      wordSummary: 'Faith shows itself in what we do.',
      testimonies: const [Testimony(name: 'Joseph', summary: 'Healed after prayer.')],
      men: 21,
      women: 34,
      children: 18,
      collections: const {GivingCategory.tithe: 800, GivingCategory.offering: 1479},
      visitors: const [Visitor(name: 'John Phiri', origin: 'Mongu')],
      notices: const ['Offering of K500 for the building'],
      specialOffering: const ['Honoured pledge: Mrs. Tembo'],
      nextWeekLeaders: const ['Elder Phiri'],
      secretaryName: 'Maureen Mwaba',
      enteredBy: 'Maureen Mwaba',
      enteredByUid: 'u1',
    );

class _FakeRepo implements ServiceReportRepository {
  final added = <ServiceReport>[];

  @override
  Future<void> add(ServiceReport item) async => added.add(item);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the day of the week', () {
    test('is named for any date', () {
      expect(weekdayName(DateTime(2026, 12, 6)), 'Sunday');
      expect(weekdayName(DateTime(2026, 12, 7)), 'Monday');
      expect(weekdayName(DateTime(2026, 12, 9)), 'Wednesday');
      expect(weekdayName(DateTime(2026, 12, 12)), 'Saturday');
      expect(formatDateWithDay(DateTime(2026, 12, 9)), 'Wednesday, Dec 9, 2026');
    });
  });

  group('what everyone may read of a special service', () {
    final shared = _special().toSharedMap();

    test('has the programme, message, testimonies, attendance and visitors', () {
      for (final key in [
        'date', 'occasion', 'preacher', 'wordTitle', 'wordSummary', 'testimonies',
        'men', 'women', 'children', 'visitors', 'nextWeekLeaders',
      ]) {
        expect(shared.containsKey(key), isTrue, reason: key);
      }
      expect(shared['serviceType'], 'special');
      expect(shared['occasion'], 'Day 2 of 3 Days of Power');
    });

    test('never has the collections, special offering, notifications or signatures', () {
      for (final key in [
        'collections', 'specialOffering', 'notices', 'secretarySignature',
        'treasurerSignature', 'elderSignature', 'secretaryName', 'treasurerName',
        'elderName', 'enteredBy', 'enteredByUid', 'createdAt',
      ]) {
        expect(shared.containsKey(key), isFalse, reason: key);
      }
      expect(shared.toString(), isNot(contains('1479')));
      expect(shared.toString(), isNot(contains('Honoured pledge')));
      expect(shared.toString(), isNot(contains('K500')));
    });

    test('only a special service has one', () {
      expect(_special().isSpecial, isTrue);
      expect(ServiceReport(date: DateTime(2026, 12, 6)).isSpecial, isFalse);
    });
  });

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    UserRole role = UserRole.member,
    List<ServiceReport> shared = const [],
    List<ServiceReport> full = const [],
    _FakeRepo? repo,
  }) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider.overrideWith((ref) => Stream.value(UserAccess({role}))),
        authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        currentUserIdProvider.overrideWithValue('u1'),
        displayNameProvider.overrideWithValue('Maureen Mwaba'),
        serviceReportRepositoryProvider.overrideWithValue(repo ?? _FakeRepo()),
        sharedServiceReportsProvider.overrideWith((ref) => Stream.value(shared)),
        serviceReportsProvider.overrideWith((ref) => Stream.value(full)),
        sharedReportsSyncProvider.overrideWith((ref) async => 0),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    ));
    await tester.pumpAndSettle();
  }

  group('on Home', () {
    testWidgets('every member sees the latest special service report', (tester) async {
      for (final role in [UserRole.member, UserRole.elder, UserRole.deacon, UserRole.hospitality]) {
        await pump(tester, const Scaffold(body: SpecialReportsHomeCard()),
            role: role, shared: [_special()]);
        expect(find.byKey(const Key('home-special-report')), findsOneWidget,
            reason: role.name);
        expect(find.textContaining('Wednesday, Dec 9, 2026'), findsOneWidget);
        expect(find.textContaining('Day 2 of 3 Days of Power'), findsOneWidget);
      }
    });

    testWidgets('nothing shows until there is one', (tester) async {
      await pump(tester, const Scaffold(body: SpecialReportsHomeCard()));
      expect(find.byKey(const Key('home-special-report')), findsNothing);
    });

    testWidgets('those who see the full reports are not shown it twice',
        (tester) async {
      for (final role in [UserRole.secretariat, UserRole.pastor, UserRole.finance, UserRole.admin]) {
        await pump(tester, const Scaffold(body: SpecialReportsHomeCard()),
            role: role, shared: [_special()]);
        expect(find.byKey(const Key('home-special-report')), findsNothing,
            reason: role.name);
      }
    });

    testWidgets('it opens the list, and a report from it', (tester) async {
      await pump(tester, const Scaffold(body: SpecialReportsHomeCard()),
          shared: [_special()]);
      await tester.tap(find.byKey(const Key('home-special-report')));
      await tester.pumpAndSettle();
      expect(find.text('Special Service Reports'), findsOneWidget);
      await tester.tap(find.byKey(const Key('special-report-s1')));
      await tester.pumpAndSettle();
      expect(find.text('Special Service Report'), findsOneWidget);
      expect(find.byKey(const Key('sr-detail-occasion')), findsOneWidget);
    });
  });

  group('the shared report', () {
    testWidgets('lists them with the day, occasion and preacher', (tester) async {
      await pump(tester, const SpecialReportsScreen(), shared: [_special()]);
      expect(find.text('Wednesday, Dec 9, 2026'), findsOneWidget);
      expect(find.textContaining('Day 2 of 3 Days of Power'), findsOneWidget);
      expect(find.textContaining('Preacher: Pastor Mwale'), findsOneWidget);
    });

    testWidgets('says so when there are none', (tester) async {
      await pump(tester, const SpecialReportsScreen());
      expect(find.text('No special service reports yet.\nThey appear here after the service.'),
          findsOneWidget);
    });

    testWidgets('shows the day, the message and the testimonies', (tester) async {
      await pump(tester,
          ServiceReportDetailScreen(report: _special(), sharedView: true),
          shared: [_special()]);
      expect(find.textContaining('Wednesday, Dec 9, 2026'), findsOneWidget);
      expect(find.text('Day 2 of 3 Days of Power'), findsOneWidget);
      expect(find.textContaining('Faith that works'), findsOneWidget);
      expect(find.textContaining('Healed after prayer.'), findsOneWidget);
      expect(find.textContaining('John Phiri'), findsOneWidget);
      expect(find.textContaining('Total 21'), findsNothing);
      expect(find.text('Attendance'), findsOneWidget);
    });

    testWidgets('has no collections, special offering, notifications or signatures',
        (tester) async {
      await pump(tester,
          ServiceReportDetailScreen(report: _special(), sharedView: true),
          shared: [_special()]);
      for (final hidden in [
        'Collections', 'Special offering', 'Notifications', 'Signatures',
        'Honoured pledge: Mrs. Tembo', 'Offering of K500 for the building',
      ]) {
        expect(find.textContaining(hidden), findsNothing, reason: hidden);
      }
      expect(find.byKey(const Key('sr-detail-total')), findsNothing);
      expect(find.textContaining('1,479'), findsNothing);
      expect(find.textContaining('Entered by'), findsNothing);
    });

    testWidgets('cannot be printed, changed or deleted from here', (tester) async {
      await pump(tester,
          ServiceReportDetailScreen(report: _special(), sharedView: true),
          role: UserRole.admin, shared: [_special()]);
      expect(find.byTooltip('Print'), findsNothing);
      expect(find.byTooltip('Download PDF'), findsNothing);
      expect(find.byTooltip('Edit'), findsNothing);
      expect(find.byTooltip('Delete'), findsNothing);
    });

    testWidgets('the full report still has them all, for those who may see it',
        (tester) async {
      await pump(tester, ServiceReportDetailScreen(report: _special()),
          role: UserRole.secretariat, full: [_special()]);
      for (final shown in ['Collections', 'Special offering', 'Notifications', 'Signatures']) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      expect(find.textContaining('Wednesday, Dec 9, 2026'), findsOneWidget);
    });
  });

  group('filling in a special service', () {
    testWidgets('shows the day of the week beside the date', (tester) async {
      await pump(tester, const ServiceReportFormScreen(), role: UserRole.secretariat);
      final shown = tester.widget<Text>(find.byKey(const Key('sr-date'))).data!;
      expect(shown, startsWith(weekdayName(DateTime.now())));
    });

    testWidgets('asks for the occasion or day only for a special service',
        (tester) async {
      await pump(tester, const ServiceReportFormScreen(), role: UserRole.secretariat);
      expect(find.byKey(const Key('sr-occasion')), findsNothing);
      await tester.tap(find.text('Special service'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sr-occasion')), findsOneWidget);
    });

    testWidgets('saves the occasion with a special service', (tester) async {
      final repo = _FakeRepo();
      await pump(tester, const ServiceReportFormScreen(),
          role: UserRole.secretariat, repo: repo);
      await tester.tap(find.text('Special service'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('sr-occasion')), '  Youth Day, Day 2  ');
      final save = find.byKey(const Key('sr-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.added.single.occasion, 'Youth Day, Day 2');
      expect(repo.added.single.isSpecial, isTrue);
    });

    testWidgets('a routine service keeps none, even if one was typed first',
        (tester) async {
      final repo = _FakeRepo();
      await pump(tester, const ServiceReportFormScreen(),
          role: UserRole.secretariat, repo: repo);
      await tester.tap(find.text('Special service'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('sr-occasion')), 'Youth Day');
      await tester.tap(find.text('Routine service'));
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('sr-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.added.single.occasion, '');
    });

    testWidgets('the list for staff shows the day too', (tester) async {
      await pump(tester, const ServiceReportListScreen(),
          role: UserRole.secretariat, full: [_special()]);
      expect(find.textContaining('Wednesday, Dec 9, 2026'), findsOneWidget);
    });
  });
}
