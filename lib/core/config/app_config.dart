/// Compile-time application configuration injected via `--dart-define`.
/// Secrets (API keys, webhook secrets) must never be bundled in APK/IPA assets.
class AppConfig {
  AppConfig._();

  static const String firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'set-elkol',
  );

  static const String firebaseDatabaseUrl = String.fromEnvironment(
    'FIREBASE_DB_URL',
    defaultValue: 'https://set-elkol-default-rtdb.firebaseio.com',
  );

  static const String googleMapsApiKey = String.fromEnvironment(
    'GOOGLE_MAPS_API_KEY',
    defaultValue: '',
  );

  static const bool enableDemoAuth = bool.fromEnvironment(
    'ENABLE_DEMO_AUTH',
    defaultValue: false,
  );

  static const bool instapayEnabled = bool.fromEnvironment(
    'INSTAPAY_ENABLED',
    defaultValue: true,
  );

  static const bool vodafoneCashEnabled = bool.fromEnvironment(
    'VODAFONE_CASH_ENABLED',
    defaultValue: true,
  );

  static const bool useFirebaseEmulator = bool.fromEnvironment(
    'USE_FIREBASE_EMULATOR',
    defaultValue: false,
  );

  static const String firebaseEmulatorHost = String.fromEnvironment(
    'FIREBASE_EMULATOR_HOST',
    defaultValue: '127.0.0.1',
  );

  static bool get hasGoogleMapsKey => googleMapsApiKey.trim().isNotEmpty;
}
