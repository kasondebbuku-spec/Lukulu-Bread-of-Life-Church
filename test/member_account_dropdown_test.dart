import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/features/giving/widgets/member_account_dropdown.dart';
import 'package:church_cms/features/members/screens/account_roles_screen.dart';

const _mary = RegisteredAccount('f1', 'Mary Finance', 'mary@x.org', UserAccess.member);
const _ruth = RegisteredAccount('u1', 'Ruth Banda', 'ruth@x.org', UserAccess.member);
const _peter = RegisteredAccount('u2', 'Peter Kabwe', '+260 971 234 567', UserAccess.member);

void main() {
  late StreamController<List<RegisteredAccount>> database;
  late List<RegisteredAccount?> chosen;

  setUp(() {
    database = StreamController<List<RegisteredAccount>>.broadcast();
    chosen = [];
  });
  tearDown(() => database.close());

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        registeredAccountsProvider.overrideWith((ref) => database.stream),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ));
    await tester.pump();
  }

  Widget dropdown() => MemberAccountDropdown(
        label: 'Link to member account',
        noneLabel: 'Unlinked / visitor contribution',
        onChosen: chosen.add,
      );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('member-account')));
    await tester.pumpAndSettle();
  }

  testWidgets('says it is loading before anything arrives', (tester) async {
    await pump(tester, dropdown());
    expect(find.text('Loading members...'), findsOneWidget);
  });

  // The bug: the first answer is only what the device already had, and the
  // window kept that short list.
  testWidgets('fills in the rest while the window is still open', (tester) async {
    await pump(tester, dropdown());
    database.add([_mary]);
    await tester.pumpAndSettle();
    expect(find.text('1 registered person'), findsOneWidget);

    database.add([_mary, _peter, _ruth]);
    await tester.pumpAndSettle();
    expect(find.text('3 registered people'), findsOneWidget);

    await open(tester);
    expect(find.text('Ruth Banda (ruth@x.org)'), findsWidgets);
    expect(find.text('Peter Kabwe (+260 971 234 567)'), findsWidgets);
  });

  testWidgets('keeps the choice when the list changes again', (tester) async {
    await pump(tester, dropdown());
    database.add([_mary, _ruth]);
    await tester.pumpAndSettle();
    await open(tester);
    await tester.tap(find.text('Ruth Banda (ruth@x.org)').last);
    await tester.pumpAndSettle();
    expect(chosen.single?.id, 'u1');

    database.add([_mary, _peter, _ruth]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Ruth Banda (ruth@x.org)'), findsOneWidget);
  });

  testWidgets('the unlinked choice means nobody', (tester) async {
    await pump(tester, dropdown());
    database.add([_ruth]);
    await tester.pumpAndSettle();
    await open(tester);
    await tester.tap(find.text('Unlinked / visitor contribution').last);
    await tester.pumpAndSettle();
    expect(chosen, [null]);
  });

  testWidgets('says so if the list cannot be loaded', (tester) async {
    await pump(tester, dropdown());
    database.addError(StateError('denied'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be loaded'), findsOneWidget);
  });

  testWidgets('the Link window also fills in as people arrive', (tester) async {
    await pump(tester, const LinkAccountDialog(title: 'Link entry'));
    expect(find.text('Loading members...'), findsOneWidget);
    database.add([_mary]);
    await tester.pumpAndSettle();
    database.add([_mary, _ruth]);
    await tester.pumpAndSettle();
    expect(find.text('Ruth Banda (ruth@x.org)'), findsOneWidget);
    expect(find.text('Loading members...'), findsNothing);
  });
}
