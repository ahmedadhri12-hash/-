// Emulator tests for firebase/firestore.rules.
// Run: npm test   (wraps `firebase emulators:exec --only firestore "jest"`)
const fs = require('fs');
const path = require('path');
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');
const {
  doc,
  getDoc,
  getDocs,
  setDoc,
  updateDoc,
  deleteDoc,
  collection,
  query,
  where,
  writeBatch,
  serverTimestamp,
  Timestamp,
  Bytes,
  setLogLevel,
} = require('firebase/firestore');

// Expected denials would otherwise log a gRPC warning each.
setLogLevel('error');

const OWNER = 'owner';
const W1 = 'w1';
const W2 = 'w2';
const W_OFF = 'woff'; // deactivated worker
const STRANGER = 'stranger'; // signed in, no users doc

let env;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-date-agency',
    firestore: {
      rules: fs.readFileSync(
        path.join(__dirname, '..', 'firestore.rules'),
        'utf8',
      ),
    },
  });
});

afterAll(async () => {
  await env.cleanup();
});

const DAY = 24 * 60 * 60 * 1000;
const yesterday = () => Timestamp.fromMillis(Date.now() - DAY - 60 * 60 * 1000);

const SETTINGS = {
  ownerUid: OWNER,
  varieties: ['دقلة نور'],
  expenseCategories: ['كراء'],
  overdueDays: 10,
  activeSeasonId: 's1',
  pendingWorkers: { newguy: true },
};

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'settings/app'), SETTINGS);
    await setDoc(doc(db, `users/${OWNER}`), {
      username: 'owner',
      displayName: 'المالك',
      role: 'owner',
      active: true,
    });
    for (const [uid, active] of [
      [W1, true],
      [W2, true],
      [W_OFF, false],
    ]) {
      await setDoc(doc(db, `users/${uid}`), {
        username: uid,
        displayName: uid,
        role: 'worker',
        active,
      });
    }
  });
});

// ------------------------------------------------------------------ helpers

const as = (uid) =>
  env.authenticatedContext(uid, { email: `${uid}@agency.local` }).firestore();
const anon = () => env.unauthenticatedContext().firestore();

/** Seeds a doc bypassing rules. */
const seed = (p, data) =>
  env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), p), data));

const withoutCreatedAt = (data) => {
  const { createdAt, ...rest } = data;
  return rest;
};

/** The repository's create: doc at version 1 + history v1 in one batch. */
function createVersioned(db, col, id, fields, uid, opts = {}) {
  const b = writeBatch(db);
  const data = {
    ...fields,
    createdBy: uid,
    createdAt: serverTimestamp(),
    seasonId: 's1',
    status: 'active',
    version: 1,
    ...(opts.override || {}),
  };
  b.set(doc(db, `${col}/${id}`), data);
  if (!opts.skipHistory) {
    b.set(doc(db, `history/${col}_${id}_${data.version}`), {
      path: `${col}/${id}`,
      version: data.version,
      data: withoutCreatedAt(data),
      by: uid,
      at: serverTimestamp(),
    });
  }
  if (opts.extra) opts.extra(b, db);
  return b.commit();
}

/**
 * The repository's edit: every field but createdAt is written at
 * version + 1 (removed fields deleted), plus the history doc.
 * [current] is the stored doc (without createdAt).
 */
function amend(db, col, id, current, changes, uid, opts = {}) {
  const next = opts.version ?? (current.version ?? 1) + 1;
  const full = { ...withoutCreatedAt(current), ...changes, version: next };
  const b = writeBatch(db);
  b.update(doc(db, `${col}/${id}`), full);
  if (!opts.skipHistory) {
    b.set(doc(db, `history/${col.replace('/', '_')}_${id}_${next}`), {
      path: `${col}/${id}`,
      version: next,
      data: full,
      by: uid,
      at: serverTimestamp(),
    });
  }
  if (opts.extra) opts.extra(b, db);
  return b.commit();
}

