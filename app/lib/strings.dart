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
  static const alreadySetUp =
      'التطبيق عندو مالك من قبل. اطلب من المالك يعمللك حساب من الإعدادات، '
      'وادخل بيه من صفحة الدخول';
  static const tooManyAttempts = 'برشا محاولات، استنى شوية وعاود';
  static const passwordSignInDisabled =
      'الدخول بكلمة السر موش مفعّل في Firebase '
      '(Authentication ← Sign-in method ← Email/Password)';
  static const rulesRejected =
      'Firebase رفض العملية: ثبّت إلي قواعد الأمان (Rules) منشورة كاملة';

  // Owner setup
  static const ownerSetupTitle = 'تجهيز حساب المالك';
  static const displayName = 'الاسم';
  static const createOwner = 'ابدأ';
  static String seasonName(int year) => 'موسم $year';

  // Home
  static const moneySection = 'الفلوس';
  static const paymentsTitle = 'الدفوعات';
  static const settingsTitle = 'الإعدادات';

  // Settings
  static const aboutSection = 'حول التطبيق';
  static const seasonSection = 'المواسم';
  static const currentSeason = 'الموسم الحالي';
  static const startNewSeason = 'ابدا موسم جديد';
  static const seasonNameLabel = 'اسم الموسم';
  static const seasonStartLabel = 'تاريخ البداية';
  static String seasonStartTooEarly(String date) =>
      'تاريخ البداية لازم يكون بعد بداية الموسم الحالي ($date)';
  static String startSeasonConfirm(String name, String date) =>
      'الموسم الجديد يبدا من $date ($name). الصناديق والديون تكمّل كيما هي، '
      'والحساب الجديد يتسجّل في الموسم الجديد. تأكّد؟';
  static const agencyNameLabel = 'اسم الوكالة';
  static const overdueDaysLabel = 'أيام تأخّر الصناديق';
  static const overdueDaysInvalid = 'عدد صحيح من 1 وفوق';
  static const varietiesSection = 'أصناف التمر';
  static const expenseCategoriesSection = 'أنواع المصاريف';
  static const addItem = 'زيد';
  static const newItemLabel = 'جديد';
  static const hideItem = 'خبّي';
  static const showItem = 'رجّع';
  static const hiddenItem = 'مخبّي';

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

  // Farmers and buyers
  static const farmersTitle = 'الفلاحة';
  static const buyersTitle = 'المشترين';
  static const addFarmer = 'زيد فلاح';
  static const addBuyer = 'زيد مشتري';
  static const searchFarmers = 'قلّب بالنومرو ولا الاسم';
  static const homeSearchHint = 'قلّب: نومرو فلاح، اسم ولا تليفون';
  static const searchNothing = 'ما لقيت حتى شي';
  static const noFarmers = 'ما فما حتى فلاح';
  static const noBuyers = 'ما فما حتى مشتري';
  static const farmerNumber = 'نومرو';
  static String farmerHeader(int number, String name) => '$number — $name';
  static const name = 'الاسم';
  static const phone = 'التليفون';
  static const address = 'العنوان';
  static const numberTaken = 'النومرو هذا مأخوذ';
  static const duplicateNumber = 'نومرو مكرّر';
  static const numberInvalid = 'نومرو غالط';
  static const call = 'اتصل';
  static const edit = 'بدّل';
  static const editFarmer = 'بدّل الفلاح';
  static const editBuyer = 'بدّل المشتري';
  static const boxesTitle = 'الصناديق';
  static const boxesTaken = 'هزّ';
  static const boxesHeld = 'باقي عندو';
  static const deliveriesTitle = 'المخاطر';
  static const noDeliveries = 'ما فما حتى مخطر';
  static String deliveryN(int n) => 'المخطر $n';
  static String netLabel(String kg) => 'صافي $kg';
  static String pricePerKg(String money) => 'السوم $money';
  static const noPriceYet = 'ما تحطّش السوم';
  static const accountTitle = 'الحساب';
  static const accountTotal = 'الجملة';
  static const accountPaid = 'خلّصتو';
  static const iOweHim = 'يسالني';
  static const buyerType = 'النوع';
  static const buyerFactory = 'معمل';
  static const buyerPerson = 'شخص';
  static const trucksTitle = 'الشاحنات';
  static const buyerGradesTitle = 'الأصناف اللي يشريها';
  static const buyerGradesEmpty = 'ما تحدّدش حتى صنف.';
  static const buyerGradesEmptyOwner =
      'ما حدّدتش الأصناف اللي يشريها. اضغط «بدّل الأصناف والأسوام».';
  static const agreedPrice = 'السوم المتفق';
  static const lastPrice = 'آخر سوم باع';
  static const agreedPriceField = 'السوم (د/كغ)';
  static const pricePerKgNote = 'الأسوام بالدينار للكيلو.';
  static const editBuyerGrades = 'بدّل الأصناف والأسوام';

  static String needWants(String kg) => 'حاجتو $kg';
  static String needSent(String kg) => 'بعثتلو $kg';
  static String needLeft(String kg) => 'باقي $kg';
  static const needDone = 'كمّل ✓';
  static const needField = 'الكمية (كغ)';
  static const buyerGradesNote =
      'الكمية اللي حاجتو بيها تبان للخدّامة زادة، الأسوام لا.';

  // Buyer boxes card.
  static const buyerBoxesTitle = 'الصناديق متاعو';
  static const boxSpecEmpty = 'ما تكتبتش مواصفات الصناديق.';
  static const boxColorLabel = 'لون الصندوق';
  static const boxNoteLabel = 'المواصفات (النوع، العلامة المكتوبة عليه…)';
  static const editBoxSpec = 'بدّل مواصفات الصناديق';
  static const boxesBroughtIn = 'جاب في الكل';
  static const boxesReturnedToFactory = 'رجّعتلو فارغين';
  static const boxesShippedFull = 'خرجو معبّيين في الشاحنات';
  static const boxesLostTotal = 'ضايعين عند الفلاحة';
  static const boxesStillOwed = 'باقي عليّ نرجّعلو';
  static const boxPhotosTitle = 'صور الصناديق';
  static const noColor = 'بلا لون';
  static const noTrucks = 'ما فما حتى شاحنة';
  static String boxesCount(int n) => '$n صندوق';
  static const factoryWeight = 'وزن المعمل';
  static const saleValue = 'قيمة البيع';
  static const buyerPaid = 'خلّص';
  static const owesMe = 'نسالو';
  static const awaitingFactoryWeight = 'ما جاش وزن المعمل';

  // Movements: delivery (مخطر) and box entry
  static const newDelivery = 'مخطر جديد';
  static const editDelivery = 'تصليح المخطر';
  static const recordDelivery = 'سجّل مخطر';
  static const farmerField = 'الفلاح';
  static String farmerPick(int number, String name) => '$number — $name';
  static const boxOwner = 'صاحب الصناديق (المعمل)';
  static const boxCountField = 'عدد الصناديق';
  static String weighingN(int n) => 'الوزنة $n';
  static const addWeighing = 'زيد وزنة';
  static const waitingBuyer = 'في انتظار مشتري';
  static const farmerOwnBoxes = 'صناديق الفلاح (متاعو)';
  static const giveBackFarmerBoxes = 'صناديقو (نرجّعولو)';
  static const farmerBoxesOwedTitle = 'صناديقو عندنا';
  static const farmerBoxesOwedNote = 'جاب فيهم تمر، لازم نرجّعوهملو';
  static const weighingsNote =
      'كي الميزان ما يهزّش السلعة الكل مرة وحدة، زيد وزنة لكل دفعة.';
  static String weighingLine(String gross, String net) =>
      'قائم $gross · صافي $net';
  static String weighingTotals(int boxes, String gross) =>
      'المجموع: $boxes صندوق · قائم $gross';
  static String varietyPriceField(String v) => 'سوم $v (د/كغ)';
  static const gradeOnEveryWeighing = 'اختار الصنف في كل وزنة.';
  static const truckLoadTitle = 'شنوّة في الشاحنة';
  static const personBoxesHint =
      'الصناديق متاع الشاري: تنفع للصافي برك، وما تتحسبش في الصناديق';
  static const tareKg = 'وزن الصندوق (كغ)';
  static const grossKg = 'القائم (كغ)';
  static const varietyField = 'الصنف';
  static const buyPriceField = 'السوم (د/كغ)';
  static const netShort = 'صافي';
  static const negativeNet = 'القائم أقل من وزن الصناديق';
  static const noteField = 'ملاحظة';
  static const noteRequired = 'اكتب ملاحظة (ضرورية للصناديق الضايعة)';
  static const numberBad = 'رقم غالط';
  static const pickSearch = 'قلّب';
  static const kindFactoryBoxesIn = 'صناديق دخلت من المعمل';
  static const kindFactoryBoxesReturn = 'صناديق رجّعناها للمعمل';
  static const kindFarmerBoxesOut = 'صناديق للفلاح';
  static const kindFarmerEmptyReturn = 'صناديق فارغة رجعت من الفلاح';
  static const kindBoxesLost = 'صناديق ضايعة';
  static const kindDelivery = 'مخطر';
  static const kindShipment = 'شاحنة';
  static const boxMovementsTitle = 'حركة الصناديق';
  static const noBoxMovements = 'ما فما حتى حركة';
  static const fix = 'تصليح';
  static const historyAction = 'السجل';
  static const historyTitle = 'سجل التغييرات';
  static const noHistory = 'ما فما حتى تغيير';
  static String versionN(int n) => 'النسخة $n';
  static const cancelledTag = 'ملغي';
  static const confirmCancelMovement = 'تأكيد إلغاء هذه الحركة؟';
  static const yes = 'نعم';
  static const no = 'لا';
  static const movementNotAllowed = 'ما تنجمش تبدّل هذه الحركة';

  // Trucks (two-step) and pending lists
  static const newTruck = 'شاحنة جديدة';
  static const editTruck = 'تصليح الشاحنة';
  static const completeTruck = 'وزن المعمل والسوم';
  static const buyerField = 'الشاري';
  static const plateField = 'نومرو الشاحنة';
  static const driverNameField = 'اسم السائق';
  static const driverPhoneField = 'تلفون السائق';
  static const varietyLinesTitle = 'الصافي حسب الصنف (اختياري)';
  static const unlinedTrucks = 'شاحنات بلا تفصيل الأصناف';
  static const addVarietyLine = 'زيد صنف';
  static const linesMustEqualNet = 'مجموع الأصناف لازم يساوي الصافي';
  // Whose boxes a farmer holds (delivery form) / full boxes per factory
  // (truck form).
  static const boxOwnerCol = 'مولى الصناديق';
  static const owedCol = 'عليّ';
  static const heldByOwnerTitle = 'الصناديق اللي عندو متاع شكون:';
  static const farmerHoldsNone = 'الفلاح ما عندوش صناديق مسجّلة.';
  static const farmerHolds = 'عندو:';
  static String heldOf(int n, String owner) => '$n صندوق متاع $owner';
  static String notHisBoxes(String owner) =>
      'ردّ بالك: الفلاح ما عندوش صناديق متاع $owner';
  static String moreThanHeld(int n, String owner) =>
      'ردّ بالك: الفلاح عندو كان $n صندوق متاع $owner';
  static String fullOfFactory(int n) =>
      'في الوكالة $n صندوق معبّي متاع هالمعمل';
  static const otherFullBoxes =
      'الصناديق المعبّية الأخرى متاع معامل أخرى، ما تبعثهمش في هالشاحنة:';
  static String boxesExceedWarning(int count, int full) =>
      'الصناديق ($count) أكثر من الممتلئة في الوكالة ($full)';
  static const kgUnit = 'كغ';
  static const agencyNet = 'صافي الوكالة';
  static const factoryKgField = 'وزن المعمل (كغ)';
  static const factoryTotal = 'وزن المعمل (الجملة)';
  static const weightDifference = 'الفرق (وزن المعمل − صافي الوكالة)';
  static const pendingTitle = 'تستنّى';
  static const pendingDeliveries = 'مخاطر تستنّى السوم';
  static const pendingTrucks = 'شاحنات تستنّى وزن المعمل';
  static const waitingBuyerDeliveries = 'مخاطر في انتظار مشتري';
  static String waitingBuyerAlert(int n) => '$n مخاطر في انتظار مشتري';
  static const nothingPending = 'ما فما حتى حاجة تستنّى';

  // Payments and expenses (owner only)
  static const payFarmer = 'خلّصت الفلاح';
  static const factoryPaidMe = 'المعمل خلّصني';
  static const editPayment = 'تصليح الدفعة';
  static const amountField = 'المبلغ (د)';
  static const dateField = 'التاريخ';
  static const amountMustBePositive = 'المبلغ لازم أكثر من صفر';
  static const confirmCancelMoney = 'تأكيد إلغاء هذا المبلغ؟';
  static const expensesTitle = 'المصاريف';
  static const newExpense = 'مصروف جديد';
  static const editExpense = 'تصليح المصروف';
  static const expenseCategory = 'نوع المصروف';
  static const addCategory = 'زيد نوع';
  static const newCategoryField = 'النوع الجديد';
  static const truckLinkField = 'شاحنة (اختياري)';
  static const noTruckLink = 'بدون شاحنة';
  static const noExpenses = 'ما فما حتى مصروف';
  static const expensesTotal = 'جملة المصاريف';
  static const afterLabour = 'بعد اليد العاملة';

  // Home dashboard
  static const periodToday = 'اليوم';
  static const periodWeek = 'الجمعة';
  static const periodMonth = 'الشهر';
  static const periodSeason = 'الموسم';
  static const emptyInAgency = 'فارغين في الوكالة';
  static const withFarmers = 'عند الفلاحة';
  static const owedToFactories = 'دين عليّ للمعامل';
  static const fullInAgency = 'معبيين في الوكالة';
  static const datesIn = 'دخل';
  static const datesOut = 'خرج';
  static const datesLeftCol = 'باقي';
  static const datesHeroTitle = 'التمر في الوكالة';
  static const attendanceTitle = 'البوانتاج';
  static const homeAttendance = 'البوانتاج';
  static const homeStaff = 'الخدّامة والسالير';
  static const staffTitle = 'الخدّامة والسالير';
  static const noStaff = 'ما فما حتى خدّام. زيدهم من «الخدّامة والسالير».';
  static const checkIn = 'دخل';
  static const checkOut = 'خرج';
  static const stillWorking = 'مازال يخدم';
  static const addStaff = 'زيد خدّام';
  static const editStaff = 'بدّل الخدّام';
  static const dayRate = 'سوم النهار (د)';
  static String dayRateText(String money) => 'سوم النهار: $money';
  static const noDayRate = 'سوم النهار موش محطوط';
  static const daysWorked = 'أيام';
  static const hoursWorked = 'ساعات';
  static const grossPay = 'السالير';
  static const advancesTaken = 'التسبقات';
  static const netPay = 'باقي يتخلص';
  static const addAdvance = 'تسبقة';
  static const unpaidTitle = 'مازال ما تخلّصش';
  static String unpaidSince(String day) => 'مازال ما تخلّصش (من $day)';
  static const payStaff = 'خلّصت';
  static const payOpenShift = 'فما بوانتاج مازال مفتوح: سكّرو قبل ما تخلّص';
  static const payAdvancesCover = 'التسبقات تغطّي السالير، ما فما شي يتخلّص';
  static const payNothing = 'ما فما شي يتخلّص';
  static String payConfirm(String name, String money) => 'تخلّص $name $money؟';
  static const payConfirmNote =
      'يتسجّل مصروف «سالير الخدّامة القارين»، والخدّام يولّي خالص لين توّا.';
  static String payNote(String name, String period) =>
      'سالير — $name ($period)';
  static String lastPaid(String day) => 'آخر خلاص: $day';
  static const amountDinars = 'المبلغ (د)';
  static const shiftEdit = 'تصليح الوقت';
  static const shiftIn = 'وقت الدخول';
  static const shiftOut = 'وقت الخروج';
  static const lastMonth = 'الشهر اللي فات';
  static const chiefRole = 'شاف';
  static const dayHoursLabel = 'ساعات النهار الكامل';
  static const dayHoursInvalid = 'بين 1 و 24';
  static const ownBoxesLabel = 'عدد صناديق الوكالة (متاعي)';
  static const agencyBoxes = 'صناديق الوكالة';
  static const boxesTakenTitle = 'الصناديق اللي هزهم';
  static const boxesTakenNote =
      'إختياري. كل سطر يتسجّل «صناديق للفلاح» بتاريخ اليوم.';
  static const addOwnerLine = 'زيد معمل آخر';
  static const lineCount = 'العدد';
  static const buyerBoxesFormNote =
      'إختياري. العدد يتسجّل «صناديق دخلت من المعمل» بتاريخ اليوم.';
  static const addBoxPhoto = 'صوّر الصناديق';
  static const boxesBroughtField = 'قدّاش جاب من صندوق';
  static const boxCountInvalid = 'عدد صحيح من 1 وفوق';
  static const priceInvalid = 'سوم غالط';
  static const priceShort = 'السوم';
  static const saleBuyerField = 'المشتري (لشكون السلعة)';
  static const buyerFarmersTitle = 'الفلاحة اللي شاركوا في سلعتو';
  static const buyerFarmersNote =
      'حسب الأقدمية: اللي جاب الأول يتخلّص الأول.';
  static const buyerFarmersEmpty = 'حتى فلاح مازال.';
  static const farmerPaid = 'خالص';
  static const payWhichDeliveries = 'انهو مخاطر تخلّص؟';
  static const payDeliveriesNote =
      'علّم على المخاطر: المبلغ يتعمّر وحدو ويتحطّ عليهم بالترتيب اللي علّمت بيه.';
  static const noUnpaidDeliveries = 'حتى مخطر ما باقي فيه فلوس.';
  static const farmerUnpriced = 'مخطر بلا سوم';
  static String leftToPay(String money) => 'باقي $money';
  static String paidPart(String money) => 'خلّصتو $money';
  static const perKgUnit = 'د/كغ';
  static const farmerGradesTitle = 'الأصناف والسوم المتفق عليه';
  static const farmerGradesNote =
      'إختياري. السوم يتعمّر وحدو في التسليم كي تختار الصنف.';
  static const addGradeLine = 'زيد صنف آخر';
  static const agreedPriceShort = 'متفقين على';
  static const noAgreedPrice = 'السوم مازال';
  static const remove = 'نحّي';
  static const agencyBoxesTotal = 'المجموع';
  static const agencyBoxesIn = 'في الوكالة';
  static const agencyBoxesLost = 'ضايعين';
  static const ownBoxCountField = 'منهم صناديق الوكالة';
  static const ownBoxesTooMany = 'أكثر من عدد الصناديق';
  static const boughtAt = 'شريت';
  static const soldAt = 'بعت';
  static const priceCol = 'السوم (د/كغ)';
  static const qtyCol = 'الكمية';
  static const received = 'وصلني';
  static const factoriesOweMe = 'نسال المعامل';
  static const paidOut = 'عطيت';
  static const iOweFarmers = 'الفلاحة يسالوني';
  static const approxProfit = 'الربح التقريبي';
  static String unpricedDeliveries(int n) => '$n مخاطر بلا سوم';
  static String trucksWithoutSale(int n) => '$n شاحنات بلا سوم';
  static const alertsTitle = 'تنبيه';
  static String overdueFarmers(int count, int days) =>
      '$count فلاحة عندهم صناديق من أكثر من $days أيام';
  static String pendingDeliveriesAlert(int n) => '$n مخاطر تستنّى السوم';
  static String pendingTrucksAlert(int n) => '$n شاحنات تستنّى وزن المعمل';
  static const homeNewDelivery = '+ مخطر جديد';
  static const homeNewTruck = '+ شاحنة';
  static const homeNewExpense = '+ مصروف';
  static const homePayment = '+ خلاص';
  static const homeDeliveryShort = '+ مخطر';
  static const homeBoxes = '+ صناديق';
  static const navHome = 'الرئيسية';
  static const pickPaymentKind = 'شكون خلّص؟';
  static const pickBoxKind = 'شنوّة الحركة؟';
  static const noFactoryBoxes = 'ما فما حتى صناديق';

  // Voucher photos
  static const photosTitle = 'صور الفيشات';
  static const addPhoto = 'زيد صورة';
  static const takePhoto = 'صوّر بالكاميرا';
  static const pickFromGallery = 'اختار من الصور';
  static const photoNoteField = 'ملاحظة';
  static const noPhotos = 'ما فما حتى صورة';
  static const photoCancelledTag = 'ملغاة';
  static const confirmCancelPhoto = 'تأكيد إلغاء هذه الصورة؟';
  static const cancelPhoto = 'ألغي الصورة';
  static const photoTooLarge = 'الصورة كبيرة برشا، صوّر مرة أخرى';
  static const photoUnreadable = 'ما نجمتش نقرا الصورة';
  static const photoUnavailable = 'الصورة موش موجودة';

  // Receipt and Excel export
  static const shareReceipt = 'طبع / بعث البونو';
  static const receiptWithPrice = 'مع السوم';
  static const receiptWithoutPrice = 'بلا سوم';
  static const receiptPickTitle = 'شنوّة تبعث؟';
  static const receiptDelivery = 'مخطر';
  static const receiptBoxes = 'عدد الصناديق';
  static const receiptGross = 'قائم';
  static const receiptTare = 'وزن الصندوق';
  static const receiptNet = 'صافي';
  static const receiptVariety = 'الصنف';
  static const receiptPrice = 'السوم';
  static const receiptValue = 'القيمة';
  static const receiptStatus = 'الحالة';
  static const deliveryVoucher = 'بونو مخطر';
  static const weighingShort = 'الوزنة';
  static const receiptBoxesShort = 'صناديق';
  static const receiptKeepNote =
      'خلّي البونو هذا عندك وجيبو معاك كي تجي تخلص.';
  static const receiptTotal = 'المجموع';
  static String receiptVarietyPrice(String v) => 'سوم $v';
  static const receiptPricePerKg = 'سوم الكيلو';
  static const receiptMoney = 'الفلوس';
  static const receiptTotalMoney = 'مجموع الفلوس';
  static String receiptPriceOf(String v) => 'سوم الكيلو $v';
  static String receiptMoneyOf(String v) => 'فلوس $v';
  static const printNormal = 'طبع (طابعة عادية)';
  static const printThermal = 'طابعة تيكيات (بلوتوث)';
  static const shareAsPdf = 'بعث PDF';
  static const printHowTitle = 'كيفاش تطبع؟';
  static const thermalPaperTitle = 'عرض الورقة';
  static const paper58 = '58 ملم';
  static const paper80 = '80 ملم';
  static const pickPrinterTitle = 'اختار الطابعة';
  static const noPairedPrinters =
      'حتى طابعة بلوتوث مربوطة بالتليفون. اربطها من إعدادات البلوتوث وارجع.';
  static const bluetoothOff = 'شعّل البلوتوث وعاود.';
  static const bluetoothDenied = 'لازم تسمح بالبلوتوث باش تطبع.';
  static const printerConnectFailed = 'ما نجمناش نتصلو بالطابعة. ثبّت إنها شاعلة وقريبة.';
  static const printed = 'تبعث للطابعة';
  static const changePrinter = 'بدّل الطابعة';
  static const sheetPaperTitle = 'قيس الورقة';
  static const paperA5 = 'A5';
  static const paperA4 = 'A4';
  static const paperA5Twice = 'نسختين في A4';
  static const saveToDownload = 'حفظ PDF في Download';
  static String savedTo(String path) => 'تحفظ في $path';
  static const storageDenied = 'اسمح للتطبيق بالتخزين وعاود.';
  static const signAgency = 'إمضاء صاحب الوكالة';
  static const signFarmer = 'إمضاء الفلاح';
  static const signFactory = 'إمضاء المعمل';
  static const signClient = 'إمضاء الحريف';
  static const signDriver = 'إمضاء السائق';
  static String deliveryNumberN(int n) => 'المخطر عدد $n';
  static const truckInvoice = 'فاتورة شاحنة';
  static const boxVoucher = 'بونو صناديق';
  static const giveBackFarmerBoxesTitle = 'صناديق الفلاح رجعتلو';
  static const sellerField = 'البائع';
  static const invoiceBuyerField = 'المشتري';
  static const truckWeight = 'الميزان';
  static const truckTotalWeight = 'الميزان الجملي';
  static const truckLineTotal = 'الجملة';
  static const truckTotalMoney = 'مجموع الفاتورة';
  static const truckSignerTitle = 'شكون يمضي مع صاحب الوكالة؟';
  static const noGrade = 'بلا صنف';
  static const exportExcel = 'تصدير Excel';
  static const fullExport = 'تصدير كامل';
  static const exportFormat = 'نوع الملف';
  static const exportPdfReport = 'تقرير PDF';
  static const exportPeriod = 'المدّة';
  static const wholeSeason = 'الموسم الكل';
  static const fromToDates = 'من تاريخ لتاريخ';
  static const fromDate = 'من';
  static const toDate = 'لين';
  static const shareFile = 'بعث';
  static const saveExcelToDownload = 'حفظ Excel في Download';
  static const reportTitle = 'تقرير';
  static String reportPeriod(String from, String to) => 'من $from لين $to';
  static const reportSummary = 'الملخّص';
  static const reportBalancesNote =
      'الحسابات (يسالني / نسالو) هي اللي وصلنالها لين آخر المدّة.';
  static const datesInKg = 'التمر اللي دخل';
  static const datesOutKg = 'التمر اللي خرج';
  static const boxesWithFarmers = 'صناديق عند الفلاحة';
  static const boxesEmptyInAgency = 'صناديق فارغة في الوكالة';
  static const reportNoRows = 'ما فما شي';
  static const exportLoading = 'المعطيات مازالت تتحمّل، استنّى شوية';
  static String exportFailed(String reason) => 'ما تصدّرش: $reason';
  static const sheetAccount = 'الحساب';
  static const sheetDeliveries = 'المخاطر';
  static const sheetTrucks = 'الشاحنات';
  static const sheetPayments = 'الدفوعات';
  static const colDate = 'التاريخ';
  static const colStatus = 'الحالة';
  static const colNote = 'ملاحظة';
  static const colNetKg = 'صافي (كغ)';
  static const colGrossKg = 'قائم (كغ)';
  static const colTareKg = 'وزن الصندوق (كغ)';
  static const colPricePerKg = 'السوم (د/كغ)';
  static const colValue = 'القيمة (د)';
  static const colAmount = 'المبلغ (د)';
  static const colPlate = 'نومرو الشاحنة';
  static const colDriver = 'السائق';
  static const colAgencyNetKg = 'صافي الوكالة (كغ)';
  static const colFactoryKg = 'وزن المعمل (كغ)';
  static const colSaleValue = 'قيمة البيع (د)';
  static const colPaid = 'المخلّص (د)';
  static const colBalance = 'الباقي (د)';
  static const colCategory = 'النوع';
  static const colDirection = 'النوع';
  static const colTotalValue = 'الجملة (د)';
  static const colType = 'النوع';
  static const activeTag = 'عادي';
  static const paymentFromBuyer = 'قبضنا';
  static const paymentToFarmer = 'خلّصنا';

  // Ma signature (the owner's signature on vouchers)
  static const signatureTitle = 'Ma signature';
  static const signatureHint =
      'تصحيحتك تتحط وحدها تحت "إمضاء صاحب الوكالة" في كل بونو تطبعو ولا '
      'تبعثو من هذا التليفون. بلايص الفلاح والمعمل والسائق يقعدو فارغين.';
  static const signatureNone = 'مازلت ما حطّيتش تصحيحتك.';
  static const signatureTakePhoto = 'صوّر التصحيحة';
  static const signatureFromGallery = 'من الصور';
  static const signatureDraw = 'ارسمها بصبعك';
  static const signatureRemove = 'نحّي التصحيحة';
  static const signatureRemoveConfirm =
      'تنحّي التصحيحة؟ البونوات الجايين يخرجو بلاصة الإمضاء فارغة.';
  static const signaturePhotoTip =
      'صحّح بستيلو كحل ولا زرق على ورقة بيضاء، وصوّرها من قريب في الضو، '
      'وخلّي شوية بياض حولها.';
  static const signaturePreviewTitle = 'هكا تبان في البونو';
  static const signatureStrength = 'الخط الرقيق';
  static const signatureStrengthLess = 'أقل';
  static const signatureStrengthMore = 'أكثر';
  static const signatureRotate = 'دوّر';
  static const signatureRetake = 'عاود';
  static const signatureWorking = 'قاعدين ننظّفو التصويرة...';
  static const signatureSaved = 'التصحيحة تسجّلت. توة تخرج في البونوات.';
  static const signatureRemoved = 'التصحيحة تنحّات.';
  static const signatureNotFound =
      'ما لقيناش تصحيحة في التصويرة. صوّرها من قريب على ورقة بيضاء، '
      'وخلّي بياض حولها.';
  static const signatureUnreadable = 'التصويرة ما تتقراش، جرّب وحدة أخرى.';
  static const signatureDrawTitle = 'ارسم تصحيحتك';
  static const signatureDrawHint = 'صحّح بصبعك فوق الخط.';
  static const signatureClear = 'فسّخ';
  static const signatureDrawEmpty = 'ارسم تصحيحتك الأول.';
  static String signatureSaveFailed(String e) => 'ما تسجّلتش: $e';
}
