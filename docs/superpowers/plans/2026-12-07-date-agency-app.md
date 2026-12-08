# Date Agency App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Arabic, RTL, offline-first Android app for a date-buying agency that tracks boxes (factory → agency → farmer → agency → truck), weights (قائم / صافي / وزن المعمل), buy/sell prices, debts and instalments, expenses, voucher photos, and profit, for one owner and several workers who never see money.

**Architecture:** Flutter app over Cloud Firestore (Firebase Spark free plan, offline persistence on). All balances are *computed* from immutable-ish movement documents by a pure-Dart domain layer (no stored counters), so offline writes from several phones never conflict on totals. Money and price data live in separate owner-only collections, enforced by Firestore Security Rules; every edit bumps a `version` and must create a matching history doc in the same batch, which the rules verify with `existsAfter`.

**Tech Stack:** Flutter (stable) / Dart 3, `cloud_firestore`, `firebase_auth`, `firebase_core`, `flutter_riverpod`, `go_router`, `intl` (ar_TN), `image_picker`, `flutter_image_compress`, `pdf` + `printing`, `share_plus`, `excel`, `url_launcher`; tests: `flutter_test`, `fake_cloud_firestore`, `firebase_auth_mocks`; rules tests: Node + `@firebase/rules-unit-testing` + Firestore emulator (`firebase-tools`).

**Spec:** `docs/superpowers/specs/2026-12-07-date-agency-app-design.md` (Arabic). Mockups: `docs/mockups/screens.html` (theme `t2`).

## Global Constraints

- Android only; distributed as an APK (no Play Store). `minSdk 24` (Android 7.0+; Flutter 3.50 minimum — its build migrates lower values up).
- Firebase **Spark** plan: no Cloud Functions, no Cloud Storage, no SMS, no push. Everything enforced in Security Rules.
- UI entirely Arabic, `TextDirection.rtl`, locale `ar_TN`, font Cairo (bundled asset, also used in PDFs).
- Owner's vocabulary, verbatim: قائم، صافي، مخطر (pl. مخاطر)، سوم، صندوق، فيشة، نومرو، وزن المعمل، نسال المعامل، الفلاحة يسالوني، يسالني.
- Theme "أخضر النخلة": primary `#2f5d3a`, background `#eef3ec`, card `#ffffff`, ink `#1f2d22`, muted `#6c7c6e`, accent/gold `#c9962b`, positive `#2f7d45`, negative `#b5452f`.
- Units: money stored as `int` millimes (1 د = 1000), shown with 3 decimals; weights stored as `int` grams, shown in كغ.
- صافي = قائم − (عدد الصناديق × وزن الصندوق); tare is typed by the user on every مخطر/truck.
- Sale value is computed on **وزن المعمل**, never agency weight. Truck transport cost is the factory's and is never an expense.
- A factory truck carries only that factory's boxes (box owner = buyer).
- Nothing is ever deleted: cancel = `status: 'cancelled'` (excluded from all totals, still listed); edit = new version + history doc.
- Workers: can create operational movements and photos; can edit/cancel only their own movements on the same calendar day; never read prices, factory weight, payments, expenses, profit, or others' photos.
- Default varieties (date grades, "صنف"): صنف أول، صنف ثاني، مجبودة، بث صنف أول، بث صنف ثاني، بث مجبودة، ميني، كاج، عرجون، علفة. Default expense categories: يد عاملة تعبية، يد عاملة أخرى، كراء، ضوء وماء، أخرى. Owner can add to both.
- Overdue-boxes alert threshold default: 10 days (owner-editable setting).
- Photos: JPEG, longest side 1280 px, quality 70, must be < 900 KB, stored as a Firestore `Blob` in `photos/{id}`; never loaded in lists.
- Worker login: username + password; Firebase email = `<username>@agency.local`.
- Founder credit: photo `app/assets/images/founder.jpg` (circular, 72 px) with the text `تصميم أحمد عذري` beside it, shown at the bottom of the login screen (Task 6) and in an "حول التطبيق" section of settings (Task 14).

## Review Focus

1. **Arabic-Indic digits and comma decimals** (`٢٫٥`, `2,5`) typed on Arabic keyboards → parsed as 2.5, never rejected or misread. Test in Task 1.
2. **Gross less than boxes × tare** (typo) → form blocks save with "الصافي ما ينجمش يكون أقل من 0", never a negative صافي. Test in Tasks 1 and 8.
3. **Same farmer number entered on two phones while offline** → the second sync is rejected by rules (`farmerNumbers/{n}` is create-only) and the app shows the farmer as "نومرو مكرّر" for the owner to fix. Tests in Tasks 5 and 7.
4. **Two phones edit the same movement offline** → the stale write (same `version`) is rejected by rules; the history keeps the accepted one; the losing phone shows a sync-failed badge. Tests in Tasks 4 and 5.
5. **Worker querying money collections directly** (or a list query over `movementPrices`) → permission denied; worker UI never even subscribes. Tests in Tasks 5 and 6.

