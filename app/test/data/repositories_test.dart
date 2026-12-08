import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:date_agency/data/repositories.dart';
import 'package:date_agency/domain/models.dart';

Movement _delivery({int version = 1, String note = ''}) => Movement(
  id: '',
  kind: MovementKind.delivery,
  date: DateTime(2026, 11, 3),
  seasonId: 'ignored',
  farmerId: 'f1',
  buyerId: 'b1',
  boxCount: 10,
  grossGrams: 300000,
  tareGrams: 2000,
  variety: 'صنف أول',
  note: note,
  createdBy: 'ignored',
  version: version,
);

void main() {
  late FakeFirebaseFirestore db;
  late AgencyRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    repo = AgencyRepository(db, 'u1', seasonId: 's1');
  });

  // The fake applies batches asynchronously; let a just-started commit land.
  Future<Map<String, dynamic>?> doc(String path) async {
    await pumpEventQueue();
    return (await db.doc(path).get()).data();
  }

  Future<T> first<T>(Stream<T> s) async {
    await pumpEventQueue();
    return s.first;
  }

  test(
    'addFarmer writes farmer and farmerNumbers guard; duplicate throws',
    () async {
      await pumpEventQueue();
      final id = await repo.addFarmer(number: 17, name: 'علي', phone: '123');
      final f = await doc('farmers/$id');
      expect(f!['number'], 17);
      expect(f['version'], 1);
      expect(f['status'], 'active');
      expect(f['createdBy'], 'u1');
      expect(f['seasonId'], 's1');
      expect(f['createdAt'], isA<Timestamp>());
      expect((await doc('farmerNumbers/17'))!['farmerId'], id);
      expect(await doc('history/farmers_${id}_1'), isNotNull);

      await expectLater(
        repo.addFarmer(number: 17, name: 'سالم'),
        throwsA(isA<DuplicateFarmerNumber>()),
      );
      expect((await db.collection('farmers').get()).docs.length, 1);
    },
  );

  test('changeFarmerNumber keeps old guard, versions farmer', () async {
    await pumpEventQueue();
    final id = await repo.addFarmer(number: 17, name: 'علي');
    await pumpEventQueue();
    await repo.changeFarmerNumber(id, 18);
    expect((await doc('farmers/$id'))!['number'], 18);
    expect((await doc('farmers/$id'))!['version'], 2);
    expect((await doc('farmerNumbers/18'))!['farmerId'], id);
    expect(await doc('farmerNumbers/17'), isNotNull);
    expect((await doc('history/farmers_${id}_2'))!['data']['number'], 18);
    await expectLater(
      repo.changeFarmerNumber(id, 17),
      throwsA(isA<DuplicateFarmerNumber>()),
    );
  });

  test(
    'addMovement writes movement and history v1; stream decodes dates',
    () async {
      await pumpEventQueue();
      final id = await repo.addMovement(_delivery());
      final m = await doc('movements/$id');
      expect(m!['createdBy'], 'u1');
      expect(m['seasonId'], 's1');
      expect(m['version'], 1);
      expect(m['date'], isA<Timestamp>());
      expect(m.containsKey('id'), isFalse);
      final h = await doc('history/movements_${id}_1');
      expect(h!['path'], 'movements/$id');
      expect(h['version'], 1);
      expect(h['by'], 'u1');
      expect(h['data']['boxCount'], 10);

      final list = await first(repo.movements());
      expect(list.single.id, id);
      expect(list.single.date, DateTime(2026, 11, 3));
      expect(list.single.kind, MovementKind.delivery);
    },
  );

  test(
    'delivery with price writes movementPrices/<sameId> with history',
    () async {
      await pumpEventQueue();
      final id = await repo.addMovement(
        _delivery(),
        price: const DeliveryPrice(movementId: '', buyPriceMillimesPerKg: 4500),
      );
      expect((await doc('movementPrices/$id'))!['buyPriceMillimesPerKg'], 4500);
      expect(await doc('history/movementPrices_${id}_1'), isNotNull);
      final prices = await first(repo.deliveryPrices());
      expect(prices[id]!.buyPriceMillimesPerKg, 4500);
      expect(await first(repo.shipmentPrices()), isEmpty);
    },
  );

  test('updateMovement makes v2 and keeps v1 history', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    await pumpEventQueue();
    await repo.updateMovement(
      Movement.fromMap({..._delivery(note: 'تعديل').toMap(), 'id': id}),
    );
    final m = await doc('movements/$id');
    expect(m!['version'], 2);
    expect(m['note'], 'تعديل');
    expect(m['createdBy'], 'u1');
    expect((await doc('history/movements_${id}_2'))!['data']['note'], 'تعديل');
    expect((await doc('history/movements_${id}_1'))!['data']['note'], '');
  });

  test('cancel sets status, keeps doc and history', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    await pumpEventQueue();
    await repo.cancel('movements', id, 1);
    final m = await doc('movements/$id');
    expect(m!['status'], 'cancelled');
    expect(m['version'], 2);
    expect(m['boxCount'], 10);
    expect(
      (await doc('history/movements_${id}_2'))!['data']['status'],
      'cancelled',
    );
    expect((await first(repo.movements())).single.isCancelled, isTrue);
  });

  test('setPrice for a truck creates then versions ShipmentPrice', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    const p1 = ShipmentPrice(
      movementId: '',
      factoryWeightGrams: 1000000,
      saleLines: [
        SaleLine(
          variety: 'صنف أول',
          factoryGrams: 1000000,
          priceMillimesPerKg: 3000,
        ),
      ],
    );
    await pumpEventQueue();
    await repo.setPrice(id, p1);
    expect((await doc('movementPrices/$id'))!['version'], 1);
    await pumpEventQueue();
    await repo.setPrice(
      id,
      const ShipmentPrice(movementId: '', factoryWeightGrams: 990000),
    );
    expect((await doc('movementPrices/$id'))!['version'], 2);
    expect(await doc('history/movementPrices_${id}_1'), isNotNull);
    expect(await doc('history/movementPrices_${id}_2'), isNotNull);
    final sp = await first(repo.shipmentPrices());
    expect(sp[id]!.factoryWeightGrams, 990000);
  });

  test('buyers, payments, expenses are versioned', () async {
    await pumpEventQueue();
    final bid = await repo.addBuyer(
      const Buyer(id: '', type: BuyerType.factory, name: 'معمل', phone: '1'),
    );
    await pumpEventQueue();
    await repo.updateBuyer(
      Buyer(id: bid, type: BuyerType.factory, name: 'معمل 2', phone: '1'),
    );
    expect((await doc('buyers/$bid'))!['version'], 2);
    expect((await first(repo.buyers())).single.name, 'معمل 2');

    await pumpEventQueue();
    final pid = await repo.addPayment(
      Payment(
        id: '',
        direction: PaymentDirection.fromBuyer,
        partyId: bid,
        amountMillimes: 5000,
        date: DateTime(2026, 11, 4),
        seasonId: 'x',
      ),
    );
    expect(await doc('history/payments_${pid}_1'), isNotNull);
    expect((await first(repo.payments())).single.amountMillimes, 5000);

    await pumpEventQueue();
    final eid = await repo.addExpense(
      Expense(
        id: '',
        category: 'كراء',
        amountMillimes: 100,
        date: DateTime(2026, 11, 5),
        seasonId: 'x',
      ),
    );
    await pumpEventQueue();
    await repo.cancel('expenses', eid, 1);
    expect((await first(repo.expenses())).single.isCancelled, isTrue);
  });

  test('settings default, then mutators version settings/app', () async {
    expect((await first(repo.settings())).overdueDays, 10);
    await pumpEventQueue();
    await expectLater(repo.addVariety('x'), throwsStateError);
    await db.doc('settings/app').set({
      'ownerUid': 'u1',
      'varieties': ['أ'],
      'expenseCategories': ['ب'],
      'overdueDays': 10,
      'activeSeasonId': 's1',
      'version': 1,
    });
    await pumpEventQueue();
    await repo.addVariety('جديدة');
    await pumpEventQueue();
    await repo.setOverdueDays(14);
    final s = AppSettings.fromMap((await doc('settings/app'))!);
    expect(s.varieties.last, 'جديدة');
    expect(s.varieties, ['أ', 'جديدة']);
    expect(s.overdueDays, 14);
    expect((await doc('settings/app'))!['version'], 3);
    expect(await doc('history/settings_app_3'), isNotNull);
  });

  test('clearing optional fields removes them; meta preserved', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    final cur = Movement.fromMap({..._delivery().toMap(), 'id': id});
    await pumpEventQueue();
    await repo.updateMovement(
      Movement(
        id: id,
        kind: cur.kind,
        date: cur.date,
        seasonId: 's1',
        farmerId: 'f1',
        buyerId: 'b1',
        boxCount: 10,
        createdBy: 'u1',
      ),
    );
    final m = await doc('movements/$id');
    expect(m!.containsKey('tareGrams'), isFalse);
    expect(m.containsKey('variety'), isFalse);
    expect(m['createdBy'], 'u1');
    expect(m['seasonId'], 's1');
    expect(m['status'], 'active');
    expect(m['createdAt'], isNotNull);
    final h = (await doc('history/movements_${id}_2'))!['data'] as Map;
    expect(h.containsKey('variety'), isFalse);
    expect(h['version'], 2);
  });

  test('edits never rewrite createdAt (rules keep it immutable)', () async {
    final created = Timestamp.fromDate(DateTime.utc(2026, 11, 2, 8));
    final stored = <String, dynamic>{
      'kind': 'delivery',
      'date': Timestamp.fromDate(DateTime(2026, 11, 3)),
      'boxCount': 10,
      'note': '',
      'createdBy': 'u1',
      'seasonId': 's1',
      'status': 'active',
      'version': 1,
    };
    // Synced doc: createdAt kept exactly.
    await db.doc('movements/m1').set({...stored, 'createdAt': created});
    // Doc created offline: its server timestamp is still pending and reads
    // back as null. The edit must not stamp a new one.
    await db.doc('movements/m2').set({...stored, 'createdAt': null});
    await pumpEventQueue();
    await repo.cancel('movements', 'm1', 1);
    await repo.cancel('movements', 'm2', 1);
    final m1 = await doc('movements/m1');
    expect(m1!['createdAt'], created);
    expect(m1['status'], 'cancelled');
    final m2 = await doc('movements/m2');
    expect(m2!['createdAt'], isNull);
    expect(m2['version'], 2);

    await db.doc('settings/app').set({'ownerUid': 'u1', 'overdueDays': 10});
    await pumpEventQueue();
    await repo.setOverdueDays(12);
    final s = await doc('settings/app');
    expect(s!.containsKey('createdAt'), isFalse);
    expect(s['version'], 2);
    expect((await doc('history/settings_app_2'))!['data']['overdueDays'], 12);
  });

  test('second ShipmentPrice replaces saleLines', () async {
    await pumpEventQueue();
    final id = await repo.addMovement(_delivery());
    await pumpEventQueue();
    await repo.setPrice(
      id,
      const ShipmentPrice(
        movementId: '',
        factoryWeightGrams: 5,
        saleLines: [
          SaleLine(variety: 'أ', factoryGrams: 5, priceMillimesPerKg: 1),
        ],
      ),
    );
    await pumpEventQueue();
    await repo.setPrice(
      id,
      const ShipmentPrice(movementId: '', factoryWeightGrams: 6),
    );
    final d = await doc('movementPrices/$id');
    expect(d!['saleLines'], isEmpty);
    expect(d['factoryWeightGrams'], 6);
    expect(d['createdBy'], 'u1');
  });

  test(
    'updateMovement uses stored version + 1, not the model version',
    () async {
      await pumpEventQueue();
      final id = await repo.addMovement(_delivery());
      await pumpEventQueue();
      await repo.updateMovement(
        Movement.fromMap({..._delivery(version: 7).toMap(), 'id': id}),
      );
      expect((await doc('movements/$id'))!['version'], 2);
      expect(await doc('history/movements_${id}_8'), isNull);
    },
  );

  test(
    'cancel rejects non-versioned collections; missing doc is StateError',
    () async {
      expect(() => repo.cancel('history', 'x', 1), throwsArgumentError);
      await pumpEventQueue();
      await expectLater(repo.cancel('movements', 'nope', 1), throwsStateError);
    },
  );

  test(
    'writes are visible right after the call without awaiting commit',
    () async {
      await pumpEventQueue();
      final id = await repo.addBuyer(
        const Buyer(id: '', type: BuyerType.person, name: 'ب'),
      );
      expect(await doc('buyers/$id'), isNotNull);
      expect(await doc('history/buyers_${id}_1'), isNotNull);
    },
  );

  group('concurrent offline edits: last writer wins, both in history', () {
    final denied = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    late int calls;
    late List<Object> errors;

    /// [hook] runs for each commit (1-based call number); it decides whether
    /// the batch commits or is rejected.
    AgencyRepository repoWith(
      Future<void> Function(int call, WriteBatch b) hook, {
      Future<void>? serverReachable,
    }) {
      calls = 0;
      errors = [];
      final r = AgencyRepository(
        db,
        'u1',
        seasonId: 's1',
        commitBatch: (b) => hook(++calls, b),
        readServer: serverReachable == null
            ? null
            : (col, id) async {
                await serverReachable;
                return (await db.doc('$col/$id').get()).data();
              },
      );
      r.writeErrors.listen(errors.add);
      return r;
    }

    Future<void> seedFarmer() async {
      await db.doc('farmers/f1').set({
        'number': 5,
        'name': 'علي',
        'phone': '111',
        'createdBy': 'u2',
        'seasonId': 's1',
        'status': 'active',
        'version': 1,
      });
    }

    /// Another phone's edit reaching the server first.
    Future<void> otherPhone(String path, Map<String, dynamic> changes) async {
      final cur = (await db.doc(path).get()).data()!;
      final v = (cur['version'] as int? ?? 1) + 1;
      final next = {...cur, ...changes, 'version': v};
      await db.doc(path).set(next);
      await db.doc('history/${path.replaceAll('/', '_')}_$v').set({
        'path': path,
        'version': v,
        'data': next,
        'by': 'u2',
      });
    }

    test('a rejected edit is re-applied on the server version + 1', () async {
      await seedFarmer();
      final r = repoWith((call, b) async {
        if (call == 1) {
          await otherPhone('farmers/f1', {'phone': '999'});
          throw denied;
        }
        await b.commit();
      });
      await r.updateFarmer('f1', name: 'سالم');
      final f = await doc('farmers/f1');
      expect(f!['version'], 3);
      expect(f['name'], 'سالم'); // ours, written last
      expect(f['phone'], '999'); // theirs, untouched by our edit
      expect(f['createdBy'], 'u2');
      expect((await doc('history/farmers_f1_2'))!['data']['phone'], '999');
      final h3 = await doc('history/farmers_f1_3');
      expect(h3!['data']['name'], 'سالم');
      expect(h3['by'], 'u1');
      expect(calls, 2);
      expect(errors, isEmpty);
    });

    test('settings edits are recomputed from the server version', () async {
      await db.doc('settings/app').set({
        'ownerUid': 'u1',
        'varieties': ['أ'],
        'expenseCategories': ['ب'],
        'overdueDays': 10,
        'activeSeasonId': 's1',
        'version': 1,
      });
      final r = repoWith((call, b) async {
        if (call == 1) {
          await otherPhone('settings/app', {
            'varieties': ['أ', 'X'],
          });
          throw denied;
        }
        await b.commit();
      });
      await r.addVariety('Y');
      final s = await doc('settings/app');
      expect(s!['varieties'], ['أ', 'X', 'Y']);
      expect(s['version'], 3);
      expect(errors, isEmpty);
    });

    test('retries are bounded; the last failure is reported once', () async {
      await seedFarmer();
      final r = repoWith((call, b) async {
        await otherPhone('farmers/f1', {'phone': 'p$call'});
        throw denied;
      });
      await r.updateFarmer('f1', name: 'سالم');
      await pumpEventQueue();
      expect(calls, 1 + AgencyRepository.maxConflictRetries);
      expect(errors, [denied]);
      expect((await doc('farmers/f1'))!['name'], 'علي');
    });

    test('a rejection without a newer server version is not retried', () async {
      await seedFarmer();
      final r = repoWith((call, b) async => throw denied);
      await r.updateFarmer('f1', name: 'سالم');
      await pumpEventQueue();
      expect(calls, 1);
      expect(errors, [denied]);
    });

    test('other errors are reported without a retry', () async {
      await seedFarmer();
      final boom = FirebaseException(plugin: 'x', code: 'unavailable');
      final r = repoWith((call, b) async {
        await otherPhone('farmers/f1', {'phone': '999'});
        throw boom;
      });
      await r.updateFarmer('f1', name: 'سالم');
      await pumpEventQueue();
      expect(calls, 1);
      expect(errors, [boom]);
    });

    // Two edits on this phone while offline: the second was built on the
    // local doc holding the first, so it carries both.
    test(
      'an older rejected edit is left to a newer one of the same doc',
      () async {
        await seedFarmer();
        final gate1 = Completer<void>(), gate2 = Completer<void>();
        final r = repoWith((call, b) async {
          await b.commit(); // the local cache applies it at once
          if (call == 1) {
            await gate1.future;
            throw denied;
          }
          if (call == 2) await gate2.future;
        });
        await r.updateFarmer('f1', name: 'A');
        await pumpEventQueue();
        await r.updateFarmer('f1', phone: 'P');
        await pumpEventQueue();
        gate1.complete();
        await pumpEventQueue();
        gate2.complete();
        await pumpEventQueue();
        expect(calls, 2);
        expect(errors, isEmpty);
        final f = await doc('farmers/f1');
        expect(f!['name'], 'A');
        expect(f['phone'], 'P');
      },
    );

    test(
      'when the newer edit is rejected too, its retry carries both',
      () async {
        await seedFarmer();
        final gate1 = Completer<void>(), gate2 = Completer<void>();
        final r = repoWith((call, b) async {
          if (call == 3) return b.commit();
          await b.commit();
          if (call == 1) {
            await gate1.future;
            throw denied;
          }
          await gate2.future;
          await otherPhone('farmers/f1', {'name': 'X', 'phone': 'Q'});
          throw denied;
        });
        await r.updateFarmer('f1', name: 'A');
        await pumpEventQueue();
        await r.updateFarmer('f1', phone: 'P');
        await pumpEventQueue();
        gate1.complete();
        await pumpEventQueue();
        gate2.complete();
        await pumpEventQueue();
        expect(calls, 3);
        expect(errors, isEmpty);
        final f = await doc('farmers/f1');
        expect(f!['name'], 'A');
        expect(f['phone'], 'P');
        // The fake has no separate cache: our local v2/v3 count as server
        // versions, the other phone wrote v4, the retry v5.
        expect(f['version'], 5);
        expect((await doc('history/farmers_f1_5'))!['data']['name'], 'A');
      },
    );

    // A rejected edit still re-reading the server when the user edits the
    // same doc again: the new edit (built on the cache, which no longer holds
    // the rejected one) must carry it, or it would be dropped silently.
    test('an edit made while a rejected one re-reads carries it', () async {
      await seedFarmer();
      final server = Completer<void>();
      final r = repoWith((call, b) async {
        if (call == 1) {
          await otherPhone('farmers/f1', {'phone': '999'});
          throw denied;
        }
        await b.commit();
      }, serverReachable: server.future);
      await r.updateFarmer('f1', name: 'A');
      await pumpEventQueue(); // A rejected, waiting on the server read
      await r.updateFarmer('f1', phone: 'P');
      await pumpEventQueue();
      server.complete();
      await pumpEventQueue();
      expect(calls, 2);
      expect(errors, isEmpty);
      final f = await doc('farmers/f1');
      expect(f!['name'], 'A');
      expect(f['phone'], 'P');
      expect(f['version'], 3);
    });

    // Two number changes (7 then 8) and a conflict: only the newest guard
    // doc is written, or the stale one (7) fails the rules on every retry.
    test('a retry replays only the newest extra write per key', () async {
      await seedFarmer();
      final gate1 = Completer<void>();
      final r = repoWith((call, b) async {
        if (call == 1) {
          await gate1.future;
          throw denied;
        }
        if (call == 2) {
          await otherPhone('farmers/f1', {'phone': '999'});
          throw denied;
        }
        await b.commit();
      });
      await r.changeFarmerNumber('f1', 7);
      await pumpEventQueue();
      await r.changeFarmerNumber('f1', 8);
      await pumpEventQueue();
      gate1.complete();
      await pumpEventQueue();
      expect(calls, 3);
      expect(errors, isEmpty);
      expect((await doc('farmers/f1'))!['number'], 8);
      expect((await doc('farmerNumbers/8'))!['farmerId'], 'f1');
      expect(await doc('farmerNumbers/7'), isNull);
    });
  });
}
