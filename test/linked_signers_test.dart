import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/audit_actor_provider.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/sign_request_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/giving/screens/income_form_detail_screen.dart';
import 'package:church_cms/features/giving/screens/sunday_income_form_screen.dart';
import 'package:church_cms/features/giving/widgets/sign_request_banner.dart';
import 'package:church_cms/features/giving/widgets/signature_pad_field.dart';
import 'package:church_cms/features/members/screens/account_roles_screen.dart';
import 'package:church_cms/models/audit_entry.dart';
import 'package:church_cms/models/giving_record.dart';
import 'package:church_cms/models/sunday_income_form.dart';
import 'package:church_cms/repositories/income_form_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

final Uint8List _ink = Uint8List.fromList([1, 2, 3]);

SundayIncomeForm _form({
  String checkedByUid = '',
  String collectedByUid = '',
  Uint8List? checked,
  Uint8List? collected,
}) =>
    SundayIncomeForm(
      id: 'f1',
      date: DateTime(2026, 11, 29),
      service: ServiceType.morning,
      categoryBlocks: {
        for (final c in GivingCategory.values)
          c: CategoryBlock(
              denominationBreakdown:
                  c == GivingCategory.tithe ? const {'100': 3} : const {}),
      },
      forexEntries: const [],
      chequeEntries: const [],
      men: 10,
      women: 12,
      children: 5,
      preparedBy: 'Mary Finance',
      checkedBy: 'Ruth Banda',
      collectedBy: 'Elder Tembo',
      checkedByUid: checkedByUid,
      collectedByUid: collectedByUid,
      checkedBySignature: checked,
      collectedBySignature: collected,
    );

class _FakeRepository implements IncomeFormRepository {
  final saved = <SundayIncomeForm>[];
  final signed = <(SignOffRole, String, bool)>[];

  @override
  Future<String> saveAndCascade(
      SundayIncomeForm form, Map<String, double> valuesByKey,
      {required AuditActor actor}) async {
    saved.add(form);
    return 'new-id';
  }

  @override
  Future<void> updateAndCascade(
      SundayIncomeForm form, Map<String, double> valuesByKey,
      {required SundayIncomeForm previous,
      required AuditActor actor,
      Set<SignOffRole> clearedSignatures = const {}}) async {
    saved.add(form);
  }