---

## File Structure

```
app/                                   Flutter project root
  pubspec.yaml
  assets/fonts/Cairo-*.ttf
  lib/main.dart                        bootstrap, Firebase init, ProviderScope
  lib/app.dart                         MaterialApp.router, RTL, theme, locale
  lib/theme.dart                       palm-green ThemeData
  lib/strings.dart                     all Arabic UI copy (single source)
  lib/domain/units.dart                Millimes, Grams, parseNumber, formatting
  lib/domain/models.dart               Farmer, Buyer, Movement (+ kinds), Price docs, Payment, Expense, Photo, Season, AppUser
  lib/domain/box_balances.dart         box balance computations
  lib/domain/accounts.dart             dates stock, farmer/buyer accounts, summary, profit, alerts
  lib/data/firestore_paths.dart        collection names
  lib/data/repositories.dart           Firestore CRUD with versioned edits + history
  lib/data/auth_service.dart           login, owner bootstrap, worker creation (secondary app)
  lib/data/providers.dart              Riverpod providers (streams, current user/role)
  lib/ui/widgets/                      number_field.dart, stat_card.dart, money_text.dart, call_button.dart
  lib/ui/auth/                         login_screen.dart, owner_setup_screen.dart
  lib/ui/home/home_screen.dart
  lib/ui/farmers/                      farmers_list_screen.dart, farmer_file_screen.dart, farmer_form_screen.dart
  lib/ui/buyers/                       buyers_list_screen.dart, buyer_file_screen.dart, buyer_form_screen.dart
  lib/ui/movements/                    delivery_form_screen.dart (مخطر), box_movement_form_screen.dart, truck_form_screen.dart, truck_completion_screen.dart, pending_lists_screen.dart, movement_history_screen.dart
  lib/ui/money/                        payment_form_screen.dart, expense_form_screen.dart, expenses_screen.dart
  lib/ui/photos/                       photo_strip.dart, photo_viewer_screen.dart, photo_capture.dart
  lib/ui/settings/                     settings_screen.dart (workers, varieties, categories, threshold, seasons)
  lib/export/receipt_pdf.dart          WhatsApp receipt
  lib/export/excel_export.dart
  test/...                             mirrors lib/
firebase/
  firestore.rules
  firestore.indexes.json
  firebase.json
  rules-test/package.json, rules.test.js
docs/SETUP-ar.md                       owner-facing Arabic setup guide (Firebase project, install APK)
```

## Firestore Data Model

All docs carry `createdBy` (uid), `createdAt` (server timestamp), `version` (int, starts 1), `status` (`active`|`cancelled`), `seasonId`.

| Collection | Readable by | Fields |
|---|---|---|
| `settings/app` | all signed-in | `ownerUid`, `varieties: List<String>`, `expenseCategories: List<String>`, `overdueDays: int`, `activeSeasonId` |
| `users/{uid}` | self + owner | `username`, `displayName`, `role` (`owner`/`worker`), `active` |
| `seasons/{id}` | all | `name`, `startDate` |
| `farmers/{id}` | all | `number: int`, `name`, `phone` |
| `farmerNumbers/{number}` | all | `farmerId` (create-only uniqueness guard) |
| `buyers/{id}` | all | `type` (`factory`/`person`), `name`, `phone`, `address` |
| `movements/{id}` | all (operational only, no money) | `kind`, `date`, `farmerId?`, `buyerId?` (also box owner), `boxCount`, `tareGrams?`, `grossGrams?`, `variety?`, `truck?{plate, driverName, driverPhone}`, `varietyLines?[{variety, agencyNetGrams}]`, `note` |
| `movementPrices/{movementId}` | owner | `buyPriceMillimesPerKg?` (delivery); `factoryWeightGrams?`, `saleLines?[{variety, factoryGrams, priceMillimesPerKg}]` (truck) |
| `payments/{id}` | owner | `direction` (`fromBuyer`/`toFarmer`), `partyId`, `amountMillimes`, `date`, `note` |
| `expenses/{id}` | owner | `category`, `amountMillimes`, `date`, `note`, `truckMovementId?` |
| `photos/{id}` | owner; worker if `createdBy == uid` | `partyType` (`farmer`/`buyer`/`truck`), `partyId`, `movementId?`, `thumb: Blob` (240 px), `note`, `date` |
| `photoData/{id}` | same as `photos` | `jpeg: Blob` (full image, < 900 KB), `createdBy` |
| `history/{docPath with / → _}_{version}` | owner | `path`, `version`, `data` (full new snapshot), `by`, `at` |