const MOVEMENT = {
  kind: 'delivery',
  date: Timestamp.fromMillis(Date.UTC(2026, 10, 3)),
  farmerId: 'f1',
  buyerId: 'b1',
  boxCount: 10,
  grossGrams: 300000,
  tareGrams: 2000,
  variety: 'دقلة نور',
  note: '',
};
const STORED_MOVEMENT = {
  ...MOVEMENT,
  createdBy: W1,
  seasonId: 's1',
  status: 'active',
  version: 1,
};

/** Seeds movements/{id} created by [by] at [createdAt] (default: now). */
const seedMovement = (id, by, createdAt = Timestamp.now()) =>
  seed(`movements/${id}`, { ...STORED_MOVEMENT, createdBy: by, createdAt });

// ------------------------------------------------------------ money data

describe('money data is owner-only', () => {
  const owned = ['movementPrices', 'payments', 'expenses', 'history'];

  beforeEach(async () => {
    for (const col of owned) {
      await seed(`${col}/x`, { amountMillimes: 5000, createdBy: OWNER });
    }
  });

  test.each(owned)('worker cannot get %s', async (col) => {
    await assertFails(getDoc(doc(as(W1), `${col}/x`)));
  });

  test.each(owned)('worker cannot list %s', async (col) => {
    await assertFails(getDocs(collection(as(W1), col)));
  });

  test.each(owned)('worker cannot list own-looking %s', async (col) => {
    await assertFails(
      getDocs(query(collection(as(W1), col), where('createdBy', '==', W1))),
    );
  });

  test.each(owned)('owner can get and list %s', async (col) => {
    await assertSucceeds(getDoc(doc(as(OWNER), `${col}/x`)));
    await assertSucceeds(getDocs(collection(as(OWNER), col)));
  });

  test('owner creates and edits a payment with history', async () => {
    const fields = {
      direction: 'fromBuyer',
      partyId: 'b1',
      amountMillimes: 1000,
      date: Timestamp.now(),
      note: '',
    };
    await assertSucceeds(createVersioned(as(OWNER), 'payments', 'p1', fields, OWNER));
    await assertSucceeds(
      amend(
        as(OWNER),
        'payments',
        'p1',
        { ...fields, createdBy: OWNER, seasonId: 's1', status: 'active', version: 1 },
        { amountMillimes: 2000 },
        OWNER,
      ),
    );
  });

  test('worker cannot create payment, expense or price', async () => {
    await assertFails(
      createVersioned(as(W1), 'payments', 'p1', { amountMillimes: 1 }, W1),
    );
    await assertFails(
      createVersioned(as(W1), 'expenses', 'e1', { amountMillimes: 1 }, W1),
    );
    await assertFails(
      createVersioned(as(W1), 'movementPrices', 'm1', { buyPriceMillimesPerKg: 1 }, W1),
    );
  });

  test('owner sets a movement price with history', async () => {
    await assertSucceeds(
      createVersioned(as(OWNER), 'movementPrices', 'm1', { buyPriceMillimesPerKg: 4500 }, OWNER),
    );
  });

  test('worker cannot create a movement with its price in one batch', async () => {
    await assertFails(
      createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1, {
        extra: (b, db) =>
          b.set(doc(db, 'movementPrices/m1'), { buyPriceMillimesPerKg: 1 }),
      }),
    );
  });
});

// --------------------------------------------------------------- movements

