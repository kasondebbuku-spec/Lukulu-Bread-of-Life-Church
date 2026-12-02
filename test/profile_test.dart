// These stand-ins have to implement Firebase's sealed classes to replace them.
// ignore_for_file: subtype_of_sealed_class
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/auth_providers.dart';
import 'package:church_cms/core/providers/current_user_provider.dart';
import 'package:church_cms/core/providers/firebase_providers.dart';
import 'package:church_cms/core/providers/profile_providers.dart';
import 'package:church_cms/core/providers/user_profile_provider.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/account/screens/profile_screen.dart';
import 'package:church_cms/features/account/widgets/add_phone_banner.dart';
import 'package:church_cms/features/members/screens/account_roles_screen.dart';
import 'package:church_cms/models/ministry_position.dart';
import 'package:church_cms/screens/auth_screen.dart';
import 'package:church_cms/services/auth_service.dart';
import 'package:church_cms/services/profile_service.dart';
import 'package:church_cms/services/role_request_service.dart';

const _phoneLogin = '260971234567@phone.lukulu-bread-of-life.app';

// ---- a small stand-in for Firestore ----
class _Store {
  final docs = <String, Map<String, dynamic>>{};

  /// What a committed batch did, e.g. `update users/u1`.
  final log = <String>[];
}