`MovementKind` values: `factoryBoxesIn`, `factoryBoxesReturn`, `farmerBoxesOut`, `farmerEmptyReturn`, `delivery` (مخطر), `shipment` (truck/sale), `boxesLost`.

---

### Task 0: Toolchain and app shell

**Files:**
- Create: `app/` via `flutter create --org tn.agency --project-name date_agency --platforms android app`
- Create: `app/lib/main.dart`, `app/lib/app.dart`, `app/lib/theme.dart`, `app/lib/strings.dart`, `app/assets/fonts/Cairo-{Regular,SemiBold,Bold,ExtraBold}.ttf`
- Test: `app/test/app_shell_test.dart`

**Interfaces:**
- Produces: `buildTheme() -> ThemeData` (theme.dart); `class S` with static Arabic strings (strings.dart); `DateAgencyApp` widget (app.dart) taking a `GoRouter`.

- [ ] **Step 1:** Install Flutter stable into `/opt/flutter` and Android cmdline-tools + platform 34 + build-tools into `/opt/android-sdk`; `flutter doctor --android-licenses` accepted. Verify: `flutter doctor` shows Flutter and Android toolchain ✓.
- [ ] **Step 2:** Create the project; add dependencies from Tech Stack to `pubspec.yaml`; download Cairo from Google Fonts into `assets/fonts` and register it.
- [ ] **Step 3: Write failing test** `app shell is RTL Arabic with palm-green theme`: pump `DateAgencyApp` with a one-route router showing `Text(S.appTitle)`; expect `Directionality.of(ctx) == TextDirection.rtl`, `Theme.of(ctx).colorScheme.primary == Color(0xFF2F5D3A)`, `find.text('وكالة التمور')` found.
- [ ] **Step 4:** Run `cd app && flutter test test/app_shell_test.dart` → FAIL.
- [ ] **Step 5:** Implement theme (Global Constraints colours, Cairo, large input text 20sp bold, 16px rounded cards), `S.appTitle = 'وكالة التمور'`, app with `locale: Locale('ar','TN')`, localization delegates, `builder` forcing RTL.
- [ ] **Step 6:** Run test → PASS. `flutter analyze` → no issues.
- [ ] **Step 7:** Commit `feat: flutter app shell with RTL Arabic palm-green theme`.

### Task 1: Units, parsing and net-weight rule

**Files:**
- Create: `app/lib/domain/units.dart`, `app/lib/domain/models.dart`
- Test: `app/test/domain/units_test.dart`, `app/test/domain/models_test.dart`

**Interfaces:**
- Produces:
  - `double? parseNumber(String input)` — accepts Western and Arabic-Indic digits (`٠-٩`), `.` `,` `٫` as decimal separator, surrounding spaces; returns null for empty/invalid.
  - `int kgToGrams(double kg)`; `String formatKg(int grams)` → up to 1 decimal with `.`, suffix ` كغ` (e.g. `'500 كغ'`, `'2.5 كغ'`).
  - `int dinarsToMillimes(double d)`; `String formatMoney(int millimes)` → 3 decimals, `.` as decimal point, no thousands separator, suffix ` د` (e.g. `'2.500 د'` = 2.5 dinars).
  - `int netGrams({required int grossGrams, required int boxCount, required int tareGrams})` — throws `NegativeNetException` if result < 0.
  - `int valueMillimes({required int grams, required int priceMillimesPerKg})` = `(grams * priceMillimesPerKg / 1000).round()`.
  - Models (immutable, `fromMap`/`toMap`): `Farmer{id, number, name, phone}`, `Buyer{id, type, name, phone, address}`, `Movement{id, kind, date, seasonId, farmerId, buyerId, boxCount, tareGrams, grossGrams, variety, truck, varietyLines, note, status, createdBy, version}` with getter `int? get netGrams`, `DeliveryPrice{movementId, buyPriceMillimesPerKg}`, `ShipmentPrice{movementId, factoryWeightGrams, saleLines}`, `Payment`, `Expense`, `Photo`, `Season`, `AppUser{uid, username, role}`, enums `MovementKind`, `BuyerType`, `Role`, `PaymentDirection`.

- [ ] **Step 1: Write failing tests:**
  - `parseNumber('٢٫٥') == 2.5`, `parseNumber('2,5') == 2.5`, `parseNumber(' 520 ') == 520`, `parseNumber('abc') == null`, `parseNumber('') == null`.
  - `netGrams(grossGrams: 520000, boxCount: 10, tareGrams: 2000) == 500000`.
  - `netGrams(grossGrams: 10000, boxCount: 10, tareGrams: 2000)` throws `NegativeNetException`.
  - `valueMillimes(grams: 500000, priceMillimesPerKg: 2500) == 1250000`; `valueMillimes(grams: 255000, priceMillimesPerKg: 2400) == 612000`.
  - `formatMoney(1862000) == '1862.000 د'`; `formatKg(500000) == '500 كغ'`; `formatKg(2500) == '2.5 كغ'`.
  - Round-trip: `Movement.fromMap(m.toMap()) == m` for a delivery and a shipment.