describe('movements', () => {
  test('worker creates movement v1 with history', async () => {
    await assertSucceeds(createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1));
  });

  test('worker reads movements', async () => {
    await seedMovement('m1', W2);
    await assertSucceeds(getDoc(doc(as(W1), 'movements/m1')));
    await assertSucceeds(getDocs(collection(as(W1), 'movements')));
  });

  test('create without history rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1, { skipHistory: true }),
    );
  });

  test('create at version 2 rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1, { override: { version: 2 } }),
    );
  });

  test('create in another user\'s name rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1, { override: { createdBy: W2 } }),
    );
  });

  test('create with a client createdAt rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1, {
        override: { createdAt: Timestamp.fromMillis(Date.now() + 3 * DAY) },
      }),
    );
  });

  test('create already cancelled rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'movements', 'm1', MOVEMENT, W1, { override: { status: 'cancelled' } }),
    );
  });

  test('unauthenticated, stranger and deactivated worker cannot create', async () => {
    await assertFails(createVersioned(anon(), 'movements', 'm1', MOVEMENT, 'x'));
    await assertFails(createVersioned(as(STRANGER), 'movements', 'm2', MOVEMENT, STRANGER));
    await assertFails(createVersioned(as(W_OFF), 'movements', 'm3', MOVEMENT, W_OFF));
  });

  test('stranger and deactivated worker cannot read operational data', async () => {
    await seedMovement('m1', W1);
    await assertFails(getDoc(doc(as(STRANGER), 'movements/m1')));
    await assertFails(getDocs(collection(as(W_OFF), 'movements')));
    await assertFails(getDocs(collection(anon(), 'farmers')));
  });

  test('worker edits and cancels own movement the same day', async () => {
    const db = as(W1);
    await assertSucceeds(createVersioned(db, 'movements', 'm1', MOVEMENT, W1));
    await assertSucceeds(
      amend(db, 'movements', 'm1', STORED_MOVEMENT, { boxCount: 11 }, W1),
    );
    await assertSucceeds(
      amend(db, 'movements', 'm1', { ...STORED_MOVEMENT, boxCount: 11, version: 2 }, { status: 'cancelled' }, W1),
    );
  });

  test('worker cannot update another worker\'s movement', async () => {
    await seedMovement('m1', W2);
    await assertFails(
      amend(as(W1), 'movements', 'm1', { ...STORED_MOVEMENT, createdBy: W2 }, { boxCount: 11 }, W1),
    );
  });

  test('worker cannot cancel another worker\'s movement', async () => {
    await seedMovement('m1', W2);
    await assertFails(
      amend(as(W1), 'movements', 'm1', { ...STORED_MOVEMENT, createdBy: W2 }, { status: 'cancelled' }, W1),
    );
  });

  test('worker cannot update own movement from yesterday', async () => {
    await seedMovement('m1', W1, yesterday());
    await assertFails(
      amend(as(W1), 'movements', 'm1', STORED_MOVEMENT, { boxCount: 11 }, W1),
    );
  });

  test('owner updates any movement any day', async () => {
    await seedMovement('m1', W1, yesterday());
    await assertSucceeds(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { status: 'cancelled' }, OWNER),
    );
  });

  test('stale update (version not +1) rejected', async () => {
    await seedMovement('m1', W1);
    await assertFails(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { boxCount: 11 }, OWNER, { version: 1 }),
    );
    await assertFails(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { boxCount: 11 }, OWNER, { version: 3 }),
    );
  });

  // Two phones edited m1 offline, both as version 2. The app's retry after
  // the rejection re-applies its change on the server version (2) as 3.
  test('concurrent edit: second v2 rejected, its retry as v3 accepted', async () => {
    await seedMovement('m1', W1);
    await assertSucceeds(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { note: 'phone A' }, OWNER),
    );
    await assertFails(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { boxCount: 11 }, OWNER),
    );
    const server = { ...STORED_MOVEMENT, note: 'phone A', version: 2 };
    await assertSucceeds(
      amend(as(OWNER), 'movements', 'm1', server, { boxCount: 11 }, OWNER),
    );
  });

  test('update without history rejected', async () => {
    await seedMovement('m1', W1);
    await assertFails(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { boxCount: 11 }, OWNER, { skipHistory: true }),
    );
  });

  test.each([
    ['createdAt', Timestamp.fromMillis(Date.now() + DAY)],
    ['createdBy', W2],
    ['seasonId', 's2'],
  ])('update changing %s rejected', async (field, value) => {
    await seedMovement('m1', W1);
    await assertFails(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { [field]: value }, OWNER),
    );
  });

  test('update to an unknown status rejected', async () => {
    await seedMovement('m1', W1);
    await assertFails(
      amend(as(OWNER), 'movements', 'm1', STORED_MOVEMENT, { status: 'deleted' }, OWNER),
    );
  });

  test('delete always rejected', async () => {
    await seedMovement('m1', W1);
    await assertFails(deleteDoc(doc(as(W1), 'movements/m1')));
    await assertFails(deleteDoc(doc(as(OWNER), 'movements/m1')));
  });
});

