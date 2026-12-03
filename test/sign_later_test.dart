import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/audit_actor_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/giving/screens/income_form_detail_screen.dart';
import 'package:church_cms/features/giving/screens/income_forms_list_screen.dart';
import 'package:church_cms/features/giving/screens/sunday_income_form_screen.dart';
import 'package:church_cms/features/giving/widgets/signature_pad_field.dart';
import 'package:church_cms/models/audit_entry.dart';
import 'package:church_cms/models/giving_record.dart';
import 'package:church_cms/models/sunday_income_form.dart';
import 'package:church_cms/repositories/income_form_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

/// A real (tiny) PNG, so the screen can show it.
Future<Uint8List> _png(WidgetTester tester) async {
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = Colors.black);
    final image = await recorder.endRecording().toImage(4, 4);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

SundayIncomeForm _form({
  String checkedBy = '',
  String collectedBy = 'Mabai Mike',
  Uint8List? prepared,
  Uint8List? checked,
  bool keyed = true,
}) =>
    SundayIncomeForm(
      id: 'f1',
      date: DateTime(2026, 11, 29),
      service: ServiceType.morning,
      categoryBlocks: {
        for (final c in GivingCategory.values)
          c: const CategoryBlock(denominationBreakdown: {}),
      },
      forexEntries: const [],
      chequeEntries: const [],
      men: 10,
      women: 12,
      children: 5,
      preparedBy: 'Mary Banda',
      checkedBy: checkedBy,
      collectedBy: collectedBy,
      preparedBySignature: prepared,
      checkedBySignature: checked,
      recordsKeyedById: keyed,
    );

class _FakeRepository implements IncomeFormRepository {
  _FakeRepository({this.failWith});
  final Object? failWith;
  final saved = <SundayIncomeForm>[];
  final signed = <(SignOffRole, String, int)>[];
  final namesWritten = <bool>[];

  @override
  Future<String> saveAndCascade(
      SundayIncomeForm form, Map<String, double> valuesByKey,
      {required AuditActor actor}) async {
    saved.add(form);
    return 'new-id';
  }

