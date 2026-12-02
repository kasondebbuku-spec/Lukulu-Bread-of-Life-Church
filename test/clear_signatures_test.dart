import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/audit_actor_provider.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/giving/screens/sunday_income_form_screen.dart';
import 'package:church_cms/models/audit_entry.dart';
import 'package:church_cms/models/cheque_entry.dart';
import 'package:church_cms/models/expense_entry.dart';
import 'package:church_cms/models/forex_entry.dart';
import 'package:church_cms/models/giving_record.dart';
import 'package:church_cms/models/sunday_income_form.dart';
import 'package:church_cms/repositories/income_form_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

final Uint8List _ink = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

SundayIncomeForm _form({
  bool signed = true,
  DateTime? date,
  ServiceType service = ServiceType.morning,
  Map<String, int> tithe = const {'100': 29, '10': 3},
  List<ForexEntry> forex = const [],
  List<ChequeEntry> cheques = const [],
  List<ExpenseEntry> expenses = const [
    ExpenseEntry(description: 'Missions', amount: 3180)
  ],
  int men = 40,
  String checkedBy = 'Msiska Isaac',
}) =>
    SundayIncomeForm(
      id: 'abc',
      date: date ?? DateTime(2026, 11, 29),
      service: service,
      categoryBlocks: {
        for (final c in GivingCategory.values)
          c: CategoryBlock(
              denominationBreakdown:
                  c == GivingCategory.tithe ? tithe : const {}),
      },
      forexEntries: forex,
      chequeEntries: cheques,
      men: men,
      women: 55,
      children: 20,
      preparedBy: 'Inambao Nanzila',
      checkedBy: checkedBy,
      collectedBy: 'Mabai Mike',
      expenseEntries: expenses,
      preparedBySignature: signed ? _ink : null,
      checkedBySignature: signed ? _ink : null,
      collectedBySignature: signed ? _ink : null,
    );

class _FakeRepository implements IncomeFormRepository {
  final saved = <(SundayIncomeForm, Set<SignOffRole>)>[];

