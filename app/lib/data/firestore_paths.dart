// Collection names and id helpers for the Firestore data model.
class Paths {
  Paths._();
  static const settings = 'settings';
  static const settingsDocId = 'app';
  static const users = 'users';
  static const seasons = 'seasons';
  static const farmers = 'farmers';
  static const farmerNumbers = 'farmerNumbers';
  static const buyers = 'buyers';
  static const movements = 'movements';
  static const movementPrices = 'movementPrices';
  static const payments = 'payments';
  static const expenses = 'expenses';
  static const photos = 'photos';
  static const photoData = 'photoData';
  static const history = 'history';
  static const staff = 'staff';
  static const staffRates = 'staffRates';
  static const attendance = 'attendance';
  static const advances = 'advances';
  static const buyerPrices = 'buyerPrices';

  /// History doc id: `${collection}_${docId}_${version}`.
  static String historyId(String collection, String docId, int version) =>
      '${collection}_${docId}_$version';
}
