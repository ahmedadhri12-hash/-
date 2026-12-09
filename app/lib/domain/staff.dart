// Permanent workers (no app account), their attendance and their pay.
// Pure Dart. Money in millimes; durations in minutes.
import 'accounts.dart';
import 'models.dart' show Expense;

/// A permanent worker: a name the chief marks in and out. No account.
class Staff {
  final String id;
  final String name;
  final String phone;
  final String status;
  final int version;
  const Staff({
    required this.id,
    required this.name,
    this.phone = '',
    this.status = 'active',
    this.version = 1,
  });

  bool get isCancelled => status == 'cancelled';

  factory Staff.fromMap(Map<String, dynamic> m) => Staff(
    id: m['id'] as String,
    name: m['name'] as String,
    phone: (m['phone'] as String?) ?? '',
    status: (m['status'] as String?) ?? 'active',
    version: (m['version'] as int?) ?? 1,
  );

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'phone': phone};
}

/// One shift: in at [inAt], out at [outAt] (null while still working).
class Attendance {
  final String id;
  final String staffId;
  final DateTime inAt;
  final DateTime? outAt;
  final String status;
  final String createdBy;
  final int version;
  const Attendance({
    required this.id,
    required this.staffId,
    required this.inAt,
    this.outAt,
    this.status = 'active',
    this.createdBy = '',
    this.version = 1,
  });

  bool get isCancelled => status == 'cancelled';

  /// Worked minutes; 0 while the shift is open.
  int get minutes {
    final o = outAt;
    if (o == null || !o.isAfter(inAt)) return 0;
    return o.difference(inAt).inMinutes;
  }

  factory Attendance.fromMap(Map<String, dynamic> m) => Attendance(
    id: m['id'] as String,
    staffId: m['staffId'] as String,
    inAt: m['inAt'] as DateTime,
    outAt: m['outAt'] as DateTime?,
    status: (m['status'] as String?) ?? 'active',
    createdBy: (m['createdBy'] as String?) ?? '',
    version: (m['version'] as int?) ?? 1,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'staffId': staffId,
    'inAt': inAt,
    'outAt': outAt,
  };
}

/// Money handed to a worker ahead of his pay (owner only).
class Advance {
  final String id;
  final String staffId;
  final int amountMillimes;
  final DateTime date;
  final String note;
  final String status;
  final int version;
  const Advance({
    required this.id,
    required this.staffId,
    required this.amountMillimes,
    required this.date,
    this.note = '',
    this.status = 'active',
    this.version = 1,
  });

  bool get isCancelled => status == 'cancelled';

  factory Advance.fromMap(Map<String, dynamic> m) => Advance(
    id: m['id'] as String,
    staffId: m['staffId'] as String,
    amountMillimes: m['amountMillimes'] as int,
    date: m['date'] as DateTime,
    note: (m['note'] as String?) ?? '',
    status: (m['status'] as String?) ?? 'active',
    version: (m['version'] as int?) ?? 1,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'staffId': staffId,
    'amountMillimes': amountMillimes,
    'date': date,
    'note': note,
  };
}

/// One worker's pay for a period.
class StaffPay {
  final int days;
  final int minutes;
  final int grossMillimes;
  final int advancesMillimes;
  const StaffPay({
    required this.days,
    required this.minutes,
    required this.grossMillimes,
    required this.advancesMillimes,
  });
  int get netMillimes => grossMillimes - advancesMillimes;
}

/// Pay of [staffId] for the shifts that started in [range]: the day rate
/// for each [dayMinutes] worked, pro rata (a short day earns less, extra time
/// is paid at the same rate), minus the advances dated in [range]. [days]
/// counts the calendar days with a shift.
StaffPay staffPay(
  String staffId, {
  required Iterable<Attendance> attendance,
  required Iterable<Advance> advances,
  required DateRange range,
  required int dayRateMillimes,
  required int dayMinutes,
}) {
  var minutes = 0;
  final days = <DateTime>{};
  for (final a in attendance) {
    if (a.isCancelled || a.staffId != staffId) continue;
    if (!range.contains(a.inAt)) continue;
    minutes += a.minutes;
    days.add(DateTime(a.inAt.year, a.inAt.month, a.inAt.day));
  }
  var adv = 0;
  for (final a in advances) {
    if (a.isCancelled || a.staffId != staffId) continue;
    if (range.contains(a.date)) adv += a.amountMillimes;
  }
  final gross = dayMinutes <= 0
      ? 0
      : (dayRateMillimes * minutes / dayMinutes).round();
  return StaffPay(
    days: days.length,
    minutes: minutes,
    grossMillimes: gross,
    advancesMillimes: adv,
  );
}

/// Expense category of permanent workers' pay and advances.
const staffPayCategory = 'سالير الخدّامة القارين';

/// What a worker is owed since he was last paid.
class StaffUnpaid {
  /// When he was last paid up to; null if never paid.
  final DateTime? since;

  /// His pay for the shifts after [since], minus the advances after [since].
  final StaffPay pay;

  /// A shift of his has no out time yet: pay him once it is closed.
  final bool openShift;
  const StaffUnpaid({
    required this.since,
    required this.pay,
    required this.openShift,
  });
}

/// The latest [Expense.paidUntil] of [staffId]'s active pay expenses.
DateTime? lastPaidUntil(String staffId, Iterable<Expense> expenses) {
  DateTime? last;
  for (final e in expenses) {
    final u = e.paidUntil;
    if (e.isCancelled || e.staffId != staffId || u == null) continue;
    if (last == null || u.isAfter(last)) last = u;
  }
  return last;
}

/// [staffId]'s pay since his last pay (see [lastPaidUntil]) up to [now]:
/// shifts that started, and advances dated, after it. Advances above the
/// earned pay give a negative net, carried until he has earned more.
StaffUnpaid staffUnpaid(
  String staffId, {
  required Iterable<Attendance> attendance,
  required Iterable<Advance> advances,
  required Iterable<Expense> expenses,
  required int dayRateMillimes,
  required int dayMinutes,
  required DateTime now,
}) {
  final since = lastPaidUntil(staffId, expenses);
  final range = DateRange(
    from: since == null
        ? DateTime(1970)
        : since.add(const Duration(milliseconds: 1)),
    to: now,
  );
  final open = attendance.any(
    (a) =>
        !a.isCancelled &&
        a.staffId == staffId &&
        a.outAt == null &&
        range.contains(a.inAt),
  );
  return StaffUnpaid(
    since: since,
    openShift: open,
    pay: staffPay(
      staffId,
      attendance: attendance,
      advances: advances,
      range: range,
      dayRateMillimes: dayRateMillimes,
      dayMinutes: dayMinutes,
    ),
  );
}