  @override
  Future<void> sign(SundayIncomeForm form, SignOffRole role,
      {required String name,
      required Uint8List signature,
      required AuditActor actor,
      bool writeName = true}) async {
    if (failWith != null) throw failWith!;
    signed.add((role, name, signature.length));
    namesWritten.add(writeName);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> pump(WidgetTester tester, Widget home,
      {UserRole role = UserRole.finance,
      _FakeRepository? repository,
      Stream<List<SundayIncomeForm>>? forms}) async {
    tester.view.physicalSize = const Size(900, 14000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
        displayNameProvider.overrideWithValue('Mary Banda'),
        auditActorProvider.overrideWithValue(
            const AuditActor(uid: 'u1', name: 'Mary Banda')),
        incomeFormRepositoryProvider
            .overrideWithValue(repository ?? _FakeRepository()),
        incomeFormsProvider
            .overrideWith((ref) => forms ?? Stream.value(const [])),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> draw(WidgetTester tester, Finder pad) async {
    await tester.timedDrag(pad, const Offset(80, 20),
        const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }

  group('saving before everyone has signed', () {
    testWidgets('Checked By and Collected By can be left for later',
        (tester) async {
      final repo = _FakeRepository();
      await pump(tester, const SundayIncomeFormScreen(), repository: repo);
      for (final (label, text) in [
        ('Men', '40'),
        ('Women', '55'),
        ('Children', '20')
      ]) {
        await tester.enterText(find.widgetWithText(TextFormField, label), text);
      }
      await tester.tap(find.text('Save Form'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final form = repo.saved.single;
      expect(form.checkedBy, '');
      expect(form.collectedBy, '');
      expect(form.awaitingSignature, SignOffRole.values);
    });

    testWidgets('a drawn signature still needs a name', (tester) async {
      final repo = _FakeRepository();
      await pump(tester, const SundayIncomeFormScreen(), repository: repo);
      await draw(tester, find.byType(SignaturePadField).at(1));
      await tester.tap(find.text('Save Form'));
      await tester.pumpAndSettle();
      expect(find.text('Type the name of the person signing'), findsOneWidget);
      expect(find.textContaining('Children, Checked By.'), findsOneWidget);
      expect(repo.saved, isEmpty);
    });
  });

  group('signing a saved form later', () {
    testWidgets('shows who has not signed, each with a Sign button',
        (tester) async {
      await pump(tester,
          IncomeFormDetailScreen(form: _form(prepared: await _png(tester))));
      expect(find.text('Not yet signed'), findsNWidgets(2));
      expect(find.text('Checked By: (not named yet)'), findsOneWidget);
      expect(find.text('Collected By: Mabai Mike'), findsOneWidget);
      expect(find.byKey(const Key('sign-preparedBy')), findsNothing);
      expect(find.byKey(const Key('sign-checkedBy')), findsOneWidget);
      expect(find.byKey(const Key('sign-collectedBy')), findsOneWidget);
    });

    testWidgets('the Pastor can sign', (tester) async {
      await pump(tester, IncomeFormDetailScreen(form: _form()),
          role: UserRole.pastor);
      expect(find.byKey(const Key('sign-checkedBy')), findsOneWidget);
    });

    testWidgets('someone who may only look gets no Sign button',
        (tester) async {
      await pump(tester, IncomeFormDetailScreen(form: _form()),
          role: UserRole.oversight);
      expect(find.text('Not yet signed'), findsNWidgets(3));
      expect(find.text('Sign'), findsNothing);
    });

    testWidgets('an older read-only form cannot be signed', (tester) async {
      await pump(tester, IncomeFormDetailScreen(form: _form(keyed: false)));
      expect(find.text('Sign'), findsNothing);
    });

    testWidgets('needs both a name and a drawn signature', (tester) async {
      final repo = _FakeRepository();
      await pump(tester, IncomeFormDetailScreen(form: _form()),
          repository: repo);
      await tester.tap(find.byKey(const Key('sign-checkedBy')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('save-signature')));
      await tester.pumpAndSettle();
      expect(find.text('Type the name of the person signing.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('signer-name')), 'Elder Kabwe');
      await tester.tap(find.byKey(const Key('save-signature')));
      await tester.pumpAndSettle();
      expect(find.text('Draw the signature in the box first.'), findsOneWidget);
      expect(repo.signed, isEmpty);
    });

    testWidgets('saves that one signature under the typed name', (tester) async {
      final repo = _FakeRepository();
      await pump(tester, IncomeFormDetailScreen(form: _form()),
          repository: repo);
      await tester.tap(find.byKey(const Key('sign-collectedBy')));
      await tester.pumpAndSettle();
      // The name already on the form is filled in.
      expect(find.widgetWithText(TextField, 'Mabai Mike'), findsOneWidget);
      await draw(tester, find.byType(SignaturePadField));

      await tester.tap(find.byKey(const Key('save-signature')));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();

      final (role, name, length) = repo.signed.single;
      expect(role, SignOffRole.collectedBy);
      expect(name, 'Mabai Mike');
      expect(length, greaterThan(0));
      expect(find.text('Collected By signature saved.'), findsOneWidget);
    });

    testWidgets('says so if someone has signed it already', (tester) async {
      final repo = _FakeRepository(
          failWith: StateError('Checked By has already been signed.'));
      await pump(tester, IncomeFormDetailScreen(form: _form()),
          repository: repo);
      await tester.tap(find.byKey(const Key('sign-checkedBy')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('signer-name')), 'Elder Kabwe');
      await draw(tester, find.byType(SignaturePadField));
      await tester.tap(find.byKey(const Key('save-signature')));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(find.text('Checked By has already been signed.'), findsOneWidget);
    });

    testWidgets('a new signature shows without reopening the form',
        (tester) async {
      final database = StreamController<List<SundayIncomeForm>>();
      addTearDown(database.close);
      final png = await _png(tester);
      await pump(tester, IncomeFormDetailScreen(form: _form()),
          forms: database.stream);
      expect(find.text('Not yet signed'), findsNWidgets(3));
      database.add([_form(checkedBy: 'Elder Kabwe', checked: png)]);
      await tester.pumpAndSettle();
      expect(find.text('Not yet signed'), findsNWidgets(2));
      expect(find.text('Checked By: Elder Kabwe'), findsOneWidget);
    });

    testWidgets('the list says which signatures are waiting', (tester) async {
      final png = await _png(tester);
      await pump(tester, const IncomeFormsListScreen(),
          forms: Stream.value([_form(prepared: png)]));
      expect(find.text('Not yet signed: Checked By, Collected By'),
          findsOneWidget);
    });
  });
}