class _Snapshot implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this._data);
  final Map<String, dynamic>? _data;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data == null ? null : {..._data!};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Doc implements DocumentReference<Map<String, dynamic>> {
  _Doc(this.store, this.at);
  final _Store store;
  final String at;
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) async =>
      _Snapshot(store.docs[at]);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Collection implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.store, this.name);
  final _Store store;
  final String name;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Doc(store, '$name/$path');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Batch implements WriteBatch {
  _Batch(this.store);
  final _Store store;
  final _steps = <void Function()>[];

  @override
  void update(DocumentReference document, Map<Object, Object?> data) =>
      _steps.add(() {
        final at = (document as _Doc).at;
        store.log.add('update $at');
        final target = store.docs[at]!;
        data.forEach((k, v) {
          // a phone being removed arrives as a delete() marker
          if (v is FieldValue && k == 'phone') {
            target.remove(k);
          } else {
            target[k as String] = v;
          }
        });
      });

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _steps.add(() {
        final at = (document as _Doc).at;
        store.log.add('set $at');
        store.docs[at] = {...data as Map<String, dynamic>};
      });

  @override
  void delete(DocumentReference document) => _steps.add(() {
        final at = (document as _Doc).at;
        store.log.add('delete $at');
        store.docs.remove(at);
      });

  @override
  Future<void> commit() async {
    for (final s in _steps) {
      s();
    }
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Firestore implements FirebaseFirestore {
  _Firestore(this.store);
  final _Store store;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(store, path);
  @override
  WriteBatch batch() => _Batch(store);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _User implements User {
  _User(this.address);
  final String address;
  @override
  String? get email => address;
  @override
  String get uid => 'u1';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeProfiles implements ProfileService {
  final saved = <List<String?>>[];
  bool failing = false;
  @override
  Future<void> save(
      {required String uid, required String name, required String? phone}) async {
    if (failing) throw StateError('offline');
    saved.add([uid, name, phone]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _SignUps implements AuthService {
  final calls = <({String email, String? phone, String? contact})>[];
  @override
  Future<User?> signUp(String email, String password, String name,
      {Set<UserRole> requestedRoles = const {},
      MinistryPosition? requestedPosition,
      String? phone,
      String? contactPhone}) async {
    calls.add((email: email, phone: phone, contact: contactPhone));
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoDecisions implements RoleRequestService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void _tall(WidgetTester tester, [double width = 600]) {
  tester.view.physicalSize = Size(width, 1700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('saving your details', () {
    _Store storeWith(Map<String, dynamic> user, {bool listed = false}) {
      final s = _Store();
      s.docs['users/u1'] = user;
      if (listed) {
        s.docs['leaders/u1'] = {'name': user['name'], 'roles': ['elder'], 'positions': []};
      }
      return s;
    }

    Future<void> save(_Store s, {String name = 'Mary Banda', String? phone = '260971234567'}) =>
        ProfileService(_Firestore(s)).save(uid: 'u1', name: name, phone: phone);

    test('an ordinary member changes only their own profile', () async {
      final s = storeWith({'name': 'Mary', 'role': 'member', 'email': 'mary@x.org'});
      await save(s);
      expect(s.log, ['update users/u1']);
      expect(s.docs['users/u1']!['name'], 'Mary Banda');
      expect(s.docs['users/u1']!['phone'], '260971234567');
    });

    test('a listed leader\'s directory name and contact are updated with it', () async {
      final s = storeWith(
          {'name': 'Mary', 'roles': ['elder'], 'email': 'mary@x.org'}, listed: true);
      await save(s);
      expect(s.log,
          ['update users/u1', 'update leaders/u1', 'set leader_contacts/u1', 'set leader_numbers/u1']);
      expect(s.docs['leaders/u1']!['name'], 'Mary Banda');
      expect(s.docs['leaders/u1']!['roles'], ['elder']); // untouched
      expect(s.docs['leader_contacts/u1']!['phone'], '260971234567');
      expect(s.docs['leader_contacts/u1']!['email'], 'mary@x.org');
      // Members may see the number, never the email.
      expect(s.docs['leader_numbers/u1']!['phone'], '260971234567');
      expect(s.docs['leader_numbers/u1']!.containsKey('email'), isFalse);
    });

    test('a leader not yet listed does not add themselves to the directory', () async {
      final s = storeWith({'name': 'Mary', 'roles': ['deacon'], 'email': 'mary@x.org'});
      await save(s);
      expect(s.docs.containsKey('leaders/u1'), isFalse);
      expect(s.docs['leader_contacts/u1']!['phone'], '260971234567');
    });

    test('a ministry leader counts as a leader', () async {
      final s = storeWith({
        'name': 'Ruth',
        'role': 'member',
        'email': 'ruth@x.org',
        'positions': {'choir': {'ministry': 'Choir', 'title': 'Leader'}},
      });
      await save(s, name: 'Ruth Banda');
      expect(s.docs['leader_contacts/u1']!['phone'], '260971234567');
    });

    test('a phone account never publishes its made-up email', () async {
      final s = storeWith({'name': 'John', 'roles': ['elder'], 'email': _phoneLogin}, listed: true);
      await save(s, name: 'John Phiri', phone: '260966111222');
      expect(s.docs['leader_contacts/u1']!.containsKey('email'), isFalse);
      expect(s.docs['leader_contacts/u1']!['phone'], '260966111222');
    });

    test('removing the number removes it, and an empty contact entry goes too', () async {
      final s = storeWith(
          {'name': 'John', 'roles': ['elder'], 'email': _phoneLogin, 'phone': '260971234567'},
          listed: true);
      s.docs['leader_contacts/u1'] = {'phone': '260971234567'};
      s.docs['leader_numbers/u1'] = {'phone': '260971234567'};
      await save(s, phone: null);
      expect(s.docs['users/u1']!.containsKey('phone'), isFalse);
      expect(s.docs.containsKey('leader_contacts/u1'), isFalse);
      expect(s.docs.containsKey('leader_numbers/u1'), isFalse);
    });

    test('never changes roles', () async {
      final s = storeWith({'name': 'Mary', 'roles': ['elder'], 'email': 'mary@x.org'}, listed: true);
      await save(s);
      expect(s.docs['users/u1']!['roles'], ['elder']);
    });
  });

  group('My profile', () {
    Future<_FakeProfiles> open(
      WidgetTester tester, {
      Map<String, dynamic> data = const {'name': 'Mary Banda', 'phone': '260971234567'},
      UserAccess access = const UserAccess({UserRole.elder}),
      String email = 'mary@x.org',
      _FakeProfiles? service,
    }) async {
      _tall(tester);
      final profiles = service ?? _FakeProfiles();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          profileServiceProvider.overrideWithValue(profiles),
          userProfileProvider.overrideWith((ref) => Stream.value(data)),
          userRoleProvider.overrideWith((ref) => Stream.value(access)),
          authStateChangesProvider.overrideWith((ref) => Stream.value(_User(email))),
          currentUserIdProvider.overrideWithValue('u1'),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const ProfileScreen()),
      ));
      await tester.pumpAndSettle();
      return profiles;
    }

    String boxText(WidgetTester tester, String key) =>
        tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('save-profile')));
      await tester.pumpAndSettle();
    }

    testWidgets('shows what is saved, and how you log in', (tester) async {
      await open(tester);
      expect(boxText(tester, 'profile-name'), 'Mary Banda');
      expect(boxText(tester, 'profile-phone'), '+260 97 123 4567');
      expect(find.text('You log in with mary@x.org'), findsOneWidget);
      expect(find.byKey(const Key('login-number-note')), findsNothing);
      expect(find.textContaining('Church members and other leaders can see this number'), findsOneWidget);
    });

    testWidgets('saves a changed name and number, tidied', (tester) async {
      final profiles = await open(tester);
      await tester.enterText(find.byKey(const Key('profile-name')), '  Mary Phiri ');
      await tester.enterText(find.byKey(const Key('profile-phone')), '0966 111-222');
      await save(tester);
      expect(profiles.saved.single, ['u1', 'Mary Phiri', '260966111222']);
      expect(find.text('Your details are saved.'), findsOneWidget);
      expect(boxText(tester, 'profile-phone'), '+260 96 611 1222');
    });

    testWidgets('an empty number removes it', (tester) async {
      final profiles = await open(tester);
      await tester.enterText(find.byKey(const Key('profile-phone')), '');
      await save(tester);
      expect(profiles.saved.single[2], isNull);
    });

    testWidgets('a wrong number or empty name is not saved', (tester) async {
      final profiles = await open(tester);
      await tester.enterText(find.byKey(const Key('profile-name')), '   ');
      await tester.enterText(find.byKey(const Key('profile-phone')), '09711');
      await save(tester);
      expect(find.text('Enter your name'), findsOneWidget);
      expect(find.textContaining('Too short'), findsOneWidget);
      expect(profiles.saved, isEmpty);
    });

    testWidgets('a failure says nothing was changed', (tester) async {
      await open(tester, service: _FakeProfiles()..failing = true);
      await save(tester);
      expect(find.byKey(const Key('profile-error')), findsOneWidget);
    });

    testWidgets('a phone account is told its login number stays the same', (tester) async {
      await open(tester, email: _phoneLogin);
      expect(find.text('You log in with +260 97 123 4567'), findsOneWidget);
      expect(find.byKey(const Key('login-number-note')), findsOneWidget);
      expect(find.textContaining('@phone.'), findsNothing);
    });

    testWidgets('an ordinary member is told members cannot see the number', (tester) async {
      await open(tester, access: UserAccess.member);
      expect(find.text('Ordinary members cannot see this number.'), findsOneWidget);
    });

    testWidgets('links to Change password', (tester) async {
      await open(tester);
      expect(find.text('Change password'), findsOneWidget);
      expect(find.text('Ask for a role or ministry position'), findsOneWidget);
    });
  });

  group('asking a leader for a number', () {
    Future<void> pump(WidgetTester tester, Map<String, dynamic> data, UserAccess access) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          userProfileProvider.overrideWith((ref) => Stream.value(data)),
          userRoleProvider.overrideWith((ref) => Stream.value(access)),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme, home: const Scaffold(body: AddPhoneBanner())),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows to a leader without one', (tester) async {
      await pump(tester, {'name': 'M'}, const UserAccess({UserRole.deacon}));
      expect(find.byKey(const Key('add-phone-banner')), findsOneWidget);
    });
    testWidgets('goes once they have one', (tester) async {
      await pump(tester, {'phone': '260971234567'}, const UserAccess({UserRole.deacon}));
      expect(find.byKey(const Key('add-phone-banner')), findsNothing);
    });
    testWidgets('never shows to an ordinary member', (tester) async {
      await pump(tester, {'name': 'M'}, UserAccess.member);
      expect(find.byKey(const Key('add-phone-banner')), findsNothing);
    });
  });

  group('the phone number at sign-up', () {
    Future<_SignUps> openSignUp(WidgetTester tester) async {
      _tall(tester, 500);
      final auth = _SignUps();
      await tester.pumpWidget(ProviderScope(
        overrides: [authServiceProvider.overrideWithValue(auth)],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const AuthScreen()),
      ));
      await tester.tap(find.text('Need an account? Sign up'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Full Name'), 'Mary');
      await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'secret1');
      return auth;
    }

    final mainBox = find.widgetWithText(TextFormField, 'Email or phone number');
    final contactBox = find.byKey(const Key('contact-phone'));

    Future<void> tickElder(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('role-chip-elder')));
      await tester.tap(find.byKey(const Key('role-chip-elder')));
      await tester.pumpAndSettle();
    }

    Future<void> submit(WidgetTester tester) async {
      final button = find.widgetWithText(ElevatedButton, 'Sign Up');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('a leader with an email must give one', (tester) async {
      final auth = await openSignUp(tester);
      await tester.enterText(mainBox, 'mary@x.org');
      await tickElder(tester);
      await submit(tester);
      expect(find.text('Leaders need a phone number so others can reach them'), findsOneWidget);
      expect(find.text('Please check your phone number, near the top.'), findsOneWidget);
      expect(auth.calls, isEmpty);
    });

    testWidgets('and it is passed on, tidied, alongside the email', (tester) async {
      final auth = await openSignUp(tester);
      await tester.enterText(mainBox, 'mary@x.org');
      await tester.enterText(contactBox, '0966111222');
      await tickElder(tester);
      await submit(tester);
      expect(auth.calls.single, (email: 'mary@x.org', phone: null, contact: '260966111222'));
    });

    testWidgets('it is optional for an ordinary member', (tester) async {
      final auth = await openSignUp(tester);
      expect(find.text('Phone number (optional)'), findsOneWidget);
      await tester.enterText(mainBox, 'mary@x.org');
      await submit(tester);
      expect(auth.calls.single.contact, isNull);
    });

    testWidgets('a number that is given must be a real one', (tester) async {
      final auth = await openSignUp(tester);
      await tester.enterText(mainBox, 'mary@x.org');
      await tester.enterText(contactBox, '0966');
      await submit(tester);
      expect(find.textContaining('Too short'), findsOneWidget);
      expect(auth.calls, isEmpty);
    });

    testWidgets('someone signing up with a phone number is not asked twice', (tester) async {
      final auth = await openSignUp(tester);
      await tester.enterText(mainBox, '0971234567');
      await tester.pumpAndSettle();
      expect(contactBox, findsNothing);
      await tickElder(tester);
      await submit(tester);
      expect(auth.calls.single.phone, '260971234567');
      expect(auth.calls.single.contact, isNull);
    });

    testWidgets('the log-in screen does not ask for it', (tester) async {
      _tall(tester, 500);
      await tester.pumpWidget(ProviderScope(
        overrides: [authServiceProvider.overrideWithValue(_SignUps())],
        child: MaterialApp(theme: AppTheme.lightTheme, home: const AuthScreen()),
      ));
      await tester.pumpAndSettle();
      expect(contactBox, findsNothing);
    });
  });

  testWidgets('the Admin sees a requester\'s contact number', (tester) async {
    _tall(tester, 900);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        roleRequestServiceProvider.overrideWithValue(_NoDecisions()),
        userRoleProvider.overrideWith((ref) => Stream.value(const UserAccess({UserRole.admin}))),
        registeredAccountsProvider.overrideWith((ref) => Stream.value(const [
              RegisteredAccount('u1', 'Mary Phiri', 'mary@x.org', UserAccess.member,
                  requestedRoles: [UserRole.elder], contactPhone: '260966111222'),
            ])),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const AccountRolesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Contact: +260 96 611 1222'), findsOneWidget);
  });
}