- [ ] **Step 2:** Run `cd app && flutter test test/domain` → FAIL (undefined names).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `flutter test test/domain` → PASS.
- [ ] **Step 5:** Commit `feat: units, number parsing, net weight and models`.

### Task 2: Box balances

**Files:**
- Create: `app/lib/domain/box_balances.dart`
- Test: `app/test/domain/box_balances_test.dart`

**Interfaces:**
- Consumes: `Movement`, `MovementKind` (Task 1).
- Produces:
  - `class FactoryBoxBalance { int owedToFactory; int emptyInAgency; int withFarmers; int fullInAgency; int lost; }`
  - `Map<String, FactoryBoxBalance> boxBalancesByFactory(Iterable<Movement> ms)` (keyed by box-owner `buyerId`).
  - `class FarmerBoxBalance { int taken; int returnedFull; int returnedEmpty; int lost; int get stillHeld => taken - returnedFull - returnedEmpty - lost; }`
  - `FarmerBoxBalance farmerBoxBalance(String farmerId, Iterable<Movement> ms)`.

Formulas (cancelled movements ignored), per factory F:
- owedToFactory = Σ factoryBoxesIn − Σ shipment.boxCount (buyer F) − Σ factoryBoxesReturn. Lost boxes stay owed (no subtraction).
- emptyInAgency = Σ factoryBoxesIn − Σ farmerBoxesOut + Σ farmerEmptyReturn − Σ factoryBoxesReturn.
- withFarmers = Σ farmerBoxesOut − Σ delivery.boxCount − Σ farmerEmptyReturn − Σ boxesLost.
- fullInAgency = Σ delivery.boxCount − Σ shipment.boxCount.
- lost = Σ boxesLost.

- [ ] **Step 1: Write failing tests** with a scenario: factory F sends 100; farmer A takes 50; A delivers 10, 5, 10; A returns 3 empty; A loses 2; truck of F takes 20; agency returns 10 empty to F. Expect F: owedToFactory 70, emptyInAgency 43, withFarmers 20, fullInAgency 5, lost 2; A: stillHeld 20. Plus: a cancelled delivery of 5 changes nothing; a person sale (`shipment` to a `person` buyer with boxCount 0) changes nothing.
- [ ] **Step 2:** `cd app && flutter test test/domain/box_balances_test.dart` → FAIL. **Step 3:** Implement. **Step 4:** Same → PASS.
- [ ] **Step 5:** Commit `feat: box balance computations`.

### Task 3: Accounts, stock, summary, alerts

**Files:**
- Create: `app/lib/domain/accounts.dart`
- Test: `app/test/domain/accounts_test.dart`

**Interfaces:**
- Consumes: Task 1 models, Task 2 functions.
- Produces:
  - `class DateRange { DateTime from; DateTime to; bool contains(DateTime d); }` with factories `today()`, `thisWeek()`, `thisMonth()`, `season(Season s, Season? next)`.
  - `class FarmerAccount { int netGrams; int valueMillimes; int paidMillimes; int get owedByMeMillimes; List<String> unpricedDeliveryIds; }` (owedByMe = يسالني)
  - `FarmerAccount farmerAccount(String farmerId, Iterable<Movement>, Map<String, DeliveryPrice>, Iterable<Payment>)`.
  - `class BuyerAccount { int factoryGrams; int saleMillimes; int paidMillimes; int get owesMeMillimes; List<String> awaitingFactoryWeightIds; }` + `buyerAccount(...)`.
  - `Map<String, int> datesStockGrams(Iterable<Movement>)` keyed by variety: Σ delivery net − Σ shipment `varietyLines.agencyNetGrams`; a line with variety `'الكل'` reduces key `'الكل'` (total-only stock: `totalStockGrams` = Σ delivery net − Σ shipment net).
  - `class Summary { boxes; datesInGrams; datesOutGrams; receivedMillimes; owedToMeMillimes; paidOutMillimes; iOweMillimes; expensesMillimes; profitMillimes; }` + `Summary summarize({movements, prices, payments, expenses, DateRange range})`. Profit = Σ sale value (completed trucks in range) − Σ purchase value (priced deliveries in range) − Σ expenses in range. Balances (owed) are all-time up to `range.to` (carry-over across seasons is automatic).
  - `List<OverdueFarmer> overdueFarmers(Iterable<Movement>, DateTime now, int overdueDays)` — farmers with `stillHeld > 0` whose most recent `farmerBoxesOut` is older than `overdueDays` and who have no delivery in the last `overdueDays`.
  - `int truckNetAfterLabourMillimes(String truckId, Map<String, ShipmentPrice>, Iterable<Expense>)` = truck sale value − expenses linked to it; UI label "بعد اليد العاملة" (purchase cost is not attributable per truck).

