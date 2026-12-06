import 'dart:convert';
import 'dart:typed_data';

// ignore_for_file: subtype_of_sealed_class
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/profile_picture_providers.dart';
import 'package:church_cms/core/providers/profile_providers.dart';
import 'package:church_cms/core/providers/user_profile_provider.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/core/widgets/member_avatar.dart';
import 'package:church_cms/features/account/screens/profile_screen.dart';
import 'package:church_cms/repositories/profile_picture_repository.dart';
import 'package:church_cms/services/profile_service.dart';

/// A real (tiny) PNG, so the avatar can draw it.
final Uint8List _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _FakePictures implements ProfilePictureRepository {
  _FakePictures([Map<String, Uint8List>? start]) : photos = {...?start};
  final Map<String, Uint8List> photos;
  final saved = <(String, Uint8List)>[];
  final removed = <String>[];
  Object? failWith;

  @override
  Future<Uint8List?> get(String uid) async => photos[uid];

  @override
  Future<void> save(String uid, Uint8List jpeg) async {
    if (failWith != null) throw failWith!;
    saved.add((uid, jpeg));
    photos[uid] = jpeg;
  }

  @override
  Future<void> remove(String uid) async {
    if (failWith != null) throw failWith!;
    removed.add(uid);
    photos.remove(uid);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoProfiles implements ProfileService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakePictures pictures;

  Future<void> open(
    WidgetTester tester, {
    Map<String, Uint8List>? start,
    Future<Uint8List?> Function()? picker,
  }) async {
    tester.view.physicalSize = const Size(600, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    pictures = _FakePictures(start);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        profileServiceProvider.overrideWithValue(_NoProfiles()),
        userProfileProvider.overrideWith(
            (ref) => Stream.value({'name': 'Mary Banda', 'phone': '260971234567'})),
        userRoleProvider.overrideWith(
            (ref) => Stream.value(const UserAccess({UserRole.elder}))),
        authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        currentUserIdProvider.overrideWithValue('u1'),
        profilePictureRepositoryProvider.overrideWithValue(pictures),
        profilePicturePickerProvider.overrideWithValue(picker ?? () async => _png),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const ProfileScreen()),
    ));
    await tester.pumpAndSettle();
  }

  group('a photo on My profile', () {
    testWidgets('starts with their first letter, an Add button and who can see it',
        (tester) async {
      await open(tester);
      expect(find.byKey(const Key('avatar-initial')), findsOneWidget);
      expect(find.text('M'), findsOneWidget);
      expect(find.text('Add a photo'), findsOneWidget);
      expect(find.byKey(const Key('remove-photo')), findsNothing);
      expect(find.textContaining('Only you and the people who keep the Members Directory'),
          findsOneWidget);
    });

    testWidgets('choosing one saves it under their own account', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('choose-photo')));
      await tester.pumpAndSettle();
      final (uid, bytes) = pictures.saved.single;
      expect(uid, 'u1');
      expect(bytes, _png);
      expect(find.text('Your photo is saved.'), findsOneWidget);
      // It now shows, and can be changed or removed.
      expect(find.byKey(const Key('avatar-photo')), findsOneWidget);
      expect(find.text('Change photo'), findsOneWidget);
      expect(find.byKey(const Key('remove-photo')), findsOneWidget);
    });

    testWidgets('cancelling the chooser saves nothing', (tester) async {
      await open(tester, picker: () async => null);
      await tester.tap(find.byKey(const Key('choose-photo')));
      await tester.pumpAndSettle();
      expect(pictures.saved, isEmpty);
      expect(find.byKey(const Key('photo-error')), findsNothing);
      expect(find.text('Add a photo'), findsOneWidget);
    });

    testWidgets('a picture that cannot be used says why', (tester) async {
      await open(tester,
          picker: () async => throw StateError('That picture is too large to use.'));
      await tester.tap(find.byKey(const Key('choose-photo')));
      await tester.pumpAndSettle();
      expect(find.text('That picture is too large to use.'), findsOneWidget);
      expect(pictures.saved, isEmpty);
    });

    testWidgets('a failed save says so and keeps what was there', (tester) async {
      await open(tester, start: {'u1': _png});
      pictures.failWith = Exception('offline');
      await tester.tap(find.byKey(const Key('choose-photo')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not save your photo'), findsOneWidget);
      expect(find.byKey(const Key('avatar-photo')), findsOneWidget);
    });

    testWidgets('an existing photo shows, and can be removed', (tester) async {
      await open(tester, start: {'u1': _png});
      expect(find.byKey(const Key('avatar-photo')), findsOneWidget);
      expect(find.text('Change photo'), findsOneWidget);
      await tester.tap(find.byKey(const Key('remove-photo')));
      await tester.pumpAndSettle();
      expect(pictures.removed, ['u1']);
      expect(find.text('Your photo is removed.'), findsOneWidget);
      expect(find.byKey(const Key('avatar-initial')), findsOneWidget);
      expect(find.text('Add a photo'), findsOneWidget);
    });
  });

  group('the round photo', () {
    Future<void> show(WidgetTester tester, Widget avatar,
        {Map<String, Uint8List> photos = const {}}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => Stream.value(_Me())),
          profilePictureRepositoryProvider
              .overrideWithValue(_FakePictures(photos)),
        ],
        child: MaterialApp(home: Scaffold(body: Center(child: avatar))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the first letter when there is no photo', (tester) async {
      await show(tester, const MemberAvatar(uid: 'u9', name: 'ruth banda'));
      expect(find.text('R'), findsOneWidget);
    });

    testWidgets('shows the fallback you give it, such as an icon', (tester) async {
      await show(tester,
          const MemberAvatar(uid: 'u9', name: 'Ruth', fallback: Icon(Icons.star_outline)));
      expect(find.byIcon(Icons.star_outline), findsOneWidget);
    });

    testWidgets('shows the photo, and tapping it shows it large with the name',
        (tester) async {
      await show(
          tester,
          const MemberAvatar(uid: 'u9', name: 'Ruth Banda', enlargeOnTap: true),
          photos: {'u9': _png});
      expect(find.byKey(const Key('avatar-photo')), findsOneWidget);
      await tester.tap(find.byKey(const Key('avatar-photo')));
      await tester.pumpAndSettle();
      expect(find.text('Ruth Banda'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Close'), findsNothing);
    });

    testWidgets('with no id it is the signed-in person\'s own', (tester) async {
      await show(tester, const MemberAvatar(name: 'Me'),
          photos: {'me': _png});
      expect(find.byKey(const Key('avatar-photo')), findsOneWidget);
    });

    testWidgets('an account that may not see a photo just shows the letter',
        (tester) async {
      // The database refuses: the avatar does not break.
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => Stream.value(_Me())),
          profilePictureRepositoryProvider
              .overrideWithValue(_RefusingPictures()),
        ],
        child: const MaterialApp(
            home: Scaffold(body: MemberAvatar(uid: 'u9', name: 'Ruth'))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('R'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _Me implements User {
  @override
  String get uid => 'me';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RefusingPictures implements ProfilePictureRepository {
  @override
  Future<Uint8List?> get(String uid) async => throw StateError('permission-denied');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
