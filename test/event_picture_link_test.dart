import 'dart:convert';
import 'dart:typed_data';

// ignore_for_file: subtype_of_sealed_class
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/admin_contact_providers.dart';
import 'package:church_cms/core/providers/event_picture_providers.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/events/screens/event_detail_screen.dart';
import 'package:church_cms/features/events/screens/events_screen.dart';
import 'package:church_cms/models/church_event.dart';
import 'package:church_cms/repositories/events_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

/// A real, tiny picture, so that it can be drawn.
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

ChurchEvent _event(String id,
        {String title = 'Youth Night',
        String link = '',
        bool picture = false,
        String by = '',
        DateTime? date}) =>
    ChurchEvent(
        id: id,
        title: title,
        date: date ?? DateTime.now().add(const Duration(days: 5)),
        location: 'Main Hall',
        registerLink: link,
        hasPicture: picture,
        createdByUid: by);

class _Me implements User {
  _Me(this.uid);
  @override
  final String uid;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRepository implements EventsRepository {
  final added = <(ChurchEvent, Uint8List?)>[];
  final changed = <(String, ChurchEvent, Uint8List?, bool)>[];
  final pictures = <String, Uint8List>{};
  Object? failWith;

  @override
  Future<void> addWithPicture(ChurchEvent event, {Uint8List? picture}) async {
    if (failWith != null) throw failWith!;
    added.add((event, picture));
  }

  @override
  Future<void> change(String id, ChurchEvent event,
      {Uint8List? picture, bool removePicture = false}) async {
    if (failWith != null) throw failWith!;
    changed.add((id, event, picture, removePicture));
  }

  @override
  Future<Uint8List?> picture(String id) async => pictures[id];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the registration link', () {
    test('is made ready: spaces trimmed, https added when left off', () {
      expect(ChurchEvent.cleanRegisterLink('  forms.gle/abc123 '),
          'https://forms.gle/abc123');
      expect(ChurchEvent.cleanRegisterLink('https://example.org/form?id=1&x=2'),
          'https://example.org/form?id=1&x=2');
    });

    test('is refused unless it is a secure web link', () {
      for (final bad in [
        '',
        '   ',
        'http://forms.gle/abc',
        'javascript:alert(1)',
        'ftp://example.org/a',
        'https://',
        'localhost',
        'two words.com',
        'https://example.org/${'x' * 500}',
      ]) {
        expect(ChurchEvent.cleanRegisterLink(bad), isNull, reason: bad);
      }
    });

    test('is saved only when there is one, with a flag for the picture', () {
      final plain = _event('a').toMap();
      expect(plain.containsKey('registerLink'), isFalse);
      expect(plain.containsKey('hasPicture'), isFalse);
      final full = _event('b', link: 'https://forms.gle/x', picture: true).toMap();
      expect(full['registerLink'], 'https://forms.gle/x');
      expect(full['hasPicture'], true);
    });
  });

  late _FakeRepository repo;
  late List<Uri> opened;
  Future<Uint8List?> Function() picker = () async => _png;

  Future<void> pump(WidgetTester tester, Widget home,
      {UserRole role = UserRole.pastor,
      List<ChurchEvent> events = const [],
      String? me,
      bool openWorks = true}) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    opened = [];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
        authStateChangesProvider
            .overrideWith((ref) => Stream.value(me == null ? null : _Me(me))),
        eventsProvider.overrideWith((ref) => Stream.value(events)),
        eventsRepositoryProvider.overrideWithValue(repo),
        eventPicturePickerProvider.overrideWithValue(() => picker()),
        externalLinkProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return openWorks;
        }),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: home),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    repo = _FakeRepository();
    picker = () async => _png;
  });

  Future<void> openAdd(WidgetTester tester) async {
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('save-event')));
    await tester.pumpAndSettle();
  }

  group('adding an event', () {
    testWidgets('with a link left without https, and a picture', (tester) async {
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.enterText(find.byKey(const Key('event-title')), ' Youth Night ');
      await tester.enterText(
          find.byKey(const Key('event-link')), 'forms.gle/abc123');
      await tester.tap(find.byKey(const Key('event-choose-picture')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('event-picture-preview')), findsOneWidget);
      await save(tester);

      final (event, picture) = repo.added.single;
      expect(event.title, 'Youth Night');
      expect(event.registerLink, 'https://forms.gle/abc123');
      expect(picture, _png);
      expect(find.text('Event added.'), findsOneWidget);
    });

    testWidgets('with neither, as before', (tester) async {
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.enterText(find.byKey(const Key('event-title')), 'Sunday Service');
      await save(tester);
      final (event, picture) = repo.added.single;
      expect(event.registerLink, '');
      expect(picture, isNull);
    });

    testWidgets('a link that is not secure or not a link is refused',
        (tester) async {
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.enterText(find.byKey(const Key('event-title')), 'x');
      await tester.enterText(
          find.byKey(const Key('event-link')), 'http://forms.gle/abc');
      await save(tester);
      expect(find.text('Use a link that starts with https://'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('event-link')), 'not a link');
      await save(tester);
      expect(find.textContaining('does not look like a web link'), findsOneWidget);
      expect(repo.added, isEmpty);
    });

    testWidgets('a picture can be taken out again before saving',
        (tester) async {
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.tap(find.byKey(const Key('event-choose-picture')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('event-remove-picture')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('event-picture-preview')), findsNothing);
      await tester.enterText(find.byKey(const Key('event-title')), 'x');
      await save(tester);
      expect(repo.added.single.$2, isNull);
    });

    testWidgets('cancelling the picture chooser changes nothing',
        (tester) async {
      picker = () async => null;
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.tap(find.byKey(const Key('event-choose-picture')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('event-picture-preview')), findsNothing);
    });

    testWidgets('a picture that cannot be used says why', (tester) async {
      picker = () async => throw StateError('That file is not a picture.');
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.tap(find.byKey(const Key('event-choose-picture')));
      await tester.pumpAndSettle();
      expect(find.text('That file is not a picture.'), findsOneWidget);
      expect(find.byKey(const Key('event-picture-preview')), findsNothing);
    });

    testWidgets('a failed save says nothing was saved', (tester) async {
      repo.failWith = StateError('offline');
      await pump(tester, const EventsScreen());
      await openAdd(tester);
      await tester.enterText(find.byKey(const Key('event-title')), 'x');
      await save(tester);
      expect(find.textContaining('Nothing was saved'), findsOneWidget);
    });
  });

  group('changing an event', () {
    final withBoth = _event('e1', link: 'https://forms.gle/old', picture: true);

    testWidgets('opens with what is there, and keeps the picture by default',
        (tester) async {
      await pump(tester, const EventsScreen(), events: [withBoth]);
      await tester.tap(find.byKey(const Key('edit-event-e1')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Youth Night'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'https://forms.gle/old'),
          findsOneWidget);
      expect(find.text('The current picture stays.'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('event-link')), 'https://forms.gle/new');
      await save(tester);

      final (id, event, picture, removed) = repo.changed.single;
      expect(id, 'e1');
      expect(event.registerLink, 'https://forms.gle/new');
      expect(picture, isNull);
      expect(removed, isFalse);
    });

    testWidgets('the picture and the link can be taken away', (tester) async {
      await pump(tester, const EventsScreen(), events: [withBoth]);
      await tester.tap(find.byKey(const Key('edit-event-e1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('event-remove-picture')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('event-link')), '');
      await save(tester);
      final (_, event, picture, removed) = repo.changed.single;
      expect(event.registerLink, '');
      expect(picture, isNull);
      expect(removed, isTrue);
    });

    testWidgets('a new picture replaces the old one', (tester) async {
      await pump(tester, const EventsScreen(), events: [withBoth]);
      await tester.tap(find.byKey(const Key('edit-event-e1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('event-choose-picture')));
      await tester.pumpAndSettle();
      await save(tester);
      expect(repo.changed.single.$3, _png);
      expect(repo.changed.single.$4, isFalse);
    });

    testWidgets('only those who manage events can add or change',
        (tester) async {
      await pump(tester, const EventsScreen(),
          role: UserRole.member, events: [withBoth]);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byKey(const Key('edit-event-e1')), findsNothing);
    });
  });

  group('any leader can add events', () {
    final mineAndOthers = [
      _event('mine', title: 'My event', by: 'elder-1'),
      _event('theirs', title: 'Their event', by: 'deacon-9'),
      _event('old', title: 'Old event'),
    ];

    testWidgets('a leader sees the Add button, and records who added it',
        (tester) async {
      await pump(tester, const EventsScreen(),
          role: UserRole.elder, me: 'elder-1');
      expect(find.byType(FloatingActionButton), findsOneWidget);
      await openAdd(tester);
      await tester.enterText(find.byKey(const Key('event-title')), 'Prayer night');
      await save(tester);
      expect(repo.added.single.$1.title, 'Prayer night');
      expect(repo.added.single.$1.createdByUid, 'elder-1');
    });

    testWidgets('a leader changes and deletes only the events they added',
        (tester) async {
      await pump(tester, const EventsScreen(),
          role: UserRole.deaconess, me: 'elder-1', events: mineAndOthers);
      expect(find.byKey(const Key('edit-event-mine')), findsOneWidget);
      expect(find.byKey(const Key('edit-event-theirs')), findsNothing);
      expect(find.byKey(const Key('edit-event-old')), findsNothing);
    });

    testWidgets('the Pastor, Secretariat and Admin change every event',
        (tester) async {
      for (final role in [UserRole.pastor, UserRole.secretariat, UserRole.admin]) {
        await pump(tester, const EventsScreen(),
            role: role, me: 'someone', events: mineAndOthers);
        for (final id in ['mine', 'theirs', 'old']) {
          expect(find.byKey(Key('edit-event-$id')), findsOneWidget,
              reason: '$role $id');
        }
      }
    });

    testWidgets('a ministry leader with no church role can add an event',
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          userRoleProvider.overrideWith((ref) => Stream.value(UserAccess.fromData({
                'role': 'member',
                'positions': {
                  'choir': {'ministry': 'Choir', 'title': 'Leader'}
                },
              }))),
          authStateChangesProvider.overrideWith((ref) => Stream.value(_Me('choir-1'))),
          eventsProvider.overrideWith((ref) => Stream.value(const [])),
          eventsRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const EventsScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('a plain member still cannot', (tester) async {
      await pump(tester, const EventsScreen(),
          role: UserRole.member, me: 'elder-1', events: mineAndOthers);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byKey(const Key('edit-event-mine')), findsNothing);
    });
  });

  group('the events list', () {
    testWidgets('marks events with a picture or a link, and opens one',
        (tester) async {
      await pump(tester, const EventsScreen(), role: UserRole.member, events: [
        _event('e1', title: 'With both', link: 'https://forms.gle/x', picture: true),
        _event('e2', title: 'Plain'),
      ]);
      expect(find.text('Picture'), findsOneWidget);
      expect(find.text('Register'), findsOneWidget);
      await tester.tap(find.byKey(const Key('event-e1')));
      await tester.pumpAndSettle();
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('With both'), findsWidgets);
    });
  });

  group('one event in full', () {
    testWidgets('shows the picture, and the picture opens full screen',
        (tester) async {
      repo.pictures['e1'] = _png;
      await pump(tester,
          EventDetailScreen(event: _event('e1', picture: true)),
          role: UserRole.member);
      expect(find.byKey(const Key('event-picture')), findsOneWidget);
      await tester.tap(find.byKey(const Key('event-picture')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byKey(const Key('close-event-picture')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('the register button opens the link, and says where it goes',
        (tester) async {
      await pump(
          tester,
          EventDetailScreen(
              event: _event('e1', link: 'https://forms.gle/abc123')),
          role: UserRole.member);
      expect(find.textContaining('Opens forms.gle in your browser'),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('event-register')));
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse('https://forms.gle/abc123')]);
    });

    testWidgets('says so if the link cannot be opened', (tester) async {
      await pump(
          tester,
          EventDetailScreen(
              event: _event('e1', link: 'https://forms.gle/abc123')),
          role: UserRole.member,
          openWorks: false);
      await tester.tap(find.byKey(const Key('event-register')));
      await tester.pumpAndSettle();
      expect(find.text('Could not open the link. Please try again.'),
          findsOneWidget);
    });

    testWidgets('no button and no picture when the event has neither',
        (tester) async {
      await pump(tester, EventDetailScreen(event: _event('e1')),
          role: UserRole.member);
      expect(find.byKey(const Key('event-register')), findsNothing);
      expect(find.byKey(const Key('event-picture')), findsNothing);
      expect(find.text('Youth Night'), findsOneWidget);
      expect(find.text('Main Hall'), findsOneWidget);
    });

    testWidgets('a picture that is missing does not break the page',
        (tester) async {
      await pump(tester, EventDetailScreen(event: _event('e1', picture: true)),
          role: UserRole.member);
      expect(find.byKey(const Key('event-picture')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