- [ ] **Step 1: Write failing tests** reproducing the mockup: farmer with deliveries 500 kg @ 2.500 and 255 kg @ 2.400, paid 1000 → value 1862000, owedByMe 862000. Buyer truck with factory weight 10 000 kg in two lines (6000 @ 3.500, 4000 @ 1.500) paid 20 000 → sale 27 000 000, owesMe 7 000 000. Truck without price → appears in `awaitingFactoryWeightIds`, not in saleMillimes. Delivery without price → in `unpricedDeliveryIds`, excluded from value. Profit with one expense 500 → sale − purchase − 500. Range filter: an expense dated outside range excluded from `expensesMillimes`. Overdue: farmer took boxes 11 days ago with threshold 10 → listed; 9 days → not.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS.
- [ ] **Step 5:** Commit `feat: accounts, stock, summary and overdue alerts`.

### Task 4: Firestore repositories with versioned edits

**Files:**
- Create: `app/lib/data/firestore_paths.dart`, `app/lib/data/repositories.dart`
- Test: `app/test/data/repositories_test.dart` (uses `fake_cloud_firestore`)

**Interfaces:**
- Consumes: Task 1 models.
- Produces `class AgencyRepository(FirebaseFirestore db, String uid)`:
  - `Stream<List<Farmer>> farmers()`, `Stream<List<Buyer>> buyers()`, `Stream<List<Movement>> movements()`, `Stream<Map<String, DeliveryPrice>> deliveryPrices()`, `Stream<Map<String, ShipmentPrice>> shipmentPrices()`, `Stream<List<Payment>> payments()`, `Stream<List<Expense>> expenses()`, `Stream<Settings> settings()`.
  - `Future<String> addFarmer({required int number, required String name, String? phone})` — one batch writing `farmers/{id}` and `farmerNumbers/{number}`; throws `DuplicateFarmerNumber` if `farmerNumbers/{number}` exists in cache/server.
  - `Future<void> changeFarmerNumber(String farmerId, int newNumber)`.
  - `Future<String> addMovement(Movement m, {DeliveryPrice? price})` — batch: movement (+ price doc with same id when given) + history `v1`.
  - `Future<void> updateMovement(Movement m)` and `Future<void> setPrice(String movementId, Object price)` — batch: doc with `version + 1` + history doc id `${collection}_${id}_${version+1}`.
  - `Future<void> cancel(String collection, String id, int currentVersion)` — same as update with `status: 'cancelled'`.
  - `addPayment`, `addExpense`, `addBuyer`, `updateBuyer`, `updateFarmer`, settings mutators — all versioned the same way.
  - No method deletes anything.
  - Writes are not awaited for server ack (offline); each returns after the local batch commit.

- [ ] **Step 1: Write failing tests:** add farmer 17 then add another 17 → `DuplicateFarmerNumber`; `addMovement` writes movement + `history/movements_<id>_1`; `updateMovement` produces version 2 and `history/movements_<id>_2` while v1 history remains; `cancel` sets status and keeps doc; delivery with price writes `movementPrices/<sameId>`.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS.
- [ ] **Step 5:** Commit `feat: firestore repository with versioned history`.

### Task 5: Security rules

**Files:**
- Create: `firebase/firestore.rules`, `firebase/firebase.json`, `firebase/firestore.indexes.json`, `firebase/rules-test/package.json`, `firebase/rules-test/rules.test.js`

**Interfaces:**
- Consumes: data model table above; history id format from Task 4.
- Produces: deployable rules.

Rule set (helpers `isOwner()` = `get(/settings/app).data.ownerUid == request.auth.uid`; `isWorker()` = active `users/{uid}` with role worker):
- `settings/app`: create once if not exists with `ownerUid == request.auth.uid` (owner bootstrap); update owner only; read signed-in.
- `users/{uid}`: the owner first adds `pendingWorkers[username] = true` to `settings/app`; the new worker's own auth (secondary app) may then create `users/{its uid}` with `role == 'worker'` only if that flag is set; owner removes the flag after. Update/deactivate: owner. Read: self or owner.
- `farmers`, `buyers`, `seasons`: read all signed-in; create owner or worker; update owner; never delete.
- `farmerNumbers/{n}`: create if not exists; never update or delete (owner may create a new number doc when renumbering).
- `movements`: read all signed-in; create with `version == 1`, `createdBy == uid`, `existsAfter(history v1)`; update by owner, or by worker when `resource.data.createdBy == uid` and created same day (`request.time.date() == resource.data.createdAt.date()` via timestamp math), and in all cases `request.resource.data.version == resource.data.version + 1` and `existsAfter(history/<id>_<newVersion>)`; delete false. Workers may not write `status` changes on others' docs.
- `movementPrices`, `payments`, `expenses`, `history` (read): owner only. `history` create: anyone signed-in only alongside the matching doc write (`getAfter(path).data.version == version`); update/delete false.
- `photos` and `photoData`: create signed-in with `createdBy == uid`; `photoData` size check `request.resource.data.jpeg.size() < 900 * 1024`; read owner or `resource.data.createdBy == uid`; update owner (cancel only, `photos`); delete false.

