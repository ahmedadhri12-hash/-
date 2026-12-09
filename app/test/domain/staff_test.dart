import 'package:date_agency/domain/accounts.dart';
import 'package:date_agency/domain/models.dart' show Expense;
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

  group('unpaid since the last pay', () {
    Expense pay(
      DateTime until, {
      String staff = 'w1',
      String status = 'active',
    }) => Expense(
      id: 'p',
      category: staffPayCategory,
      amountMillimes: 1,
      date: until,
      seasonId: 's',
      staffId: staff,
      paidUntil: until,
      status: status,
    );
    final att = [
      shift('a', DateTime(2026, 12, 1, 7), DateTime(2026, 12, 1, 15)),
      shift('b', DateTime(2026, 12, 2, 7), DateTime(2026, 12, 2, 15)),
      shift('c', DateTime(2026, 12, 3, 7), DateTime(2026, 12, 3, 11)),
    ];
    final adv = [
      Advance(
        id: 'x',
        staffId: 'w1',
        amountMillimes: 5000,
        date: DateTime(2026, 12, 1, 9),
      ),
      Advance(
        id: 'y',
        staffId: 'w1',
        amountMillimes: 2000,
        date: DateTime(2026, 12, 3, 9),
      ),
    ];
    StaffUnpaid unpaid(List<Expense> exps, {List<Attendance>? shifts}) =>
        staffUnpaid(
          'w1',
          attendance: shifts ?? att,
          advances: adv,
          expenses: exps,
          dayRateMillimes: 30000,
          dayMinutes: 480,
          now: DateTime(2026, 12, 3, 18),
        );

    test('never paid: everything up to now', () {
      final u = unpaid(const []);
      expect(u.since, isNull);
      expect(u.pay.days, 3);
      expect(u.pay.grossMillimes, 75000);
      expect(u.pay.netMillimes, 68000);
      expect(u.openShift, isFalse);
    });

    test(
      'after a pay: only later shifts and advances; cancelled pay ignored',
      () {
        final until = DateTime(2026, 12, 2, 20);
        final u = unpaid([
          pay(DateTime(2026, 12, 1, 20)),
          pay(until),
          pay(DateTime(2026, 12, 3, 17), status: 'cancelled'),
          pay(DateTime(2026, 12, 3, 17), staff: 'w2'),
        ]);
        expect(u.since, until);
        expect(u.pay.days, 1);
        expect(u.pay.grossMillimes, 15000);
        expect(u.pay.netMillimes, 13000);
      },
    );

    test('an open shift blocks the pay', () {
      final u = unpaid(
        const [],
        shifts: [...att, shift('d', DateTime(2026, 12, 3, 14), null)],
      );
      expect(u.openShift, isTrue);
    });
  });
}
