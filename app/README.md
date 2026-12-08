# date_agency — وكالة التمر

تطبيق أندرويد لوكالة تمر: الفلاحة والمشترين، المخاطر والكاميونات، الصناديق
متاع كل معمل، الخلاص والمصاريف، الوصولات (PDF) وخروج الحسابات (Excel).
يخدم بلاش إنترنت ويبعث المعلومات كي ترجع الشبكة.

Android app for a date-collection agency: farmers and buyers, deliveries and
trucks, per-factory box balances, payments and expenses, PDF receipts and Excel
exports. Offline-first on Firebase Firestore (Spark plan, no Cloud Functions;
access rules in `../firebase/firestore.rules`).

- Setup guide (Arabic): `../docs/SETUP-ar.md`
- Design spec: `../docs/superpowers/specs/2026-12-07-date-agency-app-design.md`
- Tests: `flutter test` here, rules tests in `../firebase/rules-test` (`npm test`).
