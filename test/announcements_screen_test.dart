import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/providers/user_role_provider.dart';
import 'package:church_cms/core/theme/app_theme.dart';
import 'package:church_cms/features/announcements/screens/announcements_screen.dart';
import 'package:church_cms/models/announcement.dart';
import 'package:church_cms/repositories/announcements_repository.dart';
import 'package:church_cms/repositories/repository_providers.dart';

class _FakeRepository implements AnnouncementsRepository {
  final changed = <(String, String, String, String)>[];
  Object? failWith;

  @override
  Future<void> change(String id,
      {required String title,
      required String content,
      required String targetAudience}) async {
    if (failWith != null) throw failWith!;
    changed.add((id, title, content, targetAudience));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeRepository repo;

  Future<void> pump(WidgetTester tester, List<Announcement> items,
      {UserRole role = UserRole.admin}) async {
    repo = _FakeRepository();
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        announcementsProvider.overrideWith((ref) => Stream.value(items)),
        announcementsRepositoryProvider.overrideWithValue(repo),
        userRoleProvider
            .overrideWith((ref) => Stream.value(UserAccess({role}))),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const AnnouncementsScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the writing box is roomy, multi-line and has a length limit',
      (tester) async {
    await pump(tester, const []);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final content = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Content'));
    expect(content.minLines, greaterThanOrEqualTo(6));
    expect(content.maxLines, greaterThan(content.minLines!));
    expect(content.maxLength, announcementMaxLength);
    expect(content.keyboardType, TextInputType.multiline);

    final box = tester.getSize(find.widgetWithText(TextField, 'Content'));
    expect(box.height, greaterThan(150), reason: 'was a cramped 3-line box');
    expect(box.width, greaterThan(400));
  });

  const notice = Announcement(
      id: 'a1',
      title: 'Sunday service at 9',
      content: 'Service starts at 8 on Sunday.',
      createdBy: 'Admin',
      targetAudience: 'all');

  group('correcting an announcement', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('edit-announcement-a1')));
      await tester.pumpAndSettle();
    }

    testWidgets('opens with what was written, and saves the correction',
        (tester) async {
      await pump(tester, [notice]);
      await open(tester);
      expect(find.text('Edit Announcement'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Sunday service at 9'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Service starts at 8 on Sunday.'),
          findsOneWidget);
      await tester.enterText(find.byKey(const Key('edit-announcement-content')),
          '  Service starts at 9 on Sunday.  ');
      await tester.tap(find.byKey(const Key('save-announcement-edit')));
      await tester.pumpAndSettle();
      expect(repo.changed.single,
          ('a1', 'Sunday service at 9', 'Service starts at 9 on Sunday.', 'all'));
      expect(find.text('Announcement updated.'), findsOneWidget);
    });

    testWidgets('the audience can be corrected too', (tester) async {
      await pump(tester, [notice]);
      await open(tester);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leaders only').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-announcement-edit')));
      await tester.pumpAndSettle();
      expect(repo.changed.single.$4, 'leaders');
    });

    testWidgets('it cannot be saved with the title or words emptied',
        (tester) async {
      await pump(tester, [notice]);
      await open(tester);
      await tester.enterText(find.byKey(const Key('edit-announcement-title')), '');
      await tester.tap(find.byKey(const Key('save-announcement-edit')));
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsOneWidget);
      expect(repo.changed, isEmpty);
    });

    testWidgets('cancelling changes nothing', (tester) async {
      await pump(tester, [notice]);
      await open(tester);
      await tester.enterText(
          find.byKey(const Key('edit-announcement-content')), 'Something else');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.changed, isEmpty);
      expect(find.text('Edit Announcement'), findsNothing);
    });

    testWidgets('a failed save says so', (tester) async {
      await pump(tester, [notice]);
      repo.failWith = Exception('offline');
      await open(tester);
      await tester.tap(find.byKey(const Key('save-announcement-edit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing was changed'), findsOneWidget);
    });

    testWidgets('a corrected announcement says so', (tester) async {
      await pump(tester, [
        Announcement(
            id: 'a1',
            title: 'Sunday service at 9',
            content: 'Service starts at 9.',
            createdBy: 'Admin',
            targetAudience: 'all',
            createdAt: DateTime(2026, 12, 6),
            editedAt: DateTime(2026, 12, 7)),
      ]);
      expect(find.textContaining('edited'), findsOneWidget);
    });

    testWidgets('only those who may post see the Edit button', (tester) async {
      await pump(tester, [notice], role: UserRole.member);
      expect(find.byKey(const Key('edit-announcement-a1')), findsNothing);
      expect(find.byTooltip('Delete'), findsNothing);
    });

    for (final role in [UserRole.elder, UserRole.deacon, UserRole.pastor, UserRole.secretariat]) {
      testWidgets('${role.name} can correct one', (tester) async {
        await pump(tester, [notice], role: role);
        expect(find.byKey(const Key('edit-announcement-a1')), findsOneWidget);
      });
    }
  });

  testWidgets('a long announcement is shown in full, not cut off',
      (tester) async {
    final longText = List.generate(40, (i) => 'Line number $i of the notice.').join('\n');
    await pump(tester, [
      Announcement(
          id: 'a1',
          title: 'Big notice',
          content: longText,
          createdBy: 'Admin',
          targetAudience: 'all'),
    ]);
    expect(find.textContaining('Line number 39 of the notice.'), findsOneWidget);
    expect(find.textContaining('Line number 0 of the notice.'), findsOneWidget);
  });
}