  @override
  Future<void> sign(SundayIncomeForm form, SignOffRole role,
      {required String name,
      required Uint8List signature,
      required AuditActor actor,
      bool writeName = true}) async {
    signed.add((role, name, writeName));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _ruth = RegisteredAccount('u7', 'Ruth Banda', 'ruth@x.org', UserAccess.member);
const _tembo =
    RegisteredAccount('u8', 'Elder Tembo', '260971234567', UserAccess.member);

void main() {
  group('the form', () {
    test('always saves the links, so unlinking someone takes effect', () {
      final map = _form().toMap();
      expect(map['preparedByUid'], '');
      expect(map['checkedByUid'], '');
      expect(_form(checkedByUid: 'u7').toMap()['checkedByUid'], 'u7');
    });

    test('knows whose lines are still to sign', () {
      final f = _form(checkedByUid: 'u7', collectedByUid: 'u8', collected: _ink);
      expect(f.waitingOn('u7'), [SignOffRole.checkedBy]);
      expect(f.waitingOn('u8'), isEmpty);
      expect(f.waitingOn(''), isEmpty);
      expect(f.linkedAwaiting, {'u7'});
    });

    test('the same person on two lines signs both', () {
      final f = _form(checkedByUid: 'u7', collectedByUid: 'u7');
      expect(f.waitingOn('u7'), [SignOffRole.checkedBy, SignOffRole.collectedBy]);
    });
  });

  group('who is alerted to sign', () {
    const ask = IncomeFormRepository.asksToSign;

    test('a new form with someone linked asks them', () {
      expect(ask(_form(checkedByUid: 'u7'), null), isTrue);
      expect(ask(_form(), null), isFalse);
    });

    test('a linked person who already signed is not asked', () {
      expect(ask(_form(checkedByUid: 'u7', checked: _ink), null), isFalse);
    });

    test('an edit asks again when the figures removed their signature', () {
      final before = _form(checkedByUid: 'u7', checked: _ink);
      expect(ask(_form(checkedByUid: 'u7'), before), isTrue);
    });

    test('an edit asks someone newly linked', () {
      expect(ask(_form(checkedByUid: 'u7', collectedByUid: 'u8'),
              _form(checkedByUid: 'u7')),
          isTrue);
    });

    test('an edit does not ask again someone already waiting', () {
      final waiting = _form(checkedByUid: 'u7');
      expect(ask(waiting, waiting), isFalse);
    });
  });

  late _FakeRepository repo;

  Future<void> pump(WidgetTester tester, Widget home,
      {UserRole role = UserRole.finance,
      String? me,
      List<SundayIncomeForm> linked = const []}) async {
    tester.view.physicalSize = const Size(900, 14000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repo = _FakeRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        currentUserIdProvider.overrideWithValue(me),
        userRoleProvider.overrideWith((ref) => Stream.value(UserAccess({role}))),
        displayNameProvider.overrideWithValue('Mary Finance'),
        auditActorProvider.overrideWithValue(
            AuditActor(uid: me ?? 'fin', name: 'Someone')),
        incomeFormRepositoryProvider.overrideWithValue(repo),
        incomeFormsProvider.overrideWith((ref) => Stream.value(const [])),
        attendanceRecordsProvider.overrideWith((ref) => Stream.value(const [])),
        registeredAccountsProvider
            .overrideWith((ref) => Stream.value(const [_ruth, _tembo])),
        linkedFormsProvider.overrideWith((ref, role) => Stream.value([
              for (final f in linked)
                if (f.signerUid(role) == me) f,
            ])),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> fillRequired(WidgetTester tester) async {
    for (final (label, text) in [('Men', '40'), ('Women', '55'), ('Children', '20')]) {
      await tester.enterText(find.widgetWithText(TextFormField, label), text);
    }
  }

  Future<void> saveForm(WidgetTester tester) async {
    await tester.tap(find.text('Save Form'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('filling in the form', () {
    testWidgets('each line starts unlinked', (tester) async {
      await pump(tester, const SundayIncomeFormScreen());
      expect(find.text('Not linked to an app account'), findsNWidgets(3));
    });

    testWidgets('linking a signer fills in their name and saves the link',
        (tester) async {
      await pump(tester, const SundayIncomeFormScreen());
      await fillRequired(tester);
      await tester.tap(find.byKey(const Key('link-checkedBy')));
      await tester.pumpAndSettle();
      expect(find.text('Who is Checked By?'), findsOneWidget);
      await tester.tap(find.text('Ruth Banda (ruth@x.org)'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Ruth Banda'), findsOneWidget);
      expect(find.text('Linked to their app account: they get an alert to sign'),
          findsOneWidget);
      await saveForm(tester);
      final form = repo.saved.single;
      expect(form.checkedBy, 'Ruth Banda');
      expect(form.checkedByUid, 'u7');
      expect(form.preparedByUid, '');
      expect(form.collectedByUid, '');
    });

    testWidgets('editing keeps a link, and Unlink removes it', (tester) async {
      await pump(tester,
          SundayIncomeFormScreen(
              initialForm: _form(checkedByUid: 'u7', collectedByUid: 'u8')));
      expect(find.byKey(const Key('unlink-checkedBy')), findsOneWidget);
      await tester.tap(find.byKey(const Key('unlink-collectedBy')));
      await tester.pumpAndSettle();
      await saveForm(tester);
      final form = repo.saved.single;
      expect(form.checkedByUid, 'u7');
      expect(form.collectedByUid, '');
      // The typed name stays: someone without the app can still be named.
      expect(form.collectedBy, 'Elder Tembo');
    });
  });

  group('a linked member signing on their own phone', () {
    final waiting = _form(checkedByUid: 'u7', collectedByUid: 'u8');

    testWidgets('Home tells them there is a form to sign', (tester) async {
      await pump(tester, const Scaffold(body: SignRequestBanner()),
          role: UserRole.member, me: 'u7', linked: [waiting]);
      expect(find.text('Sunday income form to sign'), findsOneWidget);
      expect(find.textContaining('sign as Checked By'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sign-request')));
      await tester.pumpAndSettle();
      expect(find.byType(IncomeFormDetailScreen), findsOneWidget);
    });

    testWidgets('nothing shows once they have signed', (tester) async {
      await pump(tester, const Scaffold(body: SignRequestBanner()),
          role: UserRole.member,
          me: 'u7',
          linked: [_form(checkedByUid: 'u7', checked: _ink)]);
      expect(find.byKey(const Key('sign-request')), findsNothing);
    });

    testWidgets('nothing shows for someone not linked', (tester) async {
      await pump(tester, const Scaffold(body: SignRequestBanner()),
          role: UserRole.member, me: 'u9', linked: [waiting]);
      expect(find.byKey(const Key('sign-request')), findsNothing);
    });

    testWidgets('they see the figures and can sign only their own line',
        (tester) async {
      await pump(tester, IncomeFormDetailScreen(form: waiting),
          role: UserRole.member, me: 'u7', linked: [waiting]);
      expect(find.byKey(const Key('sign-own-line-note')), findsOneWidget);
      expect(find.text('Grand Total'), findsOneWidget);
      expect(find.byKey(const Key('sign-checkedBy')), findsOneWidget);
      expect(find.byKey(const Key('sign-collectedBy')), findsNothing);
      expect(find.byKey(const Key('sign-preparedBy')), findsNothing);
      // No printing, editing or deleting for them.
      expect(find.byTooltip('Download PDF'), findsNothing);
      expect(find.byTooltip('Edit'), findsNothing);
    });

    testWidgets('they sign under the name already on the form', (tester) async {
      await pump(tester, IncomeFormDetailScreen(form: waiting),
          role: UserRole.member, me: 'u7', linked: [waiting]);
      await tester.tap(find.byKey(const Key('sign-checkedBy')));
      await tester.pumpAndSettle();
      final name = tester.widget<TextField>(find.byKey(const Key('signer-name')));
      expect(name.readOnly, isTrue);
      expect(name.controller!.text, 'Ruth Banda');

      await tester.timedDrag(find.byType(SignaturePadField), const Offset(80, 20),
          const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-signature')));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(repo.signed.single, (SignOffRole.checkedBy, 'Ruth Banda', false));
    });

    testWidgets('Finance still signs for anyone, and may type the name',
        (tester) async {
      await pump(tester, IncomeFormDetailScreen(form: waiting));
      expect(find.byKey(const Key('sign-checkedBy')), findsOneWidget);
      expect(find.byKey(const Key('sign-collectedBy')), findsOneWidget);
      expect(find.byKey(const Key('sign-own-line-note')), findsNothing);
    });
  });
}
