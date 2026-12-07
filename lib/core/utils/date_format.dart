const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];

/// "Wednesday" for a date. (Dart numbers Monday 1 to Sunday 7.)
String weekdayName(DateTime date) => _weekdays[date.weekday - 1];

/// Formats a date as "Jul 17, 2026" without pulling in the intl package.
String formatDate(DateTime date) => '${_months[date.month - 1]} ${date.day}, ${date.year}';

/// "Friday, Jul 17, 2026": the day of the week as well, for services that are
/// not always on a Sunday.
String formatDateWithDay(DateTime date) => '${weekdayName(date)}, ${formatDate(date)}';
