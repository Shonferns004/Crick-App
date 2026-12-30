/// ActiScore support number for the Call and WhatsApp buttons in tournament
/// help, with country code. Empty hides both buttons and shows the support
/// email instead.
/// Set it at build time: --dart-define=SUPPORT_PHONE=+919800000000
const String kSupportPhone = String.fromEnvironment('SUPPORT_PHONE');