  @override
  Future<void> updateAndCascade(
      SundayIncomeForm form, Map<String, double> valuesByKey,
      {required SundayIncomeForm previous,
      required AuditActor actor,
      Set<SignOffRole> clearedSignatures = const {}}) async {
    saved.add((form, clearedSignatures));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('what counts as the same figures', () {
    final base = _form();

    test('the same form is the same', () {
      expect(base.sameMoneyAs(_form()), isTrue);
    });

    test('names, attendance and signatures are not figures', () {
      expect(base.sameMoneyAs(_form(men: 99)), isTrue);
      expect(base.sameMoneyAs(_form(checkedBy: 'Someone Else')), isTrue);
      expect(base.sameMoneyAs(_form(signed: false)), isTrue);
    });

    test('the time of day on the date does not matter, the day does', () {
      expect(base.sameMoneyAs(_form(date: DateTime(2026, 11, 29, 18, 30))),
          isTrue);
      expect(base.sameMoneyAs(_form(date: DateTime(2026, 11, 22))), isFalse);
    });

    test('morning or evening is part of it', () {
      expect(base.sameMoneyAs(_form(service: ServiceType.evening)), isFalse);
    });

    test('any cash count', () {
      expect(base.sameMoneyAs(_form(tithe: const {'100': 30, '10': 3})), isFalse);
      expect(base.sameMoneyAs(_form(tithe: const {'100': 29})), isFalse);
      // A count of zero is the same as no count.
      expect(
          base.sameMoneyAs(_form(tithe: const {'100': 29, '10': 3, '5': 0})),
          isTrue);
    });

    test('expenses', () {
      expect(
          base.sameMoneyAs(_form(expenses: const [
            ExpenseEntry(description: 'Missions', amount: 3181)
          ])),
          isFalse);
      expect(base.sameMoneyAs(_form(expenses: const [])), isFalse);
    });

    test('foreign currency and cheques', () {
      final withBoth = _form(
          forex: const [ForexEntry(currency: ForexCurrency.usDollar, amount: 20)],
          cheques: const [
            ChequeEntry(name: 'A Banda', chequeNo: '001', amount: 500)
          ]);
      expect(withBoth.sameMoneyAs(withBoth), isTrue);
      expect(base.sameMoneyAs(withBoth), isFalse);
      expect(
          withBoth.sameMoneyAs(_form(
              forex: const [ForexEntry(currency: ForexCurrency.usDollar, amount: 21)],
              cheques: const [
                ChequeEntry(name: 'A Banda', chequeNo: '001', amount: 500)
              ])),
          isFalse);
      expect(
          withBoth.sameMoneyAs(_form(
              forex: const [ForexEntry(currency: ForexCurrency.usDollar, amount: 20)],
              cheques: const [
                ChequeEntry(name: 'A Banda', chequeNo: '002', amount: 500)
              ])),
          isFalse);
    });
  });

  late _FakeRepository repo;

  Future<void> pump(WidgetTester tester, SundayIncomeForm form) async {
    tester.view.physicalSize = const Size(900, 14000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repo = _FakeRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider.overrideWith(
            (ref) => Stream.value(const UserAccess({UserRole.finance}))),
        authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        auditActorProvider.overrideWithValue(
            const AuditActor(uid: 'u1', name: 'Mary Finance')),
        incomeFormRepositoryProvider.overrideWithValue(repo),
        incomeFormsProvider.overrideWith((ref) => Stream.value(const [])),
        attendanceRecordsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: SundayIncomeFormScreen(initialForm: form)),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> change(WidgetTester tester, String from, String to) async {
    await tester.enterText(find.widgetWithText(TextFormField, from).first, to);
    await tester.pump();
  }

  Future<void> saveForm(WidgetTester tester) async {
    await tester.tap(find.text('Save Form'));
    await tester.pumpAndSettle();
  }

  group('editing a signed form', () {
    testWidgets('warns up front that the figures are tied to the signatures',
        (tester) async {
      await pump(tester, _form());
      expect(find.byKey(const Key('signatures-warning')), findsOneWidget);
    });

    testWidgets('no warning on a form nobody has signed', (tester) async {
      await pump(tester, _form(signed: false));
      expect(find.byKey(const Key('signatures-warning')), findsNothing);
    });

    testWidgets('changing a figure asks, naming who must sign again',
        (tester) async {
      await pump(tester, _form());
      await change(tester, '29', '30');
      await saveForm(tester);
      expect(find.text('The figures have changed'), findsOneWidget);
      expect(find.textContaining('Prepared By (Inambao Nanzila)'), findsOneWidget);
      expect(find.textContaining('Checked By (Msiska Isaac)'), findsOneWidget);
      expect(find.textContaining('Collected By (Mabai Mike)'), findsOneWidget);
      expect(repo.saved, isEmpty);
    });

    testWidgets('confirming saves the new figures with no signatures',
        (tester) async {
      await pump(tester, _form());
      await change(tester, '29', '30');
      await saveForm(tester);
      await tester.tap(find.byKey(const Key('confirm-clear-signatures')));
      await tester.pumpAndSettle();

      final (form, cleared) = repo.saved.single;
      expect(form.preparedBySignature, isNull);
      expect(form.checkedBySignature, isNull);
      expect(form.collectedBySignature, isNull);
      expect(cleared, SignOffRole.values.toSet());
      // The names stay, ready for the people to sign again.
      expect(form.checkedBy, 'Msiska Isaac');
      expect(form.categoryAmount(GivingCategory.tithe, {'100': 100, '10': 10}),
          30 * 100 + 3 * 10);
      expect(form.awaitingSignature, SignOffRole.values);
    });

    testWidgets('going back saves nothing and keeps the signatures',
        (tester) async {
      await pump(tester, _form());
      await change(tester, '29', '30');
      await saveForm(tester);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(repo.saved, isEmpty);
      expect(find.text('The figures have changed'), findsNothing);
    });

    testWidgets('changing only attendance or a name keeps every signature',
        (tester) async {
      await pump(tester, _form());
      await change(tester, '40', '41');
      await saveForm(tester);
      expect(find.text('The figures have changed'), findsNothing);
      final (form, cleared) = repo.saved.single;
      expect(cleared, isEmpty);
      expect(form.awaitingSignature, isEmpty);
      expect(form.men, 41);
    });

    testWidgets('a figure changed on an unsigned form needs no question',
        (tester) async {
      await pump(tester, _form(signed: false));
      await change(tester, '29', '30');
      await saveForm(tester);
      expect(find.text('The figures have changed'), findsNothing);
      expect(repo.saved.single.$2, isEmpty);
    });

    testWidgets('only the signatures that exist are named', (tester) async {
      final partly = SundayIncomeForm(
        id: 'abc',
        date: DateTime(2026, 11, 29),
        service: ServiceType.morning,
        categoryBlocks: {
          for (final c in GivingCategory.values)
            c: CategoryBlock(
                denominationBreakdown:
                    c == GivingCategory.tithe ? const {'100': 29} : const {}),
        },
        forexEntries: const [],
        chequeEntries: const [],
        men: 1,
        women: 1,
        children: 1,
        preparedBy: 'Inambao Nanzila',
        checkedBy: 'Msiska Isaac',
        collectedBy: '',
        preparedBySignature: _ink,
      );
      await pump(tester, partly);
      await change(tester, '29', '30');
      await saveForm(tester);
      expect(find.textContaining('Prepared By (Inambao Nanzila)'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(AlertDialog),
              matching: find.textContaining('Checked By')),
          findsNothing);
      await tester.tap(find.byKey(const Key('confirm-clear-signatures')));
      await tester.pumpAndSettle();
      expect(repo.saved.single.$2, {SignOffRole.preparedBy});
    });
  });
}