- [ ] **Step 1:** `cd firebase/rules-test && npm i -D @firebase/rules-unit-testing firebase-tools jest`.
- [ ] **Step 2: Write failing tests** (`rules.test.js`): worker cannot `get` or list `movementPrices`, `payments`, `expenses`, `history`; worker can create movement v1 with history; worker cannot update another worker's movement; worker cannot update own movement from yesterday; stale update (version not +1) rejected; update without history rejected; delete always rejected; second create of `farmerNumbers/17` rejected; worker reads own photo, not another's; photo > 900 KB rejected; second `settings/app` create rejected.
- [ ] **Step 3:** Run `npx firebase emulators:exec --only firestore "npx jest"` → FAIL.
- [ ] **Step 4:** Write `firestore.rules`.
- [ ] **Step 5:** Run → PASS.
- [ ] **Step 6:** Commit `feat: firestore security rules with tests`.

### Task 6: Auth, roles, owner setup, worker accounts

**Files:**
- Create: `app/lib/data/auth_service.dart`, `app/lib/data/providers.dart`, `app/lib/ui/auth/login_screen.dart`, `app/lib/ui/auth/owner_setup_screen.dart`, `app/lib/ui/settings/settings_screen.dart` (workers section only here)
- Modify: `app/lib/app.dart` (router with auth redirect; worker routes exclude money screens)
- Test: `app/test/data/auth_service_test.dart`, `app/test/ui/role_routing_test.dart`

**Interfaces:**
- Consumes: Task 4 repository.
- Produces:
  - `class AuthService { Future<void> signIn(String username, String password); Future<void> signOut(); Future<void> setupOwner(String username, String password, String displayName); Future<void> createWorker(String username, String password, String displayName); Future<void> deactivateWorker(String uid); }` — `createWorker` uses `Firebase.initializeApp(name: 'secondary', options: Firebase.app().options)` so the owner stays signed in.
  - Providers: `currentUserProvider: StreamProvider<AppUser?>`, `isOwnerProvider: Provider<bool>`, `repoProvider`.
  - `String usernameToEmail(String u)` → `'${u.trim().toLowerCase()}@agency.local'`.
- [ ] **Step 1: Write failing tests:** login screen shows `Image.asset('assets/images/founder.jpg')` and `find.text('تصميم أحمد عذري')`; `usernameToEmail('Ali ') == 'ali@agency.local'`; worker role → navigating to `/money/payments` redirects to `/`; home for worker shows no `S.moneySection` widget; owner sees it.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement (first launch with no `settings/app` → owner setup screen; requires internet, show `S.needInternetFirstTime`). **Step 4:** Same command → PASS.
- [ ] **Step 5:** Commit `feat: auth, owner setup and worker accounts`.

### Task 7: Farmers and buyers files

**Files:**
- Create: `app/lib/ui/farmers/*`, `app/lib/ui/buyers/*`, `app/lib/ui/widgets/call_button.dart`, `stat_card.dart`, `money_text.dart`
- Test: `app/test/ui/farmers_test.dart`, `app/test/ui/buyers_test.dart`

**Interfaces:**
- Consumes: Tasks 2–4, 6.
- Produces routes `/farmers`, `/farmers/:id`, `/farmers/new`, `/buyers`, `/buyers/:id`, `/buyers/new`.

Farmer form: number field prefilled with `max(number)+1`, editable; name; phone. Farmer file (mockup screen 3): header `نومرو N — name` + call button (`url_launcher` `tel:`); boxes card (هزّ / باقي عندو); مخاطر list (owner: price + value per line); account card (الجملة / خلّصتو / يسالني) owner-only; photo strip (Task 12 slot). List: search matches number exactly or name substring; farmers whose `farmerNumbers` doc failed to sync show badge `S.duplicateNumber`.
Buyer file: type, name, phone, address, call button; trucks list; account (owner): وزن المعمل total, قيمة البيع, خلّص, يسالني→ for buyers label `S.owesMe` = 'نسالو'.

