import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/constants/daily_verses.dart';
import 'package:church_cms/core/utils/greeting.dart';

void main() {
  group('verses typed in with a theme', () {
    const typed = [
      DailyVerse('First verse.', 'Psalm 1:1'),
      DailyVerse('Second verse.', 'Psalm 2:2'),
      DailyVerse('Third verse.', 'Psalm 3:3'),
    ];

    test('are shown one a day in order, and start again from the top', () {
      expect(verseForDate(DateTime(2027, 2, 1), typed: typed), typed[0]);
      expect(verseForDate(DateTime(2027, 2, 2), typed: typed), typed[1]);
      expect(verseForDate(DateTime(2027, 2, 3), typed: typed), typed[2]);
      expect(verseForDate(DateTime(2027, 2, 4), typed: typed), typed[0]);
    });

    test('come before the verses that came with the app', () {
      expect(verseForDate(DateTime(2026, 12, 5), typed: typed), typed[1]);
    });

    test('with none, the month keeps its own or the general verses', () {
      expect(verseForDate(DateTime(2026, 12, 1)), themedVerses[202612]![0]);
      expect(dailyVerses, contains(verseForDate(DateTime(2027, 2, 1))));
    });

    test('are read one to a line, with a short or long dash', () {
      final r = DailyVerse.parseLines(
          'The LORD is my shepherd; I shall not want. - Psalm 23:1\n'
          '\n'
          'Rejoice evermore. \u2014 1 Thessalonians 5:16-18\r\n'
          '  Trust in the LORD \u2013 Proverbs 3:5  ');
      expect(r.problem, isNull);
      expect(r.verses.map((v) => v.reference),
          ['Psalm 23:1', '1 Thessalonians 5:16-18', 'Proverbs 3:5']);
      expect(r.verses[0].text, 'The LORD is my shepherd; I shall not want.');
    });

    test('a dash inside the verse stays in the verse', () {
      final r = DailyVerse.parseLines('Be still - and know that I am God. - Psalm 46:10');
      expect(r.verses.single.text, 'Be still - and know that I am God.');
      expect(r.verses.single.reference, 'Psalm 46:10');
    });

    test('nothing typed is fine', () {
      expect(DailyVerse.parseLines('').problem, isNull);
      expect(DailyVerse.parseLines('  \n \n').verses, isEmpty);
    });

    test('a line with no reference is named', () {
      final r = DailyVerse.parseLines('Psalm 23:1 - The LORD is my shepherd.\nJust some words');
      expect(r.problem, contains('Line 2'));
      expect(r.verses, isEmpty);
    });

    test('too long, or too many, are refused', () {
      expect(DailyVerse.parseLines('${'a' * 401} - John 1:1').problem, contains('Line 1'));
      expect(DailyVerse.parseLines('Word - ${'b' * 61}').problem, contains('Line 1'));
      final many = List.generate(32, (i) => 'Verse $i - Psalm ${i + 1}').join('\n');
      expect(DailyVerse.parseLines(many).problem, contains('at most 31'));
    });

    test('are written back as they were typed', () {
      final lines = DailyVerse.toLines(typed);
      expect(DailyVerse.parseLines(lines).verses.map((v) => v.text),
          typed.map((v) => v.text));
    });
  });

  group('December 2026 follows the theme', () {
    final month = [
      for (var d = 1; d <= 31; d++) verseForDate(DateTime(2026, 12, d, 7))
    ];

    test('with a different verse every day, from the poster verse on the 1st',
        () {
      expect(month.map((v) => v.reference).toSet(), hasLength(31));
      expect(month.first.reference, 'Genesis 8:22');
      expect(month[1].text, contains('abundance of rain'));
      expect(month[24].reference, '2 Corinthians 9:15'); // Christmas Day
      expect(month.last.reference, 'Psalm 65:11'); // crowns the year
    });

    test('every one of them from the December list', () {
      expect(month, themedVerses[202612]);
      for (final v in month) {
        expect(v.text.trim(), isNotEmpty);
      }
    });

    test('other months and other Decembers keep the general verses', () {
      for (final day in [
        DateTime(2026, 11, 30),
        DateTime(2027, 1, 1),
        DateTime(2025, 12, 5),
        DateTime(2027, 12, 5),
      ]) {
        expect(dailyVerses, contains(verseForDate(day)), reason: '$day');
      }
    });
  });

  test('greeting follows the time of day', () {
    expect(greetingFor(DateTime(2026, 10, 9, 6)), 'Good Morning');
    expect(greetingFor(DateTime(2026, 10, 9, 12)), 'Good Afternoon');
    expect(greetingFor(DateTime(2026, 10, 9, 16, 59)), 'Good Afternoon');
    expect(greetingFor(DateTime(2026, 10, 9, 17)), 'Good Evening');
  });

  test('daily verse is stable within a day and rotates across days', () {
    final morning = verseForDate(DateTime(2026, 10, 9, 6));
    final night = verseForDate(DateTime(2026, 10, 9, 22));
    expect(morning.reference, night.reference);

    final nextDay = verseForDate(DateTime(2026, 10, 10));
    expect(nextDay.reference, isNot(morning.reference));
  });

  test('every year day maps to a verse', () {
    for (var d = 0; d < 366; d++) {
      expect(verseForDate(DateTime(2028, 1, 1).add(Duration(days: d))).text,
          isNotEmpty);
    }
  });
}