// ------------------------------------------------------------------ history

describe('history', () => {
  test('history alone (no matching doc write) rejected', async () => {
    await seedMovement('m1', W1);
    await assertFails(
      setDoc(doc(as(W1), 'history/movements_m1_2'), {
        path: 'movements/m1',
        version: 2,
        data: {},
        by: W1,
        at: serverTimestamp(),
      }),
    );
  });

  test('history whose data differs from the doc rejected', async () => {
    const db = as(W1);
    const b = writeBatch(db);
    b.set(doc(db, 'movements/m1'), {
      ...STORED_MOVEMENT,
      createdAt: serverTimestamp(),
    });
    b.set(doc(db, 'history/movements_m1_1'), {
      path: 'movements/m1',
      version: 1,
      data: { ...STORED_MOVEMENT, boxCount: 99 },
      by: W1,
      at: serverTimestamp(),
    });
    await assertFails(b.commit());
  });

  test('history update and delete rejected', async () => {
    await seed('history/movements_m1_1', { path: 'movements/m1', version: 1 });
    await assertFails(
      updateDoc(doc(as(OWNER), 'history/movements_m1_1'), { version: 1 }),
    );
    await assertFails(deleteDoc(doc(as(OWNER), 'history/movements_m1_1')));
  });
});

// ------------------------------------------------------ farmers and numbers

describe('farmers and farmerNumbers', () => {
  const guard = (n, farmerId, uid) => (b, db) =>
    b.set(doc(db, `farmerNumbers/${n}`), {
      farmerId,
      createdBy: uid,
      createdAt: serverTimestamp(),
    });

  test('worker adds a farmer with its number guard', async () => {
    const db = as(W1);
    await assertSucceeds(
      createVersioned(db, 'farmers', 'f1', { number: 17, name: 'علي', phone: '' }, W1, {
        extra: guard(17, 'f1', W1),
      }),
    );
    await assertSucceeds(getDoc(doc(db, 'farmerNumbers/17')));
  });

  test('farmer without its number guard rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'farmers', 'f1', { number: 17, name: 'علي', phone: '' }, W1),
    );
  });

  test('second create of farmerNumbers/17 rejected', async () => {
    const db = as(W1);
    await assertSucceeds(
      createVersioned(db, 'farmers', 'f1', { number: 17, name: 'علي', phone: '' }, W1, {
        extra: guard(17, 'f1', W1),
      }),
    );
    await assertFails(
      createVersioned(db, 'farmers', 'f2', { number: 17, name: 'سالم', phone: '' }, W1, {
        extra: guard(17, 'f2', W1),
      }),
    );
    await assertFails(
      setDoc(doc(as(OWNER), 'farmerNumbers/17'), {
        farmerId: 'f2',
        createdBy: OWNER,
        createdAt: serverTimestamp(),
      }),
    );
  });

  test('farmerNumbers update and delete rejected', async () => {
    await seed('farmerNumbers/17', { farmerId: 'f1', createdBy: W1 });
    await assertFails(
      updateDoc(doc(as(OWNER), 'farmerNumbers/17'), { farmerId: 'f2' }),
    );
    await assertFails(deleteDoc(doc(as(OWNER), 'farmerNumbers/17')));
  });

  const FARMER = {
    number: 17,
    name: 'علي',
    phone: '',
    createdBy: W1,
    seasonId: 's1',
    status: 'active',
    version: 1,
  };

  test('owner renumbers a farmer with a new guard; worker cannot', async () => {
    await seed('farmers/f1', { ...FARMER, createdAt: Timestamp.now() });
    await seed('farmerNumbers/17', { farmerId: 'f1', createdBy: W1 });
    await assertFails(
      amend(as(W1), 'farmers', 'f1', FARMER, { number: 18 }, W1, {
        extra: guard(18, 'f1', W1),
      }),
    );
    const db = as(OWNER);
    await assertSucceeds(
      amend(db, 'farmers', 'f1', FARMER, { number: 18 }, OWNER, {
        extra: guard(18, 'f1', OWNER),
      }),
    );
  });

  test('renumber without a new guard rejected', async () => {
    await seed('farmers/f1', { ...FARMER, createdAt: Timestamp.now() });
    await assertFails(
      amend(as(OWNER), 'farmers', 'f1', FARMER, { number: 18 }, OWNER),
    );
  });

  test('worker can add a buyer but not edit it; owner edits', async () => {
    const fields = { type: 'factory', name: 'معمل', phone: '', address: '' };
    await assertSucceeds(createVersioned(as(W1), 'buyers', 'b1', fields, W1));
    const stored = { ...fields, createdBy: W1, seasonId: 's1', status: 'active', version: 1 };
    await assertFails(amend(as(W1), 'buyers', 'b1', stored, { name: 'x' }, W1));
    await assertSucceeds(amend(as(OWNER), 'buyers', 'b1', stored, { name: 'x' }, OWNER));
  });
});

