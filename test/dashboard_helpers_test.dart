import 'package:flutter_test/flutter_test.dart';
import 'package:church_cms/core/constants/daily_verses.dart';
import 'package:church_cms/core/utils/greeting.dart';

void main() {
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