- [ ] **Step 1: Write failing widget tests:** search "17" finds only farmer 17; worker farmer file hides `1.250 د` and shows `500 كغ`; new-farmer form suggests next number; entering an existing number shows `S.numberTaken`; call button launches `tel:98123456`.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: farmer and buyer files`.

### Task 8: Box movements and مخطر entry

**Files:**
- Create: `app/lib/ui/widgets/number_field.dart`, `app/lib/ui/movements/delivery_form_screen.dart`, `box_movement_form_screen.dart`, `movement_history_screen.dart`
- Test: `app/test/ui/delivery_form_test.dart`, `app/test/ui/box_movement_form_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 4, 6.
- Produces: `NumberField` (uses `parseNumber`, numeric keyboard, large bold text); routes `/delivery/new`, `/boxes/new?kind=`, `/movements/:id/history`.

Delivery form (mockup screen 2): farmer picker (`17 — name`), box owner (factory picker, default = last used), box count, tare kg (default = last used tare), gross kg, variety, live صافي card `520 − (10 × 2)`; owner-only price field prefilled from farmer's last price. Save disabled with message `S.negativeNet` when net < 0. Box movement form handles `factoryBoxesIn`, `factoryBoxesReturn`, `farmerBoxesOut`, `farmerEmptyReturn`, `boxesLost` (with note required for lost). Every movement row offers "تصليح" and "إلغاء" when permitted (owner always; worker own + same day) and "السجل" (owner) showing all versions.

- [ ] **Step 1: Write failing tests:** typing gross `٥٢٠`, boxes `10`, tare `2` shows `500 كغ`; gross `10` disables save and shows `S.negativeNet`; worker form has no price field; saving creates a `delivery` movement with `netGrams 500000`; lost-boxes without note is blocked; worker sees no edit button on a movement created yesterday.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: delivery and box movement entry`.

### Task 9: Trucks (two-step) and pending lists

**Files:**
- Create: `app/lib/ui/movements/truck_form_screen.dart`, `truck_completion_screen.dart`, `pending_lists_screen.dart`
- Test: `app/test/ui/truck_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4.
- Produces routes `/truck/new`, `/truck/:id/complete`, `/pending`.

Step 1 form (worker or owner): buyer (factory or person), plate, driver name + phone (optional, call button later), box count (0 allowed for person), tare, gross, computed صافي, optional per-variety agency net lines (or single "الكل"). Step 2 (owner): وزن المعمل total, sale lines (variety, factory kg, price/kg) or single price; shows difference `وزن المعمل − صافي الوكالة`. Pending screen (owner): "مخاطر تستنّى السوم" and "كاميونات تستنّى وزن المعمل", each tap opens the completion form.

- [ ] **Step 1: Write failing tests:** saved truck without price appears in pending list; completing with 6000 kg @ 3.500 + 4000 kg @ 1.500 removes it and buyer account shows 27000.000 د; difference shown `‎-150 كغ` when agency net 10150 kg; worker cannot open `/truck/:id/complete`.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: two-step trucks and pending lists`.

### Task 10: Payments and expenses

**Files:**
- Create: `app/lib/ui/money/payment_form_screen.dart`, `expense_form_screen.dart`, `expenses_screen.dart`
- Test: `app/test/ui/money_test.dart`

**Interfaces:**
- Consumes: Tasks 3, 4, 6. Produces routes `/money/payments/new?party=`, `/money/expenses`, `/money/expenses/new`.

Payment: direction from context (from buyer file → `fromBuyer`; farmer file → `toFarmer`), amount, date (default today), note. Expense: category (settings list + "زيد نوع"), amount, date, note, optional truck link (dropdown of recent trucks). Owner only.

- [ ] **Step 1: Write failing tests:** paying a farmer 862 brings يسالني to 0.000 د; expense linked to truck appears in truck screen as "بعد اليد العاملة"; adding a new category persists to settings.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: payments and expenses`.

### Task 11: Home dashboard and summary

**Files:**
- Create: `app/lib/ui/home/home_screen.dart`
- Test: `app/test/ui/home_test.dart`

Owner home (mockup screen 1): period chips (اليوم / الجمعة / الشهر / الموسم); boxes card (فارغين في الوكالة, عند الفلاحة, دين عليّ للمعامل, معبيين في الوكالة, per-factory breakdown on tap); dates card (دخل / خرج / باقي, per variety); money card (وصلني, نسال المعامل, عطيت, الفلاحة يسالوني, المصاريف, الربح التقريبي); alerts card (overdue farmers, pending counts); quick buttons (+ مخطر جديد, + كاميون, + مصروف, + خلاص); bottom nav (الرئيسية, الفلاحة, المشترين, الصناديق). Worker home: boxes + dates cards and the + مخطر / + كاميون / + صناديق buttons only.

