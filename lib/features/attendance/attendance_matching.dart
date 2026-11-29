import '../../models/attendance_record.dart';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The men, women and children counted at a service.
typedef Headcount = ({int men, int women, int children});

/// The different headcounts the Attendance Tracker holds for [day], newest
/// first. Entries without a men/women/children split cannot fill a form, and
/// the same numbers are only offered once.
///
/// With [includeFromIncomeForms] off, entries that a Sunday Income Form made are
/// left out: each belongs to that form's own service.
List<Headcount> trackerHeadcounts(
  List<AttendanceRecord> records,
  DateTime day, {
  required bool includeFromIncomeForms,
}) {
  final found = <Headcount>[];
  for (final r in records) {
    if (!sameDay(r.date, day)) continue;
    if (!includeFromIncomeForms && r.fromIncomeForm) continue;
    final men = r.men, women = r.women, children = r.children;
    if (men == null || women == null || children == null) continue;
    final count = (men: men, women: women, children: children);
    if (!found.contains(count)) found.add(count);
  }
  return found;
}

/// One line of the Attendance Tracker.
class AttendanceLine {
  const AttendanceLine(this.record,
      {this.alsoOnIncomeForm = false, this.differsOnSameDay = false});

  final AttendanceRecord record;

  /// A Sunday Income Form has the same numbers for this day, so its copy is not
  /// listed a second time.
  final bool alsoOnIncomeForm;

  /// The day has both a typed entry and an income form entry that disagree.
  final bool differsOnSameDay;
}

bool _sameNumbers(AttendanceRecord a, AttendanceRecord b) =>
    sameDay(a.date, b.date) &&
    a.count == b.count &&
    (a.men == null || b.men == null || a.men == b.men) &&
    (a.women == null || b.women == null || a.women == b.women) &&
    (a.children == null || b.children == null || a.children == b.children);

/// The lines to show, in the order given. An income form entry that repeats a
/// typed one is folded into it (one for one, so two services with the same
/// numbers both stay). Two typed entries are never folded together.
List<AttendanceLine> attendanceLines(List<AttendanceRecord> records) {
  final typed = records.where((r) => !r.fromIncomeForm).toList();
  final folded = <String>{}; // income form entries not to list
  final matched = <String>{}; // typed entries that have taken one

  for (final fromForm in records.where((r) => r.fromIncomeForm)) {
    for (final t in typed) {
      if (!matched.contains(t.id) && _sameNumbers(t, fromForm)) {
        matched.add(t.id);
        folded.add(fromForm.id);
        break;
      }
    }
  }

  bool unmatched(DateTime day, {required bool fromForm}) => records.any((r) =>
      r.fromIncomeForm == fromForm &&
      sameDay(r.date, day) &&
      !folded.contains(r.id) &&
      !matched.contains(r.id));

  return [
    for (final r in records)
      if (!folded.contains(r.id))
        AttendanceLine(
          r,
          alsoOnIncomeForm: matched.contains(r.id),
          differsOnSameDay: !matched.contains(r.id) &&
              unmatched(r.date, fromForm: !r.fromIncomeForm),
        ),
  ];
}
