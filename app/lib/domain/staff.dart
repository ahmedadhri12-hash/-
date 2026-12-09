// Permanent workers (no app account), their attendance and their pay.
// Pure Dart. Money in millimes; durations in minutes.
import 'accounts.dart';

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
