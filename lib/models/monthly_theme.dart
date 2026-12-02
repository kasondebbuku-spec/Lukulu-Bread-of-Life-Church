import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/daily_verses.dart';

/// The church's theme for one month, shown on Home.
class MonthlyTheme {
  const MonthlyTheme({
    required this.theme,
    required this.year,
    required this.month,
    this.scripture = '',
    this.message = '',
    this.updatedByName = '',
    this.updatedAt,
    this.posterAsset = '',
    this.verses = const [],
  });

  final String theme;
  final int year;

  /// 1 (January) to 12 (December).
  final int month;

  /// Where it is written, such as a book, chapter and verse.
  final String scripture;

  /// The verse itself, or a few words about the theme.
  final String message;
  final String updatedByName;
  final DateTime? updatedAt;

  /// The church's poster for a theme that came with the app, shown as it is
  /// instead of the words. Empty for a theme typed into the app.
  final String posterAsset;

  /// The month's daily verses, typed in with the theme: Home shows one each day,
  /// in this order. Empty means the month has none of its own.
  final List<DailyVerse> verses;

  /// Themes that came with the app, so a month shows even before anyone has
  /// typed it in. One saved in the app for the same month replaces it.
  static const builtIn = [
    // From the church's December 2026 poster.
    MonthlyTheme(
      theme: 'Thanking God for Abundance of Rain',
      scripture: 'Genesis 8:22',
      message:
          '"While the earth remains, seed time and harvest, cold and heat, winter and summer, and day and night, shall not cease."',
      year: 2026,
      month: 12,
      posterAsset: 'assets/images/theme_2026_12.jpg',
    ),
  ];

  /// What to show on [day]: the saved theme if it is for that month, otherwise
  /// one that came with the app, otherwise nothing.
  static MonthlyTheme? shownOn(DateTime day, MonthlyTheme? saved) {
    if (saved != null && saved.isFor(day)) return saved;
    for (final t in builtIn) {
      if (t.isFor(day)) return t;
    }
    return null;
  }

  /// The verses typed in for the month [day] falls in: only from a theme saved
  /// for that same month, so last month's verses are never shown again.
  static List<DailyVerse> versesOn(DateTime day, MonthlyTheme? saved) =>
      saved != null && saved.isFor(day) ? saved.verses : const [];

  static const themeMax = 150;
  static const scriptureMax = 150;
  static const messageMax = 800;

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December',
  ];

  static String monthName(int month) => _monthNames[month - 1];

  String get monthLabel => '${monthName(month)} $year';

  /// A theme is shown only in its own month, so last month's is never passed
  /// off as this month's.
  bool isFor(DateTime day) => day.year == year && day.month == month;

  /// Null if what is saved is not a usable theme.
  static MonthlyTheme? fromMap(Map<String, dynamic> data) {
    String text(String key) => data[key] is String ? data[key] as String : '';
    final year = data['year'], month = data['month'];
    if (text('theme').isEmpty ||
        year is! int ||
        month is! int ||
        month < 1 ||
        month > 12) {
      return null;
    }
    final at = data['updatedAt'];
    final saved = data['verses'];
    final verses = <DailyVerse>[
      if (saved is List)
        for (final v in saved)
          if (v is Map &&
              v['text'] is String &&
              v['reference'] is String &&
              (v['text'] as String).trim().isNotEmpty &&
              (v['reference'] as String).trim().isNotEmpty)
            DailyVerse(v['text'] as String, v['reference'] as String),
    ];
    return MonthlyTheme(
      verses: verses,
      theme: text('theme'),
      year: year,
      month: month,
      scripture: text('scripture'),
      message: text('message'),
      updatedByName: text('updatedByName'),
      updatedAt: at is Timestamp ? at.toDate() : null,
    );
  }

  /// What is saved, apart from who saved it and when.
  Map<String, dynamic> toContentMap() => {
        'theme': theme,
        'year': year,
        'month': month,
        'scripture': scripture,
        'message': message,
        'verses': [
          for (final v in verses) {'text': v.text, 'reference': v.reference}
        ],
      };
}