- [ ] **Step 1: Write failing tests:** with Task 3 scenario data owner sees `نسال المعامل` and `الفلاحة يسالوني` with correct values; switching to اليوم excludes yesterday's expense; worker sees no `الربح التقريبي`; overdue alert text lists the farmer count.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: home dashboard`.

### Task 12: Voucher photos

**Files:**
- Create: `app/lib/ui/photos/photo_capture.dart`, `photo_strip.dart`, `photo_viewer_screen.dart`; modify farmer, buyer and truck screens to include `PhotoStrip`.
- Test: `app/test/ui/photos_test.dart`

**Interfaces:**
- Produces: `Future<Uint8List> compressForUpload(Uint8List raw)` (1280 px, q70, lower quality by 10 until < 900 KB, min 30, else throw `PhotoTooLarge`); `Future<Uint8List> makeThumb(Uint8List raw)` (240 px, q60); `PhotoStrip(partyType, partyId, {movementId})` reads `photos` (thumbnails only); `PhotoViewerScreen` loads `photoData/{id}` on open.
- [ ] **Step 1: Write failing tests:** a 4000×3000 test image compresses to < 900 KB and longest side 1280; strip shows thumbnails newest first; worker strip shows only own photos; cancelled photo shows greyed "ملغاة".
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement (camera via `image_picker` `ImageSource.camera`; note + date dialog). **Step 4:** Same command → PASS. **Step 5:** Commit `feat: voucher photos`.

### Task 13: WhatsApp receipt and Excel export

**Files:**
- Create: `app/lib/export/receipt_pdf.dart`, `app/lib/export/excel_export.dart`
- Test: `app/test/export/receipt_test.dart`, `app/test/export/excel_test.dart`

**Interfaces:**
- Produces: `Future<Uint8List> buildDeliveryReceipt({required Farmer f, required Movement m, DeliveryPrice? price, required bool includeMoney})` (A6, RTL, Cairo font, agency title, `نومرو`, date, boxes, قائم, وزن الصندوق, صافي, variety; price/value only if `includeMoney`); share via `Printing.sharePdf` / `share_plus` (WhatsApp appears in share sheet). `Future<Uint8List> exportFarmerAccount(...)`, `exportBuyerAccount(...)`, `exportSeason(...)` → xlsx with RTL sheets.
- [ ] **Step 1: Write failing tests:** receipt text (extract via `pdf` document's widget tree test helper or by checking `includeMoney:false` omits the price string from the generated content stream) — assert `'2.500'` absent when `includeMoney:false`, present when true; Excel season export has sheets `الفلاحة`, `المشترين`, `المصاريف` with header rows.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement; worker share button passes `includeMoney: false`. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: receipts and excel export`.

### Task 14: Seasons and settings

**Files:**
- Modify: `app/lib/ui/settings/settings_screen.dart`
- Test: `app/test/ui/settings_test.dart`

Owner settings: start new season (name, start date → sets `activeSeasonId`; all new docs carry it); varieties and expense categories lists (add only, hide via `active:false`); overdue days. Season period chip uses `[season.startDate, nextSeason.startDate)`. Old-season movements remain editable; balances recompute automatically.

- [ ] **Step 1: Write failing tests:** settings shows a `حول التطبيق` section with the founder photo and `تصميم أحمد عذري`; starting "موسم 2027" makes new movements carry its id; a farmer who was owed 862 in 2026 still shows يسالني 862.000 د after the new season; season chip summary excludes 2026 deliveries.
- [ ] **Step 2:** `cd app && flutter test <task test files>` → FAIL. **Step 3:** Implement. **Step 4:** Same command → PASS. **Step 5:** Commit `feat: seasons and settings`.

### Task 15: Release APK and Arabic setup guide

**Files:**
- Create: `docs/SETUP-ar.md`; modify `app/android/app/build.gradle` (release signing with a generated keystore kept out of git, app name `وكالة التمور`, launcher icon palm on green).

- [ ] **Step 1:** Write `docs/SETUP-ar.md`: create a free Firebase project with the owner's Google account (no card), enable Email/Password auth and Firestore, run `flutterfire configure` (or download `google-services.json`), deploy rules with `firebase deploy --only firestore:rules`, install APK on phones, first launch = owner setup.
- [ ] **Step 2:** Run `cd app && flutter test && flutter analyze` → all pass, no issues; `cd firebase/rules-test && npx firebase emulators:exec --only firestore "npx jest"` → pass.
- [ ] **Step 3:** `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk` exists.
- [ ] **Step 4:** Commit `chore: release build and setup guide`.

**Prerequisite outside this repo (owner action):** a Firebase project created with the owner's Google account. Until it exists, Tasks 0–14 run fully against `fake_cloud_firestore` and the emulator; only real-device use waits for it.
