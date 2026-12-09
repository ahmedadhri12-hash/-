import 'package:date_agency/domain/accounts.dart';
import 'package:date_agency/domain/staff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final dec = DateRange(
    from: DateTime(2026, 12, 1),
    to: DateTime(2026, 12, 31, 23, 59),
  );
  Attendance shift(
    String id,
    DateTime inAt,
    DateTime? outAt, {
    String staff = 'w1',
    String status = 'active',
  }) => Attendance(
    id: id,
    staffId: staff,
    inAt: inAt,
    outAt: outAt,
    status: status,
  );

  test('pay is pro rata of an 8-hour day, extra time paid too', () {
    final att = [
      // A full day: 8 h.
      shift('a', DateTime(2026, 12, 7, 7), DateTime(2026, 12, 7, 15)),
      // Half a day: 4 h.
      shift('b', DateTime(2026, 12, 8, 7), DateTime(2026, 12, 8, 11)),
      // 10 h: 2 h of extra time.
      shift('c', DateTime(2026, 12, 9, 7), DateTime(2026, 12, 9, 17)),
      // Still working: nothing yet, but the day counts.
      shift('d', DateTime(2026, 12, 10, 7), null),
      // Cancelled, another worker, another month: left out.
      shift(
        'e',
        DateTime(2026, 12, 11, 7),
        DateTime(2026, 12, 11, 15),
        status: 'cancelled',
      ),
      shift(
        'f',
        DateTime(2026, 12, 11, 7),
        DateTime(2026, 12, 11, 15),
        staff: 'w2',
      ),
      shift('g', DateTime(2026, 11, 30, 7), DateTime(2026, 11, 30, 15)),
    ];
    final adv = [
      Advance(
        id: 'x',
        staffId: 'w1',
        amountMillimes: 20000,
        date: DateTime(2026, 12, 8),
      ),
      Advance(
        id: 'y',
        staffId: 'w1',
        amountMillimes: 5000,
        date: DateTime(2026, 12, 9),
        status: 'cancelled',
      ),
      Advance(
        id: 'z',
        staffId: 'w2',
        amountMillimes: 7000,
        date: DateTime(2026, 12, 9),
      ),
    ];
    final p = staffPay(
      'w1',
      attendance: att,
      advances: adv,
      range: dec,
      dayRateMillimes: 30000,
      dayMinutes: 8 * 60,
    );
    expect(p.days, 4);
    expect(p.minutes, (8 + 4 + 10) * 60);
    // 22 h at 30 د per 8 h.
    expect(p.grossMillimes, 82500);
    expect(p.advancesMillimes, 20000);
    expect(p.netMillimes, 62500);
  });

  test('an out time before the in time counts nothing', () {
    expect(
      shift('a', DateTime(2026, 12, 7, 15), DateTime(2026, 12, 7, 7)).minutes,
      0,
    );
  });
}
