/// Arabic UI strings. All user-facing text lives here.
class S {
  S._();

  static const appTitle = 'وكالة التمور';

  // Auth
  static const login = 'دخول';
  static const username = 'اسم المستعمل';
  static const password = 'كلمة السر';
  static const signOut = 'خروج';
  static const wrongCredentials = 'اسم المستعمل أو كلمة السر غالطين';
  static const accountDisabled = 'هذا الحساب موقوف';
  static const queuedUntilOnline =
      'ما فماش أنترنات، التغيير باش يتطبّق كي يرجع';
  static const needInternet = 'يلزم الأنترنات باش تكمّل';
  static const needInternetFirstTime =
      'أول مرة يلزم الأنترنات باش تتفعّل الخدمة';
  static const firstTimeSetup = 'أول مرة؟ جهّز حساب المالك';
  static const founderCredit = 'تصميم أحمد عذري';
  static const fieldRequired = 'هذا الحقل ضروري';
  static const badUsername = 'اسم المستعمل: حروف لاتينية صغيرة وأرقام فقط';
  static const weakPassword = 'كلمة السر قصيرة (6 حروف على الأقل)';
  static const usernameTaken = 'اسم المستعمل مأخوذ';
  static const notSignedIn = 'لازم تدخل أول';
  static const genericAuthError = 'صارت مشكلة، عاود مرة أخرى';

  // Owner setup
  static const ownerSetupTitle = 'تجهيز حساب المالك';
  static const displayName = 'الاسم';
  static const createOwner = 'ابدأ';
  static String seasonName(int year) => 'موسم $year';

  // Home / roles (placeholders until the real screens land)
  static const roleOwner = 'المالك';
  static const roleWorker = 'عامل';
  static const moneySection = 'الفلوس';
  static const paymentsTitle = 'الدفوعات';
  static const settingsTitle = 'الإعدادات';

  // Workers
  static const workersSection = 'العملة';
  static const addWorker = 'زيد عامل';
  static const deactivateWorker = 'أوقف الحساب';
  static const deactivateWorkerConfirm = 'تأكيد توقيف هذا العامل؟';
  static const workerInactive = 'موقوف';
  static const noWorkers = 'ما فما حتى عامل';
  static const save = 'سجّل';
  static const cancel = 'إلغاء';

  static const permissionDenied = 'ما عندكش الصلاحية';

  // Write errors surfaced by the app-level listener
  static String writeFailed(String reason) => 'ما تسجّلش: $reason';
}