// ------------------------------------------------------------------ photos

describe('photos and photoData', () => {
  const thumb = Bytes.fromUint8Array(new Uint8Array(1000));
  const PHOTO = {
    partyType: 'farmer',
    partyId: 'f1',
    thumb,
    note: '',
    date: Timestamp.now(),
  };
  const STORED_PHOTO = { ...PHOTO, createdBy: W1, seasonId: 's1', status: 'active', version: 1 };

  beforeEach(async () => {
    await seed('photos/p1', { ...STORED_PHOTO, createdAt: Timestamp.now() });
    await seed('photos/p2', { ...STORED_PHOTO, createdBy: W2, createdAt: Timestamp.now() });
    await seed('photoData/p1', { jpeg: thumb, createdBy: W1 });
    await seed('photoData/p2', { jpeg: thumb, createdBy: W2 });
  });

  test('worker reads own photo, not another\'s', async () => {
    const db = as(W1);
    await assertSucceeds(getDoc(doc(db, 'photos/p1')));
    await assertSucceeds(getDoc(doc(db, 'photoData/p1')));
    await assertFails(getDoc(doc(db, 'photos/p2')));
    await assertFails(getDoc(doc(db, 'photoData/p2')));
  });

  test('worker lists only own photos', async () => {
    const db = as(W1);
    await assertSucceeds(
      getDocs(query(collection(db, 'photos'), where('createdBy', '==', W1))),
    );
    await assertFails(getDocs(collection(db, 'photos')));
  });

  test('every staff member sees box photos, outsiders do not', async () => {
    await seed('photos/bx', {
      ...STORED_PHOTO, partyType: 'buyerBoxes', partyId: 'b1', createdBy: OWNER,
      createdAt: Timestamp.now(),
    });
    await seed('photoData/bx', { jpeg: thumb, createdBy: OWNER, shared: true });
    const db = as(W2);
    await assertSucceeds(getDoc(doc(db, 'photos/bx')));
    await assertSucceeds(getDoc(doc(db, 'photoData/bx')));
    await assertSucceeds(getDocs(query(collection(db, 'photos'),
      where('partyType', '==', 'buyerBoxes'), where('partyId', '==', 'b1'))));
    await assertFails(getDocs(query(collection(db, 'photos'),
      where('partyType', '==', 'farmer'), where('partyId', '==', 'f1'))));
    await assertFails(getDoc(doc(as('stranger'), 'photos/bx')));
    await assertFails(getDoc(doc(as('stranger'), 'photoData/bx')));
  });

  test('owner reads every photo', async () => {
    await assertSucceeds(getDocs(collection(as(OWNER), 'photos')));
    await assertSucceeds(getDoc(doc(as(OWNER), 'photoData/p2')));
  });

  test('worker creates photo and photoData', async () => {
    const db = as(W1);
    await assertSucceeds(createVersioned(db, 'photos', 'p3', PHOTO, W1));
    await assertSucceeds(
      setDoc(doc(db, 'photoData/p3'), {
        jpeg: Bytes.fromUint8Array(new Uint8Array(500 * 1024)),
        createdBy: W1,
      }),
    );
  });

  test('app batch: photo v1 + history + photoData (with movementId), worker and owner', async () => {
    for (const [uid, id] of [[W1, 'pb1'], [OWNER, 'pb2']]) {
      const db = as(uid);
      await assertSucceeds(
        createVersioned(db, 'photos', id, { ...PHOTO, movementId: 'm1', partyType: 'truck', partyId: 'm1' }, uid, {
          extra: (b) =>
            b.set(doc(db, `photoData/${id}`), {
              jpeg: Bytes.fromUint8Array(new Uint8Array(500 * 1024)),
              createdBy: uid,
            }),
        }),
      );
    }
  });

  test('photo in another user\'s name rejected', async () => {
    await assertFails(
      createVersioned(as(W1), 'photos', 'p3', PHOTO, W1, { override: { createdBy: W2 } }),
    );
    await assertFails(
      setDoc(doc(as(W1), 'photoData/p3'), { jpeg: thumb, createdBy: W2 }),
    );
  });

  test('photo > 900 KB rejected', async () => {
    await assertFails(
      setDoc(doc(as(W1), 'photoData/p3'), {
        jpeg: Bytes.fromUint8Array(new Uint8Array(900 * 1024)),
        createdBy: W1,
      }),
    );
  });

  test('photoData is never updated or deleted', async () => {
    await assertFails(
      setDoc(doc(as(OWNER), 'photoData/p1'), { jpeg: thumb, createdBy: W1 }),
    );
    await assertFails(deleteDoc(doc(as(OWNER), 'photoData/p1')));
  });

  test('owner cancels a photo; nothing else may change', async () => {
    await assertFails(
      amend(as(W1), 'photos', 'p1', STORED_PHOTO, { status: 'cancelled' }, W1),
    );
    await assertFails(
      amend(as(OWNER), 'photos', 'p1', STORED_PHOTO, { note: 'x' }, OWNER),
    );
    await assertSucceeds(
      amend(as(OWNER), 'photos', 'p1', STORED_PHOTO, { status: 'cancelled' }, OWNER),
    );
    await assertFails(deleteDoc(doc(as(OWNER), 'photos/p1')));
  });
});

