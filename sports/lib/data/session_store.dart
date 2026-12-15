import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Session token storage.
///
/// Uses platform secure storage (Android Keystore-backed EncryptedSharedPreferences
/// on Android). When the secure plugin is unavailable (unit/widget tests or
/// unsupported desktop targets), it falls back to SharedPreferences so tests
/// still run; the fallback value is removed as soon as a secure write succeeds.
class SessionStore {
  SessionStore({FlutterSecureStorage? secure})
    : _secure = secure ?? const FlutterSecureStorage();

  final FlutterSecureStorage _secure;
  static const _prefix = 'v1_';

  /// Under `flutter test` (flutter_tester) there is no secure-storage plugin
  /// implementation; use the SharedPreferences fallback directly instead of
  /// awaiting a platform reply that never arrives.
  bool get _testMode =>
      Platform.environment['FLUTTER_TEST'] == 'true' ||
      Platform.executable.toLowerCase().contains('flutter_tester');

  Future<String?> read(String key) async {
    if (!_testMode) {
      try {
        final value = await _secure.read(key: key);
        if (value != null) return value;
      } on MissingPluginException {
        // fall through to prefs fallback
      } on PlatformException {
        // fall through to prefs fallback
      } catch (_) {
        // fall through to prefs fallback
      }
    }
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_prefix$key');
  }

  Future<void> write(String key, String value) async {
    if (!_testMode) {
      try {
        await _secure.write(key: key, value: value);
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('$_prefix$key');
        return;
      } catch (_) {
        // fall through to prefs fallback
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefix$key', value);
  }

  Future<void> delete(String key) async {
    if (!_testMode) {
      try {
        await _secure.delete(key: key);
      } catch (_) {
        // ignore
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_prefix$key');
  }
}
