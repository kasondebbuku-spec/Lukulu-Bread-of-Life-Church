import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../repositories/repository_providers.dart';
import '../attendance_matching.dart';

/// Sits under a form's Men, Women and Children boxes and brings in what the
/// Attendance Tracker holds for the same day, so it is not counted twice.
///
/// Empty boxes are filled in when there is one answer. Anything already typed is
/// left alone, and a button offers the tracker's numbers instead.
class AttendanceFromTracker extends ConsumerStatefulWidget {
  const AttendanceFromTracker({
    super.key,
    required this.date,
    required this.men,
    required this.women,
    required this.children,
    required this.includeFromIncomeForms,
    this.onFilled,
    this.beforeFill,
    this.afterFill,
  });

  final DateTime date;
  final TextEditingController men;
  final TextEditingController women;
  final TextEditingController children;
  final bool includeFromIncomeForms;

  /// Called after the boxes change, so totals can be redrawn.
  final VoidCallback? onFilled;

  /// Around filling in without being asked, for a form that tracks whether the
  /// person has typed anything.
  final VoidCallback? beforeFill;
  final VoidCallback? afterFill;

  @override
  ConsumerState<AttendanceFromTracker> createState() =>
      _AttendanceFromTrackerState();
}

class _AttendanceFromTrackerState extends ConsumerState<AttendanceFromTracker> {
  /// What was filled in without being asked, so that it can be taken out again
  /// if the date is changed. Null once the person has their own numbers.
  Headcount? _filled;
  DateTime? _filledFor;

  List<TextEditingController> get _boxes =>
      [widget.men, widget.women, widget.children];

  bool get _empty => _boxes.every((c) => c.text.trim().isEmpty);

  bool _holds(Headcount c) =>
      int.tryParse(widget.men.text.trim()) == c.men &&
      int.tryParse(widget.women.text.trim()) == c.women &&
      int.tryParse(widget.children.text.trim()) == c.children;

  void _put(Headcount? c) {
    widget.men.text = c == null ? '' : '${c.men}';
    widget.women.text = c == null ? '' : '${c.women}';
    widget.children.text = c == null ? '' : '${c.children}';
  }

  void _autoFill(List<Headcount> found) {
    if (!mounted) return;
    final stillOurs = _filled != null && _holds(_filled!);
    // The date moved on: numbers that came from the other day must not stay.
    final stale = stillOurs && !sameDay(_filledFor!, widget.date);
    final fill = found.length == 1 &&
        (_empty || stale) &&
        // Only once per day, so that clearing the boxes is respected.
        (_filledFor == null || !sameDay(_filledFor!, widget.date));
    if (!fill && !stale) return;
    widget.beforeFill?.call();
    _put(fill ? found.single : null);
    widget.afterFill?.call();
    setState(() {
      _filled = fill ? found.single : null;
      _filledFor = fill ? widget.date : null;
    });
    widget.onFilled?.call();
  }

  void _use(Headcount c) {
    _put(c);
    setState(() {
      _filled = c;
      _filledFor = widget.date;
    });
    widget.onFilled?.call();
  }

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(attendanceRecordsProvider).valueOrNull;
    if (records == null) return const SizedBox.shrink();
    final found = trackerHeadcounts(records, widget.date,
        includeFromIncomeForms: widget.includeFromIncomeForms);
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoFill(found));

    // Redraws as the boxes are typed in.
    return ListenableBuilder(
      listenable: Listenable.merge(_boxes),
      builder: (context, _) {
        if (found.isEmpty) return const SizedBox.shrink();
        if (found.any(_holds)) {
          return const Padding(
            key: Key('tracker-matches'),
            padding: EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline,
                    size: 16, color: AppColors.primary),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Same as the Attendance Tracker for this date.',
                      style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  found.length == 1
                      ? 'The Attendance Tracker has other numbers for this date:'
                      : 'The Attendance Tracker has more than one count for this date. Choose the one for this service:',
                  style: const TextStyle(fontSize: 12)),
              for (var i = 0; i < found.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OutlinedButton(
                    key: Key('use-tracker-$i'),
                    onPressed: () => _use(found[i]),
                    child: Text(
                        'Use Men ${found[i].men}, Women ${found[i].women}, Children ${found[i].children}'),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