// ---------------------------------------------------------------- settings

describe('settings/app', () => {
  test('first create by the new owner succeeds; second create rejected', async () => {
    await env.clearFirestore();
    const first = { ...SETTINGS, ownerUid: 'boss', pendingWorkers: {} };
    await assertSucceeds(setDoc(doc(as('boss'), 'settings/app'), first));
    await assertFails(
      setDoc(doc(as('intruder'), 'settings/app'), { ...first, ownerUid: 'intruder' }),
    );
  });

  test('create naming someone else as owner rejected', async () => {
    await env.clearFirestore();
    await assertFails(
      setDoc(doc(as('boss'), 'settings/app'), { ...SETTINGS, ownerUid: 'other' }),
    );
  });

  test('any signed-in user reads settings; anonymous does not', async () => {
    await assertSucceeds(getDoc(doc(as(STRANGER), 'settings/app')));
    await assertFails(getDoc(doc(anon(), 'settings/app')));
  });

  test('owner versions settings with history; worker cannot', async () => {
    await assertFails(
      amend(as(W1), 'settings', 'app', SETTINGS, { overdueDays: 5 }, W1),
    );
    await assertSucceeds(
      amend(as(OWNER), 'settings', 'app', SETTINGS, { overdueDays: 5 }, OWNER),
    );
  });

  test('settings update without history or changing ownerUid rejected', async () => {
    await assertFails(
      amend(as(OWNER), 'settings', 'app', SETTINGS, { overdueDays: 5 }, OWNER, { skipHistory: true }),
    );
    await assertFails(
      amend(as(OWNER), 'settings', 'app', SETTINGS, { ownerUid: W1 }, OWNER),
    );
  });

  // The app's start-new-season write: season v1 + history, settings v+1 with
  // the new activeSeasonId + history, all in one batch.
  const startSeason = (uid, { skipSettingsHistory = false } = {}) =>
    createVersioned(
      as(uid),
      'seasons',
      'sNew',
      { name: 'موسم 2027', startDate: Timestamp.fromMillis(Date.UTC(2027, 8, 1)) },
      uid,
      {
        override: { seasonId: 'sNew' },
        extra: (b, db) => {
          const full = { ...SETTINGS, activeSeasonId: 'sNew', version: 2 };
          b.update(doc(db, 'settings/app'), full);
          if (!skipSettingsHistory) {
            b.set(doc(db, 'history/settings_app_2'), {
              path: 'settings/app',
              version: 2,
              data: full,
              by: uid,
              at: serverTimestamp(),
            });
          }
        },
      },
    );

  test('owner starts a season in one batch (season + settings, both versioned)', async () => {
    await assertSucceeds(startSeason(OWNER));
  });

  test('a worker cannot start a season', async () => {
    await assertFails(startSeason(W1));
  });

  test('starting a season without the settings history is rejected', async () => {
    await assertFails(startSeason(OWNER, { skipSettingsHistory: true }));
  });

  test('owner amend adding agencyName and hidden lists succeeds', async () => {
    await assertSucceeds(
      amend(
        as(OWNER),
        'settings',
        'app',
        SETTINGS,
        {
          agencyName: 'وكالة النخلة',
          hiddenVarieties: ['علّيق'],
          hiddenExpenseCategories: ['كراء'],
        },
        OWNER,
      ),
    );
  });
});

