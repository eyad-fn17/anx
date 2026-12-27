class EnvVar {
  static const bool isPlayStore =
      String.fromEnvironment('isPlayStore', defaultValue: 'false') == 'true';
  static const bool isFdroid =
      String.fromEnvironment('isFdroid', defaultValue: 'false') == 'true';

  static bool get enableCheckUpdate => !isPlayStore && !isFdroid;
  static bool get enableDonation => !isPlayStore;
  static bool get enableInAppPurchase => isPlayStore;

  static bool get enableAIFeature => false;
}
