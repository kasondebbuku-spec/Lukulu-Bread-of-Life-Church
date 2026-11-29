import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/display_name_provider.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/prayer/screens/prayer_screen.dart';
import 'package:church_cms/models/prayer_request.dart';
import 'package:church_cms/repositories/prayer_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

/// Records what the screen asks the repository to do.
class _FakePrayerRepository implements PrayerRepository {
  final added = <PrayerRequest>[];
  final edits = <List<Object?>>[];
  final statuses = <List<String>>[];
  final deleted = <String>[];
  final shares = <List<Object?>>[];
  final permissions = <bool?>[];

  @override
  Future<void> share(String id, PrayerShare? share) async =>
      shares.add([id, share]);

  @override
  Future<void> add(PrayerRequest item) async => added.add(item);

  @override
  Future<void> updateDetails(String id,
      {required String text, PrayerAudience? audience, bool? mayShare}) async {
    edits.add([id, text, audience]);
    permissions.add(mayShare);
  }

  @override
  Future<void> updateStatus(String id, String status) async =>
      statuses.add([id, status]);

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PrayerRequest _request(String id, String owner,
        {String text = 'Pray for my family',
        PrayerAudience audience = PrayerAudience.pastor,
        bool mayShare = false,
        PrayerShare? sharedWith}) =>
    PrayerRequest(
      id: id,
      userId: owner,
      userName: 'Owner $owner',
      request: text,
      status: 'pending',
      audience: audience,
      mayShare: mayShare,
      sharedWith: sharedWith,
    );

void main() {
  late _FakePrayerRepository repo;

  Future<void> pump(
    WidgetTester tester, {
    required List<PrayerRequest> requests,
    UserAccess role = UserAccess.member,
    String userId = 'u1',
  }) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    repo = _FakePrayerRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prayerRepositoryProvider.overrideWithValue(repo),
        prayerRequestsProvider.overrideWith((ref) => Stream.value(requests)),
        userRoleProvider.overrideWith((ref) => Stream.value(role)),
        currentUserIdProvider.overrideWithValue(userId),
        displayNameProvider.overrideWithValue('Ruth Banda'),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const PrayerScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the writing box is roomy, multi-line and has a length limit',
      (tester) async {
    await pump(tester, requests: const []);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, greaterThanOrEqualTo(6));
    expect(field.maxLines, greaterThan(field.minLines!));
    expect(field.maxLength, prayerRequestMaxLength);
    expect(field.keyboardType, TextInputType.multiline);

    final box = tester.getSize(find.byType(TextField));
    expect(box.height, greaterThan(150), reason: 'was a cramped 3-line box');
    expect(box.width, greaterThan(400));
  });

  testWidgets('submitting posts the request under the user\'s name', (tester) async {
    await pump(tester, requests: const []);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Healing for my mother  ');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(repo.added.single.request, 'Healing for my mother');
    expect(repo.added.single.userId, 'u1');
    expect(repo.added.single.userName, 'Ruth Banda');
    expect(find.text('Prayer request posted.'), findsOneWidget);
  });

  testWidgets('a new request is private to the Pastor', (tester) async {
    await pump(tester, requests: const []);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // For now there is no choice to make, and the dialog says who reads it.
    expect(find.byType(DropdownButtonFormField<PrayerAudience>), findsNothing);
    expect(find.text('Only the Pastor (and you) can read this.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Please pray for my exams');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(repo.added.single.audience, PrayerAudience.pastor);
  }, skip: prayerSharingChoiceEnabled);

  testWidgets('with sharing on, a new request starts private and says what it means',
      (tester) async {
    await pump(tester, requests: const []);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Pastor only'), findsOneWidget);
    expect(find.text('Only the Pastor (and you) can read this.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Please pray for my exams');
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(repo.added.single.audience, PrayerAudience.pastor);
  }, skip: !prayerSharingChoiceEnabled);

  for (final choice in const {
    'Pastor and Elders': PrayerAudience.pastorElders,
    'All leaders': PrayerAudience.leaders,
  }.entries) {
    testWidgets('a member can choose "${choice.key}"', (tester) async {
      await pump(tester, requests: const []);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Prayer for my family');
      await tester.tap(find.text('Pastor only'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice.key).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(repo.added.single.audience, choice.value);
    }, skip: !prayerSharingChoiceEnabled);
  }

  testWidgets('each request shows who can see it', (tester) async {
    await pump(tester, requests: [
      _request('r1', 'u1', audience: PrayerAudience.pastorElders),
    ]);
    expect(find.text('Pastor and Elders'), findsOneWidget);
  }, skip: !prayerSharingChoiceEnabled);

  testWidgets('while sharing is off every request reads as Pastor only',
      (tester) async {
    await pump(tester, requests: [
      _request('r1', 'u1', audience: PrayerAudience.leaders),
      _request('r2', 'u1', audience: PrayerAudience.pastorElders),
    ]);
    expect(find.text('Pastor only'), findsNWidgets(2));
    expect(find.text('All leaders'), findsNothing);
    expect(find.text('Pastor and Elders'), findsNothing);
  }, skip: prayerSharingChoiceEnabled);

  testWidgets('the author can change who sees a request', (tester) async {
    await pump(tester, requests: [_request('r1', 'u1')]);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    // The dialog opens with the request's current audience selected.
    await tester.tap(find.text('Pastor only').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All leaders').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.edits.single, ['r1', 'Pray for my family', PrayerAudience.leaders]);
  }, skip: !prayerSharingChoiceEnabled);

  testWidgets('an empty request is not submitted', (tester) async {
    await pump(tester, requests: const []);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    expect(find.text('Please write something'), findsOneWidget);
    expect(repo.added, isEmpty);
  });

  testWidgets('a member can edit their own request', (tester) async {
    await pump(tester, requests: [_request('r1', 'u1')]);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Pray for my family'); // pre-filled

    await tester.enterText(find.byType(TextField), 'Pray for my family and job');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    // While sharing is off an edit changes the wording only, never the audience.
    expect(repo.edits.single, [
      'r1',
      'Pray for my family and job',
      prayerSharingChoiceEnabled ? PrayerAudience.pastor : null,
    ]);
  });

  testWidgets('saving an unchanged request does nothing', (tester) async {
    await pump(tester, requests: [_request('r1', 'u1')]);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.edits, isEmpty);
  });

  testWidgets('a member can mark their own request answered', (tester) async {
    await pump(tester, requests: [_request('r1', 'u1')]);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark as answered'));
    await tester.pumpAndSettle();
    expect(repo.statuses.single, ['r1', 'answered']);
  });

  testWidgets('a member can delete their own request, after confirming',
      (tester) async {
    await pump(tester, requests: [_request('r1', 'u1')]);
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(repo.deleted, isEmpty, reason: 'must confirm first');

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(repo.deleted.single, 'r1');
  });

  testWidgets('the Pastor can mark or delete anyone\'s request but not reword it',
      (tester) async {
    await pump(
      tester,
      requests: [_request('r2', 'someone-else')],
      role: const UserAccess({UserRole.pastor}),
    );
    await tester.tap(find.byTooltip('Options'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Mark as answered'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('a member sees no options on a request that is not theirs',
      (tester) async {
    await pump(tester, requests: [_request('r3', 'someone-else')]);
    expect(find.byTooltip('Options'), findsNothing);
  });

  group('the Pastor sharing a request so leaders can pray', () {
    const pastor = UserAccess({UserRole.pastor});

    Future<void> menu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Options'));
      await tester.pumpAndSettle();
    }

    test('only the Pastor may choose what is shared', () {
      expect(UserRole.values.where((r) => UserAccess({r}).canSharePrayers).toList(),
          [UserRole.pastor]);
    });

    test('Elders read both kinds; Deacons and Deaconesses only what is for leaders', () {
      expect(const UserAccess({UserRole.elder}).readablePrayerShares,
          {PrayerShare.elders, PrayerShare.leaders});
      for (final r in [UserRole.deacon, UserRole.deaconess]) {
        expect(UserAccess({r}).readablePrayerShares, {PrayerShare.leaders}, reason: r.name);
      }
      for (final r in [
        UserRole.member,
        UserRole.secretariat,
        UserRole.finance,
        UserRole.admin,
        UserRole.hospitality,
        UserRole.oversight,
      ]) {
        expect(UserAccess({r}).readablePrayerShares, isEmpty, reason: r.name);
      }
    });

    testWidgets('a new request is not shareable unless its writer ticks the box', (tester) async {
      await pump(tester, requests: const []);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(find.byKey(const Key('may-share'))).value, isFalse);
      await tester.enterText(find.byType(TextField), 'Pray for my job');
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(repo.added.single.mayShare, isFalse);
      expect(repo.added.single.sharedWith, isNull);
    });

    testWidgets('ticking it allows the Pastor to share', (tester) async {
      await pump(tester, requests: const []);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Pray for my job');
      await tester.ensureVisible(find.byKey(const Key('may-share')));
      await tester.tap(find.byKey(const Key('may-share')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(repo.added.single.mayShare, isTrue);
      expect(repo.added.single.sharedWith, isNull); // allowed, not yet shared
    }, skip: prayerSharingChoiceEnabled);

    testWidgets('the writer can take the permission back', (tester) async {
      await pump(tester, requests: [_request('r1', 'u1', mayShare: true)]);
      await menu(tester);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('may-share')));
      await tester.tap(find.byKey(const Key('may-share')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repo.permissions, [false]);
    }, skip: prayerSharingChoiceEnabled);

    testWidgets('the Pastor can share with the Elders only, after confirming', (tester) async {
      await pump(tester,
          requests: [_request('r1', 'someone', mayShare: true)], role: pastor);
      expect(find.text('May be shared'), findsOneWidget);
      await menu(tester);
      await tester.tap(find.text('Share with Elders only'));
      await tester.pumpAndSettle();
      expect(find.textContaining('visible to the Elders'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.shares, isEmpty);

      await menu(tester);
      await tester.tap(find.text('Share with Elders only'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-share')));
      await tester.pumpAndSettle();
      expect(repo.shares.single, ['r1', PrayerShare.elders]);
      expect(find.text('Shared with Elders only.'), findsOneWidget);
    });

    testWidgets('or with the leaders', (tester) async {
      await pump(tester,
          requests: [_request('r1', 'someone', mayShare: true)], role: pastor);
      await menu(tester);
      await tester.tap(find.text('Share with Leaders'));
      await tester.pumpAndSettle();
      expect(find.textContaining('the Elders, Deacons and Deaconesses'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-share')));
      await tester.pumpAndSettle();
      expect(repo.shares.single, ['r1', PrayerShare.leaders]);
    });

    testWidgets('a request its writer did not allow cannot be shared', (tester) async {
      await pump(tester, requests: [_request('r1', 'someone')], role: pastor);
      expect(find.text('Not to be shared'), findsOneWidget);
      await menu(tester);
      expect(find.textContaining('Share with'), findsNothing);
      expect(find.text('Stop sharing'), findsNothing);
    });

    testWidgets('a shared one shows with whom, and can be changed or stopped', (tester) async {
      await pump(tester,
          requests: [
            _request('r1', 'someone', mayShare: true, sharedWith: PrayerShare.elders)
          ],
          role: pastor);
      expect(find.text('Shared: Elders only'), findsOneWidget);
      await menu(tester);
      expect(find.text('Share with Elders only'), findsNothing); // already is
      expect(find.text('Share with Leaders'), findsOneWidget);
      await tester.tap(find.text('Stop sharing'));
      await tester.pumpAndSettle();
      expect(repo.shares.single, ['r1', null]);
      expect(find.textContaining('Sharing stopped'), findsOneWidget);
    });

    testWidgets('no one else can share, not even the Admin', (tester) async {
      await pump(tester,
          requests: [_request('r1', 'u1', mayShare: true)],
          role: const UserAccess({UserRole.admin}));
      await menu(tester);
      expect(find.textContaining('Share with'), findsNothing);
    });

    testWidgets('an Elder can read what is shared, see whose it is, and change nothing', (tester) async {
      await pump(tester,
          requests: [
            _request('r1', 'someone', mayShare: true, sharedWith: PrayerShare.elders)
          ],
          role: const UserAccess({UserRole.elder}));
      expect(find.text('Pray for my family'), findsOneWidget);
      expect(find.text('From: Owner someone'), findsOneWidget);
      expect(find.text('Shared: Elders only'), findsOneWidget);
      expect(find.byTooltip('Options'), findsNothing);
    }, skip: prayerSharingChoiceEnabled);

    testWidgets('a leader with nothing shared is told so', (tester) async {
      await pump(tester, requests: const [], role: const UserAccess({UserRole.deacon}));
      expect(find.textContaining('Nothing has been shared with you yet'), findsOneWidget);
    }, skip: prayerSharingChoiceEnabled);

    testWidgets('the writer is told when they have allowed sharing', (tester) async {
      await pump(tester, requests: [_request('r1', 'u1', mayShare: true)]);
      expect(find.text('You allow the Pastor to share this'), findsOneWidget);
    });
  });
}