// ------------------------------------------------------------------- users

describe('users', () => {
  const NEW = { username: 'newguy', displayName: 'جديد', role: 'worker', active: true };

  test('pending worker creates own users doc', async () => {
    await assertSucceeds(setDoc(doc(as('newguy'), 'users/newguy'), NEW));
  });

  test('new owner creates settings and own owner profile in one batch', async () => {
    await env.clearFirestore();
    const db = as('boss');
    const b = writeBatch(db);
    b.set(doc(db, 'settings/app'), { ...SETTINGS, ownerUid: 'boss', pendingWorkers: {} });
    b.set(doc(db, 'users/boss'), { username: 'boss', displayName: 'م', role: 'owner', active: true });
    await assertSucceeds(b.commit());
    await assertFails(
      setDoc(doc(as(W1), `users/${W1}x`), { ...NEW, username: `${W1}x`, role: 'owner' }),
    );
  });

  test('worker without pending flag rejected', async () => {
    await assertFails(
      setDoc(doc(as('other'), 'users/other'), { ...NEW, username: 'other' }),
    );
  });

  test('claiming a pending username with another email rejected', async () => {
    await assertFails(setDoc(doc(as('sneaky'), 'users/sneaky'), NEW));
  });

  test('pending worker cannot self-create as owner or for another uid', async () => {
    await assertFails(
      setDoc(doc(as('newguy'), 'users/newguy'), { ...NEW, role: 'owner' }),
    );
    await assertFails(setDoc(doc(as('newguy'), 'users/x'), NEW));
  });

  test('worker reads self only; owner reads all', async () => {
    await assertSucceeds(getDoc(doc(as(W1), `users/${W1}`)));
    await assertFails(getDoc(doc(as(W1), `users/${W2}`)));
    await assertFails(getDocs(collection(as(W1), 'users')));
    await assertSucceeds(getDocs(collection(as(OWNER), 'users')));
  });

  test('only owner deactivates; worker cannot reactivate self', async () => {
    await assertFails(updateDoc(doc(as(W_OFF), `users/${W_OFF}`), { active: true }));
    await assertFails(updateDoc(doc(as(W1), `users/${W1}`), { role: 'owner' }));
    await assertSucceeds(updateDoc(doc(as(OWNER), `users/${W1}`), { active: false }));
    await assertFails(deleteDoc(doc(as(OWNER), `users/${W1}`)));
  });
});

