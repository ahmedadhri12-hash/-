import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../domain/staff.dart';
import '../../strings.dart';
import '../../theme.dart';
import '../format.dart';

/// Today's attendance (owner and chief): each worker's shifts, a دخل button
/// when he is out and a خرج button while he works. A tap on a shift fixes
/// its times.
class AttendanceScreen extends ConsumerWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canMarkAttendanceProvider)) {
      return Scaffold(
        appBar: AppBar(title: const Text(S.attendanceTitle)),
        body: const Center(child: Text(S.movementNotAllowed)),
      );
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final staff =
        (ref.watch(staffProvider).value ?? const <Staff>[])
            .where((s) => !s.isCancelled)
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
    final shifts =
        (ref.watch(attendanceProvider).value ?? const <Attendance>[])
            .where(
              (a) =>
                  !a.isCancelled &&
                  !a.inAt.isBefore(today) &&
                  a.inAt.isBefore(today.add(const Duration(days: 1))),
            )
            .toList()
          ..sort((a, b) => a.inAt.compareTo(b.inAt));
    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(S.attendanceTitle),
            Text(
              formatDayMonth(today),
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
      ),
      body: staff.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(S.noStaff, textAlign: TextAlign.center),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                for (final s in staff)
                  _StaffDay(
                    staff: s,
                    shifts: [
                      for (final a in shifts)
                        if (a.staffId == s.id) a,
                    ],
                  ),
              ],
            ),
    );
  }
}

class _StaffDay extends ConsumerWidget {
  const _StaffDay({required this.staff, required this.shifts});

  final Staff staff;
  final List<Attendance> shifts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repoProvider);
    final open = shifts.where((a) => a.outAt == null).firstOrNull;
    return Card(
      key: ValueKey('staff:${staff.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    staff.name,
                    style: const TextStyle(
                      fontFamily: appFontFamily,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final a in shifts)
                    InkWell(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => _ShiftDialog(shift: a),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          a.outAt == null
                              ? '${formatTime(a.inAt)} – ${S.stillWorking}'
                              : '${formatTime(a.inAt)} – ${formatTime(a.outAt!)}'
                                    '  ·  ${formatDuration(a.minutes)}',
                          style: const TextStyle(color: AppColors.muted),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (open == null)
              FilledButton.tonal(
                key: ValueKey('in:${staff.id}'),
                onPressed: repo == null ? null : () => repo.checkIn(staff.id),
                child: const Text(S.checkIn),
              )
            else
              FilledButton(
                key: ValueKey('out:${staff.id}'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                ),
                onPressed: repo == null
                    ? null
                    : () => repo.setShiftTimes(
                        open.id,
                        open.inAt,
                        DateTime.now(),
                      ),
                child: const Text(S.checkOut),
              ),
          ],
        ),
      ),
    );
  }
}

/// Fixes the in / out time of a shift (same day).
class _ShiftDialog extends ConsumerStatefulWidget {
  const _ShiftDialog({required this.shift});

  final Attendance shift;

  @override
  ConsumerState<_ShiftDialog> createState() => _ShiftDialogState();
}

class _ShiftDialogState extends ConsumerState<_ShiftDialog> {
  late DateTime _in = widget.shift.inAt;
  late DateTime? _out = widget.shift.outAt;

  Future<DateTime?> _pick(DateTime initial) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (t == null) return null;
    final d = widget.shift.inAt;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text(S.shiftEdit),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: const Text(S.shiftIn),
          trailing: Text(formatTime(_in)),
          onTap: () async {
            final d = await _pick(_in);
            if (d != null) setState(() => _in = d);
          },
        ),
        ListTile(
          title: const Text(S.shiftOut),
          trailing: Text(_out == null ? S.stillWorking : formatTime(_out!)),
          onTap: () async {
            final d = await _pick(_out ?? DateTime.now());
            if (d != null) setState(() => _out = d);
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text(S.cancel),
      ),
      FilledButton(
        onPressed: _out != null && !_out!.isAfter(_in)
            ? null
            : () {
                ref
                    .read(repoProvider)
                    ?.setShiftTimes(widget.shift.id, _in, _out);
                Navigator.of(context).pop();
              },
        child: const Text(S.save),
      ),
    ],
  );
}