describe('staff, attendance, day rates and advances', () => {
  const CHIEF = 'chief1';
  beforeEach(async () => {
    await seed(`users/${CHIEF}`, {
      username: CHIEF,
      displayName: CHIEF,
      role: 'chief',
      active: true,
    });
  });

  test('owner adds staff; worker and chief cannot; all staff read it', async () => {
    await assertSucceeds(
      createVersioned(as(OWNER), 'staff', 's1', { name: 'علي', phone: '' }, OWNER),
    );
    await assertFails(
      createVersioned(as(W1), 'staff', 's2', { name: 'x', phone: '' }, W1),
    );
    await assertFails(
      createVersioned(as(CHIEF), 'staff', 's3', { name: 'x', phone: '' }, CHIEF),
    );
    await assertSucceeds(getDocs(collection(as(W1), 'staff')));
    await assertSucceeds(getDocs(collection(as(CHIEF), 'staff')));
  });

  test('chief marks in and out the same day; plain worker cannot', async () => {
    const fields = { staffId: 's1', inAt: Timestamp.now() };
    await assertSucceeds(
      createVersioned(as(CHIEF), 'attendance', 'a1', fields, CHIEF),
    );
    await assertSucceeds(
      amend(
        as(CHIEF),
        'attendance',
        'a1',
        { ...fields, createdBy: CHIEF, seasonId: 's1', status: 'active', version: 1 },
        { outAt: Timestamp.now() },
        CHIEF,
      ),
    );
    await assertFails(
      createVersioned(as(W1), 'attendance', 'a2', fields, W1),
    );
    await assertFails(getDocs(collection(as(W1), 'attendance')));
    await assertSucceeds(getDocs(collection(as(CHIEF), 'attendance')));
  });

  test('chief cannot fix a shift from yesterday; owner can', async () => {
    const stored = {
      staffId: 's1',
      inAt: yesterday(),
      createdBy: CHIEF,
      createdAt: yesterday(),
      seasonId: 's1',
      status: 'active',
      version: 1,
    };
    await seed('attendance/a1', stored);
    await assertFails(
      amend(as(CHIEF), 'attendance', 'a1', stored, { outAt: Timestamp.now() }, CHIEF),
    );
    await assertSucceeds(
      amend(as(OWNER), 'attendance', 'a1', stored, { outAt: Timestamp.now() }, OWNER),
    );
  });

  test('a chief counts as a worker for operational data', async () => {
    await assertSucceeds(
      createVersioned(as(CHIEF), 'movements', 'm1', MOVEMENT, CHIEF),
    );
  });

  test.each(['staffRates', 'advances', 'buyerPrices'])('%s is owner only', async (col) => {
    await assertSucceeds(
      createVersioned(as(OWNER), col, 'x1', { amountMillimes: 1, staffId: 's1' }, OWNER),
    );
    await assertFails(getDocs(collection(as(CHIEF), col)));
    await assertFails(getDocs(collection(as(W1), col)));
    await assertFails(
      createVersioned(as(CHIEF), col, 'x2', { amountMillimes: 1, staffId: 's1' }, CHIEF),
    );
  });
});
